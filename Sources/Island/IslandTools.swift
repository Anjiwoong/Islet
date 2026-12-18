import SwiftUI
import IsletCore

// 펼친 아일랜드의 [음악 | 도구] 탭 머리줄과 도구 탭. 아일랜드는 항상 검은 바탕(다크)이다.

/// 펼친 패널 바깥 둘레에 떠 있는 동그란 화면 버튼들 (패널과 같은 검은 재질, 살짝 떨어진 별도 원).
/// 노치 구성에서 고른 화면을 그 순서대로 놓고, 누르면 패널 안 화면이 바뀐다. 고른 것만 흰색으로 강조.
/// 마우스를 올리면 이름이 버튼 옆에 보인다. 위치는 아래 둘레(한 줄) 또는 양옆 둘레(반씩 세로로).
struct IslandTabRing: View {
    @ObservedObject var model: IslandViewModel
    @ObservedObject var inbox: NotificationInbox
    @State private var hovered: IslandTab?

    var body: some View {
        let tabs = model.tabs
        let s = IslandGeometry.ringButtonSize, gap = IslandGeometry.ringGap
        ZStack {
            switch model.buttonPlacement {
            case .bottom:
                HStack(spacing: IslandGeometry.ringSpacing) {
                    ForEach(tabs, id: \.self) { button($0, tooltipEdge: .bottom) }
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .bottom)
                .offset(y: s + gap)
            case .sides:
                let split = IslandTabRingLayout.split(tabs)
                VStack(spacing: IslandGeometry.ringSpacing) {
                    ForEach(split.left, id: \.self) { button($0, tooltipEdge: .leading) }
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .leading)
                .offset(x: -(s + gap), y: model.layoutGeometry.collapsedHeight / 2)
                VStack(spacing: IslandGeometry.ringSpacing) {
                    ForEach(split.right, id: \.self) { button($0, tooltipEdge: .trailing) }
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .trailing)
                .offset(x: s + gap, y: model.layoutGeometry.collapsedHeight / 2)
            }
        }
        .animation(.easeInOut(duration: 0.15), value: model.visibleTab)
    }

    private func button(_ tab: IslandTab, tooltipEdge: Edge) -> some View {
        let selected = model.visibleTab == tab
        let s = IslandGeometry.ringButtonSize
        return Button { model.tab = tab } label: {
            Image(systemName: tab.symbol)
                .font(.system(size: s * 0.43, weight: .semibold))
                .foregroundStyle(selected ? Color.black : Color.white.opacity(hovered == tab ? 1 : 0.78))
                .frame(width: s, height: s)
                .background(Circle().fill(selected ? Color.white : Color.black))
                .overlay(Circle().strokeBorder(Color.white.opacity(selected ? 0 : (hovered == tab ? 0.35 : 0.16)), lineWidth: 1))
                .overlay(alignment: .topTrailing) {
                    if tab == .alerts, inbox.unreadCount > 0 {
                        Circle().fill(Color.red).frame(width: 8, height: 8)
                            .overlay(Circle().strokeBorder(Color.black, lineWidth: 1.5))
                            .offset(x: 1, y: -1)
                    }
                }
                .contentShape(Circle())
        }
        .buttonStyle(.plain)
        .help(tab.title)
        .onHover { inside in
            if inside { hovered = tab } else if hovered == tab { hovered = nil }
        }
        .overlay(alignment: tooltipAlignment(tooltipEdge)) {
            if hovered == tab {
                Text(tab.title)
                    .font(.system(size: 10.5, weight: .semibold))
                    .foregroundStyle(.white)
                    .padding(.horizontal, 7).padding(.vertical, 3)
                    .background(Capsule().fill(Color.black))
                    .overlay(Capsule().strokeBorder(Color.white.opacity(0.18), lineWidth: 0.5))
                    .fixedSize()
                    .offset(tooltipOffset(tooltipEdge))
                    .allowsHitTesting(false)
                    .transition(.opacity)
            }
        }
    }

