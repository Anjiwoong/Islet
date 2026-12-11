import AppKit
import SwiftUI
import IsletCore
import Island

// MARK: - 메뉴바 아이콘 (템플릿 이미지)

/// 메뉴바 아이콘 상태: 평소 / 잠자기 방지 켜짐 / 키보드 청소 중 / 마이크 꺼짐 / 방해금지.
enum StatusIconState: Equatable {
    case normal, keepAwake, keyboardClean, micMuted, quiet

    var accessibilityLabel: String {
        switch self {
        case .normal: "Islet"
        case .keepAwake: "Islet — 잠자기 방지 켜짐"
        case .keyboardClean: "Islet — 키보드 청소 중"
        case .micMuted: "Islet — 마이크 꺼짐"
        case .quiet: "Islet — 방해금지 켜짐"
        }
    }
}

enum StatusIcon {
    /// 캡슐(아일랜드) + 오른쪽 점(작은 섬). 잠자기 방지는 채운 캡슐에서 컵 모양을 뺀 것, 청소 중은 점선 캡슐,
    /// 마이크 꺼짐은 채운 캡슐에서 사선 그은 마이크 모양을 뺀 것, 방해금지는 채운 캡슐에서 달 모양을 뺀 것.
    static func image(_ state: StatusIconState) -> NSImage {
        let size = NSSize(width: 24, height: 16)
        let image = NSImage(size: size, flipped: false) { _ in
            let capsule = NSRect(x: 1.5, y: 3.75, width: 21, height: 8.5)
            let path = NSBezierPath(roundedRect: capsule, xRadius: capsule.height / 2, yRadius: capsule.height / 2)
            NSColor.black.set()
            switch state {
            case .normal, .keyboardClean:
                path.lineWidth = 1.5
                if state == .keyboardClean { path.setLineDash([2.6, 1.8], count: 2, phase: 0) }
                path.stroke()
                NSBezierPath(ovalIn: NSRect(x: 15.6, y: 6.2, width: 3.6, height: 3.6)).fill()
            case .keepAwake, .micMuted, .quiet:
                let filled = NSBezierPath(roundedRect: capsule.insetBy(dx: -0.5, dy: -0.75), xRadius: 5, yRadius: 5)
                filled.fill()
                let symbol = state == .micMuted ? "mic.slash.fill" : state == .quiet ? "moon.fill" : "cup.and.saucer.fill"
                if let cup = NSImage(systemSymbolName: symbol, accessibilityDescription: nil)?
                    .withSymbolConfiguration(.init(pointSize: 8, weight: .bold)) {
                    let cupSize = cup.size
                    let rect = NSRect(x: 12 - cupSize.width / 2, y: 8 - cupSize.height / 2, width: cupSize.width, height: cupSize.height)
                    cup.draw(in: rect, from: .zero, operation: .destinationOut, fraction: 1)
                }
            }
            return true
        }
        image.isTemplate = true
        image.accessibilityDescription = state.accessibilityLabel
        return image
    }
}

// MARK: - 메뉴바 컨트롤러

/// 메뉴바 아이콘: 왼쪽 클릭 → 컨트롤 센터형 패널, 오른쪽(또는 ⌃·⌥) 클릭 → 짧은 메뉴.
@MainActor
final class MenuBarController: NSObject, NSPopoverDelegate {
    private let statusItem = NSStatusBar.system.statusItem(withLength: 26)
    private let popover = NSPopover()
    private let shortMenu: () -> NSMenu
    private var observingPermissions = false
    /// 패널을 열기 직전 (메뉴바 정리: 숨긴 아이콘 함께 펼치기).
    var onPanelWillOpen: () -> Void = {}

    init(panel: some View, shortMenu: @escaping () -> NSMenu) {
        self.shortMenu = shortMenu
        super.init()
        popover.behavior = .transient
        popover.animates = true
        popover.contentViewController = NSHostingController(rootView: panel)
        popover.delegate = self
        if let button = statusItem.button {
            button.target = self
            button.action = #selector(clicked(_:))
            button.sendAction(on: [.leftMouseUp, .rightMouseUp])
        }
        setIcon(.normal)
    }

    func setIcon(_ state: StatusIconState) {
        statusItem.button?.image = StatusIcon.image(state)
        statusItem.button?.setAccessibilityLabel(state.accessibilityLabel)
    }

    func closePanel() {
        popover.performClose(nil)
    }

    @objc private func clicked(_ sender: NSStatusBarButton) {
        let event = NSApp.currentEvent
        let wantsMenu = event?.type == .rightMouseUp
            || event?.modifierFlags.contains(.control) == true
            || event?.modifierFlags.contains(.option) == true
        if wantsMenu {
            popover.performClose(nil)
            let menu = shortMenu()
            statusItem.menu = menu
            sender.performClick(nil)   // 메뉴를 연다 (닫히면 돌아옴)
            statusItem.menu = nil
            return
        }
        if popover.isShown {
            popover.performClose(nil)
        } else {
            NSApp.activate()
            popover.show(relativeTo: sender.bounds, of: sender, preferredEdge: .minY)
            popover.contentViewController?.view.window?.makeKey()
        }
    }

