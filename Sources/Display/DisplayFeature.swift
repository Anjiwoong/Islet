import AppKit
import Combine
import SwiftUI
import IsletCore

/// 디스플레이: 연결된 화면마다 해상도·주사율·HiDPI 모드를 고른다.
/// 바꾼 뒤 15초 안에 '유지' 를 누르지 않으면 원래 모드로 돌아간다.
@MainActor
public final class DisplayFeature: IsletFeature {
    public let id = "display"
    public let title = "디스플레이"
    public let systemImage = "display"

    public let controller: DisplayController
    private lazy var confirmation = DisplayConfirmationWindow(controller: controller)
    private var summary: AnyCancellable?

    public init(controller: DisplayController? = nil) {
        self.controller = controller ?? DisplayController()
        QuickTools.shared.makeDisplayView = { [controller = self.controller] in AnyView(DisplayQuickView(controller: controller)) }
    }

    public func start() {
        controller.onPendingChange = { [weak self] change in
            guard let self else { return }
            if let change { self.confirmation.show(change) } else { self.confirmation.close() }
        }
        controller.startObserving()
        summary = controller.$displays.sink { [weak self] _ in
            // @Published 는 바뀌기 직전에 알리므로 다음 차례에 읽는다.
            DispatchQueue.main.async {
                MainActor.assumeIsolated { if let self { QuickTools.shared.displaySummary = self.controller.summary } }
            }
        }
    }

    public func stop() {
        // 확인을 기다리는 중에 종료하면 원래 모드로 돌려 놓는다.
        controller.revert()
        controller.stopObserving()
        summary = nil
    }

    public func makeSettingsView() -> AnyView {
        AnyView(DisplaySettingsView(controller: controller))
    }
}

// MARK: - 설정 화면

struct DisplaySettingsView: View {
    @ObservedObject var controller: DisplayController

    var body: some View {
        Form {
            if controller.displays.isEmpty {
                Section {
                    Text("연결된 디스플레이를 찾지 못했습니다.").foregroundStyle(.secondary)
                }
            }
            ForEach(controller.displays) { display in
                DisplaySection(controller: controller, display: display)
            }
            Section {
                if let error = controller.lastError {
                    Label(error, systemImage: "exclamationmark.triangle.fill")
                        .font(.caption).foregroundStyle(.orange)
                }
                Text("모드를 바꾸면 확인 창이 뜹니다. 15초 안에 '유지' 를 누르지 않으면 원래 모드로 돌아가므로, 화면이 나오지 않아도 기다리면 됩니다.")
                    .font(.caption).foregroundStyle(.secondary)
                Text("HiDPI 는 픽셀을 두 배로 써서 글자를 또렷하게 그리는 모드입니다. 디스플레이를 연결하거나 빼면 목록이 바로 바뀝니다.")
                    .font(.caption).foregroundStyle(.secondary)
            }
        }
        .formStyle(.grouped)
        .onAppear { controller.reload() }
    }
}

/// 디스플레이 하나: 이름·지금 모드, 종류·주사율 고르기, 모드 목록.
struct DisplaySection: View {
    @ObservedObject var controller: DisplayController
    let display: DisplayInfo
    @State private var filter: DisplayModeFilter = .all
    /// nil = 지금 모드의 주사율.
    @State private var refresh: Int?

    private var rates: [Int] { DisplayModeCatalog.refreshRates(in: display.modes) }
    private var selectedRate: Int? {
        guard rates.count > 1 else { return nil }
        return refresh ?? display.current?.refreshKey ?? rates.first
    }