    private func tooltipAlignment(_ edge: Edge) -> Alignment {
        switch edge {
        case .bottom: .bottom
        case .leading: .leading
        case .trailing: .trailing
        case .top: .top
        }
    }

    private func tooltipOffset(_ edge: Edge) -> CGSize {
        let d = IslandGeometry.ringButtonSize / 2 + 12
        switch edge {
        case .bottom: return CGSize(width: 0, height: d)
        case .leading: return CGSize(width: -(d + 14), height: 0)
        case .trailing: return CGSize(width: d + 14, height: 0)
        case .top: return CGSize(width: 0, height: -d)
        }
    }
}

/// 둘레 버튼 배치 규칙 (순수 — 테스트 대상).
enum IslandTabRingLayout {
    /// 양옆 배치: 앞쪽 절반(홀수면 하나 더)은 왼쪽, 나머지는 오른쪽.
    static func split(_ tabs: [IslandTab]) -> (left: [IslandTab], right: [IslandTab]) {
        let n = (tabs.count + 1) / 2
        return (Array(tabs.prefix(n)), Array(tabs.dropFirst(n)))
    }
}

/// 펼친 아일랜드 윗줄 오른쪽 날개: 상태 아이콘들.
struct IslandStatusStrip: View {
    @ObservedObject var model: IslandViewModel
    @ObservedObject var tools: QuickTools
    @ObservedObject var nowPlaying: NowPlayingCenter
    @ObservedObject var inbox: NotificationInbox

    var body: some View {
        HStack(spacing: 10) {
            if inbox.unreadCount > 0 {
                Label("\(inbox.unreadAppCount)", systemImage: "bell.badge.fill")
                    .font(.system(size: 11, weight: .medium).monospacedDigit())
                    .foregroundStyle(.white.opacity(0.85))
                    .help("안 읽은 알림이 있는 앱 수")
            }
            if tools.keyboardCleanActive {
                Image(systemName: "keyboard.badge.ellipsis").font(.system(size: 12)).foregroundStyle(.orange)
            }
            KeepAwakePill(tools: tools)
            if let music = nowPlaying.info, model.showMusic {
                EqualizerBars(isPlaying: music.isPlaying).frame(width: 14, height: 11)
            }
            QuietModeButton(quiet: model.quiet)
        }
    }
}

/// 펼친 아일랜드 머리줄 오른쪽 끝의 작은 달 버튼: 방해금지 켜고 끄기 (켜져 있으면 채운 달로 강조).
struct QuietModeButton: View {
    @ObservedObject var quiet: QuietMode
    @State private var hovering = false

    var body: some View {
        Button { quiet.toggle() } label: {
            Image(systemName: quiet.isOn ? "moon.fill" : "moon")
                .font(.system(size: 11.5, weight: .semibold))
                .foregroundStyle(quiet.isOn ? Color.purple : Color.white.opacity(hovering ? 0.85 : 0.45))
                .frame(width: 18, height: 18)
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .onHover { hovering = $0 }
        .help(quiet.isOn ? "방해금지 켜짐 — 눌러서 끄기" : "방해금지 켜기 (알림·곡 변경으로 노치가 저절로 뜨지 않음)")
        .accessibilityLabel(quiet.isOn ? "방해금지 끄기" : "방해금지 켜기")
    }
}

/// 잠자기 방지가 켜져 있을 때만 머리줄 오른쪽에 보이는 남은 시간.
struct KeepAwakePill: View {
    @ObservedObject var tools: QuickTools