    func popoverWillShow(_ notification: Notification) {
        onPanelWillOpen()
        guard !observingPermissions else { return }
        observingPermissions = true
        PermissionMonitor.shared.beginObserving()
    }

    func popoverDidClose(_ notification: Notification) {
        guard observingPermissions else { return }
        observingPermissions = false
        PermissionMonitor.shared.endObserving()
    }
}

// MARK: - 패널 (컨트롤 센터형)

struct MenuBarPanel: View {
    @ObservedObject var tools: QuickTools
    @ObservedObject var nowPlaying: NowPlayingCenter
    @ObservedObject private var permissions = PermissionMonitor.shared
    @ObservedObject private var quiet = QuietMode.shared
    /// 권한 → 그 권한이 꼭 필요한 기능 수 (빠진 권한 요약용).
    let requiredPermissions: [Permission]

    @ObservedObject var layout = QuickLayoutStore.shared
    /// '시스템 상태' 타일을 눌러 펼쳤을 때만 측정·표시.
    @State private var showSystem = false
    @State private var showAppVolume = false
    @State private var showDisplay = false

    var body: some View {
        VStack(spacing: 8) {
            header
            ForEach(QuickTileGrouping.panelRows(layout.values.panelTiles.enabledIDs), id: \.self) { row in
                switch row {
                case .wide: keepAwakeTile
                case .pair(let tiles):
                    HStack(spacing: 8) {
                        ForEach(tiles, id: \.self) { tile($0) }
                        if tiles.count == 1 { Color.clear.frame(maxWidth: .infinity, maxHeight: 1) }
                    }
                }
            }
            if showAppVolume && layout.values.panelTiles.isEnabled(.appVolume), let make = tools.makeAppVolumeView {
                Tile { make(false) }
                    .transition(.opacity.combined(with: .move(edge: .top)))
            }
            if showDisplay && layout.values.panelTiles.isEnabled(.display), let make = tools.makeDisplayView {
                Tile { make() }
                    .transition(.opacity.combined(with: .move(edge: .top)))
            }
            if showSystem && layout.values.panelTiles.isEnabled(.systemStatus) {
                SystemStatsView(style: .panel)
                    .transition(.opacity.combined(with: .move(edge: .top)))
            }
            if let info = nowPlaying.info {
                nowPlayingTile(info)
            }
            Divider().padding(.top, 2)
            VStack(spacing: 0) {
                MenuRow(title: quiet.isOn ? "방해금지 끄기" : "방해금지 켜기", symbol: quiet.isOn ? "moon.fill" : "moon",
                        shortcut: quiet.isOn ? "켜짐" : "") { quiet.toggle() }
                MenuRow(title: "설정…", symbol: "gearshape", shortcut: "⌘,") { tools.openSettings() }
                MenuRow(title: "업데이트 확인…", symbol: "arrow.triangle.2.circlepath", shortcut: "") { tools.checkForUpdates() }
                MenuRow(title: "Islet 종료", symbol: "power", shortcut: "⌘Q") { NSApp.terminate(nil) }
            }
        }
        .padding(12)
        .frame(width: 320)
        .background {
            // 패널 안에서 ⌘, / ⌘Q 도 동작하게.
            Group {
                Button("") { tools.openSettings() }.keyboardShortcut(",", modifiers: .command)
                Button("") { NSApp.terminate(nil) }.keyboardShortcut("q", modifiers: .command)
            }
            .opacity(0)
        }
    }