    var body: some View {
        Section {
            HStack(spacing: 12) {
                Image(systemName: display.symbol)
                    .font(.system(size: 20, weight: .medium))
                    .frame(width: 36, height: 36)
                    .background(.quaternary, in: RoundedRectangle(cornerRadius: 9, style: .continuous))
                VStack(alignment: .leading, spacing: 2) {
                    HStack(spacing: 6) {
                        Text(display.name).font(.headline)
                        if display.isBuiltin { Badge(text: "내장") }
                        if display.isMain { Badge(text: "주 화면") }
                    }
                    Text(display.current.map { "지금: \($0.summary)" } ?? "지금 모드를 읽지 못했습니다.")
                        .font(.caption).foregroundStyle(.secondary).monospacedDigit()
                }
                Spacer()
                if let def = display.defaultMode, def.modeID != display.current?.modeID {
                    Button("기본으로") { controller.apply(def, to: display.id) }
                        .help("시스템 기본 모드: \(def.summary)")
                }
            }
            .padding(.vertical, 2)
            if DisplayModeCatalog.hasBothKinds(display.modes) || rates.count > 1 {
                // 폼 안에서 이름표 달린 Picker 에 fixedSize 를 주면 폼 이름표 칸까지 이상적 폭에 들어가 페이지가 창보다 넓어진다.
                // 이름표를 따로 두고 Picker 이름표는 숨긴다.
                HStack(spacing: 8) {
                    if DisplayModeCatalog.hasBothKinds(display.modes) {
                        Text("종류")
                        Picker("종류", selection: $filter) {
                            ForEach(DisplayModeFilter.allCases) { Text($0.title).tag($0) }
                        }
                        .pickerStyle(.segmented).labelsHidden().fixedSize()
                    }
                    Spacer(minLength: 8)
                    if rates.count > 1 {
                        Text("주사율")
                        Picker("주사율", selection: Binding(get: { selectedRate ?? 0 }, set: { refresh = $0 })) {
                            ForEach(rates, id: \.self) { Text(DisplayMode.refreshText($0) ?? "알 수 없음").tag($0) }
                        }
                        .labelsHidden().fixedSize()
                    }
                }
            }
            let visible = DisplayModeCatalog.visible(display.modes, filter: filter, refresh: selectedRate, current: display.current)
            ForEach(visible) { mode in
                ModeRow(mode: mode, display: display, isDefault: mode.modeID == display.defaultMode?.modeID,
                        showsRefresh: rates.count > 1 && mode.refreshKey != selectedRate,
                        disabled: controller.pending != nil) {
                    controller.apply(mode, to: display.id)
                }
            }
        }
    }
}

private struct ModeRow: View {
    let mode: DisplayMode
    let display: DisplayInfo
    let isDefault: Bool
    let showsRefresh: Bool
    let disabled: Bool
    let action: () -> Void

    private var isCurrent: Bool { mode.modeID == display.current?.modeID }

    var body: some View {
        Button(action: action) {
            HStack(spacing: 8) {
                Image(systemName: "checkmark")
                    .font(.system(size: 11, weight: .bold))
                    .foregroundStyle(Color.accentColor)
                    .opacity(isCurrent ? 1 : 0)
                    .frame(width: 14)
                Text(mode.resolutionText).monospacedDigit()
                    .fontWeight(isCurrent ? .semibold : .regular)
                if mode.isHiDPI { Badge(text: "HiDPI", tint: .blue) }
                if isDefault { Badge(text: "기본", tint: .green) }
                if mode.isNative && !mode.isHiDPI { Badge(text: "원본 해상도") }
                if showsRefresh, let rate = mode.refreshText { Text(rate).font(.caption).foregroundStyle(.secondary) }
                Spacer()
                Text(verbatim: "\(mode.pixelWidth) × \(mode.pixelHeight) 픽셀")
                    .font(.caption).foregroundStyle(.tertiary).monospacedDigit()
            }
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .disabled(disabled)
        .allowsHitTesting(!isCurrent)
    }
}

private struct Badge: View {
    let text: String
    var tint: Color = .secondary

    var body: some View {
        Text(text)
            .font(.system(size: 10, weight: .semibold))
            .padding(.horizontal, 5).padding(.vertical, 1.5)
            .foregroundStyle(tint)
            .background(tint.opacity(0.14), in: Capsule())
    }
}

// MARK: - 메뉴바 패널 (타일을 눌러 펼침)

/// 디스플레이마다 지금 모드와 바꾸기 메뉴. 메뉴에는 지금 주사율의 모드만, 나머지는 설정에서.
public struct DisplayQuickView: View {
    @ObservedObject var controller: DisplayController

    public init(controller: DisplayController) {
        self.controller = controller
    }