    var body: some View {
        if tools.keepAwakeActive {
            TimelineView(.periodic(from: .now, by: 1)) { context in
                Label(tools.keepAwakeShortRemaining(at: context.date), systemImage: "cup.and.saucer.fill")
                    .font(.system(size: 11.5, weight: .medium).monospacedDigit())
                    .foregroundStyle(Color.orange)
            }
            .help("잠자기 방지 켜짐")
        }
    }
}

/// 도구 탭 (넓고 얕게): 설정 › 노치 구성에서 고른 타일을 순서대로.
/// 잠자기 방지는 왼쪽 큰 카드, 나머지는 두 줄씩 칸을 채운다. 기본: 잠자기 방지 | 클립보드 기록 · 키보드 청소.
struct IslandToolsTab: View {
    @ObservedObject var tools: QuickTools
    @ObservedObject var layout = QuickLayoutStore.shared

    var body: some View {
        let tiles = layout.values.notchTiles.enabledIDs
        if tiles.isEmpty {
            Button { tools.openSettings(page: "notchLayout") } label: {
                Text("설정 › 노치 구성에서 도구를 고르세요").font(.system(size: 12)).opacity(0.7)
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
            }
            .buttonStyle(.plain)
        } else {
            HStack(spacing: 8) {
                ForEach(QuickTileGrouping.notchSegments(tiles), id: \.self) { segment in
                    switch segment {
                    case .card:
                        keepAwakeTile.frame(width: tiles.count == 1 ? nil : 236)
                    case .column(let column):
                        VStack(spacing: 8) {
                            ForEach(column, id: \.self) { tile($0) }
                        }
                    }
                }
            }
        }
    }

    @ViewBuilder
    private func tile(_ tile: QuickTile) -> some View {
        switch tile {
        case .keepAwake: keepAwakeTile
        case .inputSource: inputTile
        case .keyboardClean:
            smallTile(tools.keyboardCleanActive ? "청소 중 · 해제" : "키보드 청소",
                      symbol: "keyboard", tint: tools.keyboardCleanActive ? .orange : .teal) { tools.toggleKeyboardClean() }
        case .clipboard:
            smallTile("클립보드 기록", detail: tools.clipboardDetail(emptyText: tools.clipboardShortcut),
                      symbol: tile.symbol, tint: tile.tint) { tools.openClipboard() }
        case .shelf:
            smallTile("보관함", detail: "\(tools.shelfCount)개", symbol: tile.symbol, tint: tile.tint) { tools.openShelf() }
        case .uninstaller: smallTile("앱 삭제", symbol: "trash", tint: .red) { tools.openSettings(page: "uninstaller") }
        case .appSettings: smallTile("앱별 설정", symbol: "square.grid.2x2", tint: .blue) { tools.openSettings(page: "apps") }
        case .settings: smallTile("설정", symbol: "gearshape.fill", tint: .gray) { tools.openSettings() }
        case .appVolume: smallTile("앱별 볼륨", symbol: tile.symbol, tint: tile.tint) { tools.onShowAppVolume() }
        case .colorPicker: smallTile("색상 추출", detail: "⌃⌥⌘C", symbol: tile.symbol, tint: tile.tint) { tools.onPickColor() }
        case .microphone:
            smallTile(tools.micMuted ? "마이크 꺼짐" : "마이크", detail: tools.micDetail,
                      symbol: tools.micMuted ? "mic.slash.fill" : "mic.fill", tint: tools.micMuted ? .red : .gray) { tools.toggleMicMute() }
        case .systemStatus: smallTile("시스템 상태", detail: "CPU·메모리·네트워크", symbol: tile.symbol, tint: tile.tint) { tools.onShowSystemStatus() }
        case .display: smallTile("디스플레이", detail: "해상도", symbol: tile.symbol, tint: tile.tint) { tools.openSettings(page: "display") }
        case .search: smallTile("검색창", detail: tools.searchShortcut, symbol: tile.symbol, tint: tile.tint) { tools.openSearch() }
        }
    }