    @ViewBuilder
    private func tile(_ tile: QuickTile) -> some View {
        switch tile {
        case .keepAwake: keepAwakeTile
        case .keyboardClean: keyboardCleanTile
        case .inputSource: inputSourceTile
        case .clipboard:
            mediumTile(tile, subtitle: tools.clipboardDetail(emptyText: "\(tools.clipboardShortcut) 로 열기")) { tools.openClipboard() }
        case .shelf:
            mediumTile(tile, subtitle: tools.shelfCount > 0 ? "\(tools.shelfCount)개 보관 중" : "비어 있음") { tools.openShelf() }
        case .uninstaller:
            mediumTile(tile, subtitle: "앱과 남은 파일") { tools.openSettings(page: "uninstaller") }
        case .appSettings:
            mediumTile(tile, subtitle: "단축키·입력기") { tools.openSettings(page: "apps") }
        case .settings:
            mediumTile(tile, subtitle: "Islet 설정") { tools.openSettings() }
        case .colorPicker:
            mediumTile(tile, subtitle: "눌러서 색 고르기") { tools.onPickColor() }
        case .microphone:
            mediumTile(tile, subtitle: tools.micDetail, active: tools.micMuted,
                       symbol: tools.micMuted ? "mic.slash.fill" : "mic.fill") { tools.toggleMicMute() }
        case .appVolume:
            mediumTile(tile, subtitle: showAppVolume ? "눌러서 닫기" : "눌러서 보기", active: showAppVolume) {
                withAnimation(.easeInOut(duration: 0.18)) { showAppVolume.toggle() }
            }
        case .display:
            mediumTile(tile, subtitle: showDisplay ? "눌러서 닫기" : tools.displaySummary, active: showDisplay) {
                withAnimation(.easeInOut(duration: 0.18)) { showDisplay.toggle() }
            }
        case .search:
            mediumTile(tile, subtitle: tools.searchShortcut.isEmpty ? "눌러서 열기" : "\(tools.searchShortcut) 로 열기") { tools.openSearch() }
        case .systemStatus:
            mediumTile(tile, subtitle: showSystem ? "눌러서 닫기" : "눌러서 보기", active: showSystem) {
                withAnimation(.easeInOut(duration: 0.18)) { showSystem.toggle() }
            }
        }
    }

    private func mediumTile(_ tile: QuickTile, subtitle: String, active: Bool = false, symbol: String? = nil,
                            action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Tile(highlighted: active) {
                HStack(spacing: 10) {
                    CircleIcon(symbol: symbol ?? tile.symbol, tint: tile.tint)
                    VStack(alignment: .leading, spacing: 1) {
                        Text(tile.title).font(.system(size: 13, weight: .semibold)).lineLimit(1)
                        Text(subtitle).font(.caption).foregroundStyle(.secondary).lineLimit(1)
                    }
                    Spacer(minLength: 0)
                }
            }
        }
        .buttonStyle(.plain)
    }

    private var header: some View {
        let missing = permissions.missing(requiredPermissions)
        return HStack {
            Text("Islet").font(.headline)
            Spacer()
            if missing.isEmpty {
                Label("권한 모두 허용됨", systemImage: "checkmark.circle.fill")
                    .font(.caption).foregroundStyle(.green)
            } else {
                Button {
                    tools.openSettings(page: "general")
                } label: {
                    Label("권한 \(missing.count)개 필요", systemImage: "exclamationmark.triangle.fill")
                        .font(.caption).foregroundStyle(.orange)
                }
                .buttonStyle(.plain)
                .help(missing.map(\.title).joined(separator: ", "))
            }
        }
        .padding(.horizontal, 4)
        .padding(.bottom, 2)
    }

    private var keepAwakeTile: some View {
        Tile {
            VStack(spacing: 9) {
                HStack(spacing: 10) {
                    CircleIcon(symbol: tools.keepAwakeActive ? "cup.and.saucer.fill" : "cup.and.saucer",
                               tint: tools.keepAwakeActive ? .orange : nil)
                    VStack(alignment: .leading, spacing: 1) {
                        Text("잠자기 방지").font(.system(size: 13, weight: .semibold))
                        TimelineView(.periodic(from: .now, by: 1)) { context in
                            Text(tools.keepAwakeActive ? "켜짐 · \(tools.keepAwakeStatus(at: context.date))" : "꺼짐")
                                .font(.caption).monospacedDigit().foregroundStyle(.secondary)
                        }
                    }
                    Spacer()
                    Toggle("", isOn: Binding(get: { tools.keepAwakeActive }, set: { _ in tools.toggleKeepAwake() }))
                        .toggleStyle(.switch).labelsHidden().controlSize(.small)
                }
                HStack(spacing: 5) {
                    ForEach(tools.keepAwakeDurations) { duration in
                        let selected = tools.keepAwakeActive && tools.keepAwakeSelection == duration
                        Button { tools.activateKeepAwake(duration) } label: {
                            Text(duration.title)
                                .font(.system(size: 11.5, weight: selected ? .semibold : .regular))
                                .frame(maxWidth: .infinity).padding(.vertical, 4)
                                .foregroundStyle(selected ? Color.white : Color.primary)
                                .background(selected ? AnyShapeStyle(Color.orange) : AnyShapeStyle(.quaternary),
                                            in: RoundedRectangle(cornerRadius: 7, style: .continuous))
                        }
                        .buttonStyle(.plain)
                    }
                }
            }
        }
    }

    private var keyboardCleanTile: some View {
        Button { tools.toggleKeyboardClean() } label: {
            Tile {
                HStack(spacing: 10) {
                    CircleIcon(symbol: "keyboard", tint: tools.keyboardCleanActive ? .orange : .teal)
                    VStack(alignment: .leading, spacing: 1) {
                        Text("키보드 청소").font(.system(size: 13, weight: .semibold))
                        Text(tools.keyboardCleanActive ? "청소 중 · 해제" : "\(tools.keyboardCleanSeconds)초 시작")
                            .font(.caption).foregroundStyle(.secondary)
                    }
                    Spacer(minLength: 0)
                }
            }
        }
        .buttonStyle(.plain)
    }

    private var inputSourceTile: some View {
        Button { tools.toggleInputSource() } label: {
            Tile {
                HStack(spacing: 10) {
                    Text(tools.inputSourceLabel)
                        .font(.system(size: 14, weight: .bold))
                        .foregroundStyle(.white)
                        .frame(width: 30, height: 30)
                        .background(Color.indigo.gradient, in: Circle())
                    VStack(alignment: .leading, spacing: 1) {
                        Text("입력기").font(.system(size: 13, weight: .semibold))
                        Text(tools.inputSourceLabel == "한" ? "한국어 → 영어" : "영어 → 한국어")
                            .font(.caption).foregroundStyle(.secondary).lineLimit(1)
                    }
                    Spacer(minLength: 0)
                }
            }
        }
        .buttonStyle(.plain)
        .help(tools.inputSourceName)
    }

    private func nowPlayingTile(_ info: NowPlayingInfo) -> some View {
        Tile(padding: 8) {
            HStack(spacing: 10) {
                Group {
                    if let art = nowPlaying.artwork {
                        Image(nsImage: art).resizable().aspectRatio(contentMode: .fill)
                    } else {
                        ZStack { Color.secondary.opacity(0.2); Image(systemName: "music.note").foregroundStyle(.secondary) }
                    }
                }
                .frame(width: 34, height: 34)
                .clipShape(RoundedRectangle(cornerRadius: 7, style: .continuous))
                VStack(alignment: .leading, spacing: 1) {
                    Text(info.title).font(.system(size: 12.5, weight: .semibold)).lineLimit(1)
                    Text(info.artist ?? "").font(.caption).foregroundStyle(.secondary).lineLimit(1)
                }
                Spacer(minLength: 4)
                HStack(spacing: 12) {
                    mediaButton("backward.fill") { nowPlaying.send(.previousTrack) }
                    mediaButton(info.isPlaying ? "pause.fill" : "play.fill") { nowPlaying.send(.togglePlayPause) }
                    mediaButton("forward.fill") { nowPlaying.send(.nextTrack) }
                }
                .padding(.trailing, 4)
            }
        }
    }

    private func mediaButton(_ symbol: String, action: @escaping () -> Void) -> some View {
        Button(action: action) { Image(systemName: symbol).font(.system(size: 13)) }.buttonStyle(.plain)
    }
}