    public var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            ForEach(controller.displays) { display in
                HStack(spacing: 8) {
                    Image(systemName: display.symbol).frame(width: 18).foregroundStyle(.secondary)
                    VStack(alignment: .leading, spacing: 1) {
                        Text(display.name).font(.system(size: 12, weight: .semibold)).lineLimit(1)
                        Text(display.current?.summary ?? "")
                            .font(.caption).foregroundStyle(.secondary).monospacedDigit().lineLimit(1)
                    }
                    Spacer(minLength: 4)
                    Menu("바꾸기") { menuItems(display) }
                        .menuStyle(.borderlessButton).fixedSize()
                        .font(.system(size: 12))
                        .disabled(controller.pending != nil)
                }
            }
            if controller.displays.isEmpty {
                Text("연결된 디스플레이가 없습니다.").font(.caption).foregroundStyle(.secondary)
            }
        }
        .onAppear { controller.reload() }
    }

    @ViewBuilder
    private func menuItems(_ display: DisplayInfo) -> some View {
        let rate = display.current?.refreshKey
        let modes = DisplayModeCatalog.visible(display.modes, filter: .all, refresh: rate, current: display.current)
        let defaultID = display.defaultMode?.modeID
        let groups: [(String, [DisplayMode])] = DisplayModeCatalog.hasBothKinds(modes)
            ? [("HiDPI", modes.filter(\.isHiDPI)), ("일반", modes.filter { !$0.isHiDPI })]
            : [("", modes)]
        ForEach(groups, id: \.0) { title, items in
            Section(title) {
                ForEach(items) { mode in
                    Button {
                        controller.apply(mode, to: display.id)
                    } label: {
                        let suffix = mode.modeID == defaultID ? " (기본)" : ""
                        if mode.modeID == display.current?.modeID {
                            Label(mode.resolutionText + suffix, systemImage: "checkmark")
                        } else {
                            Text(mode.resolutionText + suffix)
                        }
                    }
                }
            }
        }
        Divider()
        Button("모든 모드 보기…") { QuickTools.shared.openSettings(page: "display") }
    }
}

// MARK: - 유지/되돌리기 확인 창

/// 모드를 바꾼 화면 가운데에 뜨는 작은 확인 창. 남은 시간이 지나면 컨트롤러가 되돌린다.
@MainActor
final class DisplayConfirmationWindow {
    private let controller: DisplayController
    private var panel: NSPanel?

    init(controller: DisplayController) {
        self.controller = controller
    }

    func show(_ change: PendingModeChange) {
        close()
        let view = DisplayConfirmationView(change: change,
                                           keep: { [weak controller] in controller?.keep() },
                                           revert: { [weak controller] in controller?.revert() })
        let hosting = NSHostingView(rootView: view)
        let size = hosting.fittingSize
        let panel = KeyPanel(contentRect: NSRect(origin: .zero, size: size),
                             styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: false)
        panel.contentView = hosting
        panel.isOpaque = false
        panel.backgroundColor = .clear
        panel.hasShadow = true
        panel.level = .modalPanel
        panel.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .transient]
        panel.isReleasedWhenClosed = false
        self.panel = panel
        place(change.displayID)
        panel.makeKeyAndOrderFront(nil)
        NSApp.activate()
        // 모드가 바뀐 직후엔 화면 크기가 늦게 반영되므로 한 번 더 가운데로.
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.6) { [weak self] in
            MainActor.assumeIsolated { self?.place(change.displayID) }
        }
    }

    func close() {
        panel?.orderOut(nil)
        panel = nil
    }

    private func place(_ displayID: CGDirectDisplayID) {
        guard let panel else { return }
        let screen = NSScreen.screens.first {
            ($0.deviceDescription[NSDeviceDescriptionKey("NSScreenNumber")] as? NSNumber)?.uint32Value == displayID
        } ?? NSScreen.main
        guard let frame = screen?.visibleFrame else { return }
        let size = panel.frame.size
        panel.setFrameOrigin(NSPoint(x: frame.midX - size.width / 2, y: frame.midY - size.height / 2))
    }
}

/// 테두리 없는 창도 키 입력(Return·Esc)을 받게.
private final class KeyPanel: NSPanel {
    override var canBecomeKey: Bool { true }
}

struct DisplayConfirmationView: View {
    let change: PendingModeChange
    let keep: () -> Void
    let revert: () -> Void

    var body: some View {
        VStack(spacing: 12) {
            Image(systemName: "display")
                .font(.system(size: 28, weight: .medium))
                .foregroundStyle(.secondary)
            Text("이 해상도를 유지할까요?").font(.headline)
            VStack(spacing: 3) {
                Text(change.displayName).font(.subheadline.weight(.semibold))
                Text(change.applied.summary).font(.subheadline).monospacedDigit()
            }
            TimelineView(.periodic(from: .now, by: 1)) { context in
                Text("\(Int(change.remaining(at: context.date).rounded(.up)))초 뒤 원래 모드(\(change.previous.resolutionText))로 돌아갑니다.")
                    .font(.caption).foregroundStyle(.secondary).monospacedDigit()
            }
            HStack(spacing: 10) {
                Button("되돌리기", action: revert)
                    .keyboardShortcut(.cancelAction)
                Button("유지", action: keep)
                    .keyboardShortcut(.defaultAction)
            }
            .controlSize(.large)
        }
        .padding(22)
        .frame(width: 320)
        .background(.regularMaterial, in: RoundedRectangle(cornerRadius: 16, style: .continuous))
        .overlay(RoundedRectangle(cornerRadius: 16, style: .continuous).strokeBorder(.separator.opacity(0.6), lineWidth: 0.5))
    }
}