    private var keepAwakeTile: some View {
        let on = tools.keepAwakeActive
        return VStack(alignment: .leading, spacing: 0) {
            Button { tools.toggleKeepAwake() } label: {
                HStack(spacing: 8) {
                    IconCircle(symbol: on ? "cup.and.saucer.fill" : "cup.and.saucer", tint: on ? .orange : nil, size: 26)
                    VStack(alignment: .leading, spacing: 0) {
                        Text("잠자기 방지").font(.system(size: 12.5, weight: .semibold))
                        TimelineView(.periodic(from: .now, by: 1)) { context in
                            Text(tools.keepAwakeStatus(at: context.date))
                                .font(.system(size: 11).monospacedDigit()).opacity(0.6)
                        }
                    }
                    Spacer(minLength: 0)
                }
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            Spacer(minLength: 6)
            HStack(spacing: 4) {
                ForEach(tools.keepAwakeDurations) { duration in
                    let selected = on && tools.keepAwakeSelection == duration
                    Button { tools.activateKeepAwake(duration) } label: {
                        Text(duration.title == "무기한" ? "∞" : duration.title)
                            .font(.system(size: 10.5, weight: selected ? .semibold : .regular))
                            .frame(maxWidth: .infinity).padding(.vertical, 3)
                            .foregroundStyle(selected ? Color.white : (on ? Color.black.opacity(0.75) : Color.white.opacity(0.8)))
                            .background(selected ? Color.orange : (on ? Color.black.opacity(0.07) : Color.white.opacity(0.1)), in: Capsule())
                    }
                    .buttonStyle(.plain)
                }
                if on {
                    Button { tools.toggleKeepAwake() } label: {
                        Text("끄기").font(.system(size: 10.5)).padding(.horizontal, 7).padding(.vertical, 3)
                            .foregroundStyle(Color.black.opacity(0.75))
                            .background(Color.black.opacity(0.07), in: Capsule())
                    }
                    .buttonStyle(.plain)
                }
            }
        }
        .padding(10)
        .frame(maxHeight: .infinity, alignment: .top)
        .foregroundStyle(on ? Color.black : Color.white)
        .background(on ? Color.white.opacity(0.92) : Color.white.opacity(0.09), in: RoundedRectangle(cornerRadius: 14, style: .continuous))
    }

    private var inputTile: some View {
        Button { tools.toggleInputSource() } label: {
            HStack(spacing: 8) {
                Text(tools.inputSourceLabel)
                    .font(.system(size: 13, weight: .bold))
                    .frame(width: 26, height: 26)
                    .background(Color.indigo, in: Circle())
                VStack(alignment: .leading, spacing: 0) {
                    Text("입력기").font(.system(size: 12, weight: .semibold))
                    Text("눌러서 전환").font(.system(size: 10)).opacity(0.6)
                }
                Spacer(minLength: 0)
            }
            .tileStyle()
        }
        .buttonStyle(.plain)
        .help(tools.inputSourceName)
    }

    private func smallTile(_ title: String, detail: String? = nil, symbol: String, tint: Color, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            HStack(spacing: 8) {
                IconCircle(symbol: symbol, tint: tint, size: 26)
                VStack(alignment: .leading, spacing: 0) {
                    Text(title).font(.system(size: 12, weight: .semibold)).lineLimit(1)
                    if let detail { Text(detail).font(.system(size: 10)).opacity(0.6).lineLimit(1) }
                }
                Spacer(minLength: 0)
            }
            .tileStyle()
        }
        .buttonStyle(.plain)
    }
}

extension View {
    func tileStyle() -> some View {
        padding(.horizontal, 9)
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .background(Color.white.opacity(0.09), in: RoundedRectangle(cornerRadius: 12, style: .continuous))
            .contentShape(Rectangle())
    }
}

struct IconCircle: View {
    let symbol: String
    let tint: Color?
    var size: CGFloat = 28

    var body: some View {
        Image(systemName: symbol)
            .font(.system(size: size * 0.46, weight: .semibold))
            .foregroundStyle(.white)
            .frame(width: size, height: size)
            .background(tint ?? Color.white.opacity(0.16), in: Circle())
    }
}