/// 패널 안의 둥근 타일.
private struct Tile<Content: View>: View {
    var padding: CGFloat = 10
    /// 펼쳐 둔 타일(시스템 상태 등) 강조.
    var highlighted = false
    @ViewBuilder var content: Content

    var body: some View {
        content
            .padding(padding)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(.background.opacity(0.55), in: RoundedRectangle(cornerRadius: 13, style: .continuous))
            .overlay(RoundedRectangle(cornerRadius: 13, style: .continuous)
                .strokeBorder(highlighted ? AnyShapeStyle(Color.accentColor) : AnyShapeStyle(.separator.opacity(0.5)), lineWidth: highlighted ? 1.2 : 0.5))
            .contentShape(RoundedRectangle(cornerRadius: 13, style: .continuous))
    }
}

private struct CircleIcon: View {
    let symbol: String
    /// nil 이면 회색(꺼짐).
    let tint: Color?

    var body: some View {
        Image(systemName: symbol)
            .font(.system(size: 13, weight: .semibold))
            .foregroundStyle(tint == nil ? Color.primary : .white)
            .frame(width: 30, height: 30)
            .background(tint.map { AnyShapeStyle($0.gradient) } ?? AnyShapeStyle(.quaternary), in: Circle())
    }
}

/// 패널 아래 메뉴 같은 줄 (마우스를 올리면 강조).
private struct MenuRow: View {
    let title: String
    let symbol: String
    let shortcut: String
    let action: () -> Void
    @State private var hovering = false

    var body: some View {
        Button(action: action) {
            HStack(spacing: 9) {
                Image(systemName: symbol).frame(width: 16).foregroundStyle(.secondary)
                Text(title)
                Spacer()
                Text(shortcut).foregroundStyle(.tertiary)
            }
            .font(.system(size: 13))
            .padding(.horizontal, 6).padding(.vertical, 5)
            .background(hovering ? AnyShapeStyle(.quaternary) : AnyShapeStyle(.clear), in: RoundedRectangle(cornerRadius: 6))
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .onHover { hovering = $0 }
    }
}
