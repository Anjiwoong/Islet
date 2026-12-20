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
    private var sleepObserver: NSObjectProtocol?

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
        controller.custom.onPendingChange = { [weak self] change in
            guard let self else { return }
            if let change {
                self.confirmation.show(change, keep: { [weak self] in self?.controller.custom.keep() },
                                       revert: { [weak self] in self?.controller.custom.restore() })
            } else { self.confirmation.close() }
        }
        sleepObserver = NSWorkspace.shared.notificationCenter.addObserver(forName: NSWorkspace.willSleepNotification, object: nil, queue: .main) { [weak self] _ in
            MainActor.assumeIsolated { self?.controller.custom.restore(clearSaved: false) }
        }
        controller.custom.resumeOnce(displays: controller.displays)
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
        controller.custom.restore(clearSaved: false)
        controller.stopObserving()
        if let sleepObserver { NSWorkspace.shared.notificationCenter.removeObserver(sleepObserver) }
        sleepObserver = nil
        summary = nil
    }

    public func makeSettingsView() -> AnyView {
        AnyView(DisplaySettingsView(controller: controller))
    }
}

// MARK: - 설정 화면

struct DisplaySettingsView: View {
    @ObservedObject var controller: DisplayController
    /// 처음부터 '다른 해상도' 주사율을 고른 상태로 그릴 디스플레이 (스냅샷용).
    var wantedRates: [CGDirectDisplayID: Int] = [:]

    var body: some View {
        Form {
            CustomHiDPISettingsView(custom: controller.custom, displays: controller.displays,
                                    ordinaryPending: controller.pending != nil)
            if controller.displays.isEmpty {
                Section {
                    Text("연결된 디스플레이를 찾지 못했습니다.").foregroundStyle(.secondary)
                }
            }
            ForEach(controller.displays) { display in
                DisplaySection(controller: controller, display: display, wantedRate: wantedRates[display.id])
            }
            Section {
                if let error = controller.lastError {
                    Label(error, systemImage: "exclamationmark.triangle.fill")
                        .font(.caption).foregroundStyle(.orange)
                }
                Text("모드를 바꾸면 확인 창이 뜹니다. 15초 안에 '유지' 를 누르지 않으면 원래 모드로 돌아가므로, 화면이 나오지 않아도 기다리면 됩니다.")
                    .font(.caption).foregroundStyle(.secondary)
                Text("주사율을 고르면 지금 해상도에서 그 주사율로 바꿉니다. 지금 해상도에서 쓸 수 없는 주사율은 '다른 해상도' 로 표시되고, 고르면 그 주사율을 쓸 수 있는 해상도 목록이 나옵니다.")
                    .font(.caption).foregroundStyle(.secondary)
                Text("2× HiDPI 는 가로·세로 각각 두 배, 총 네 배의 픽셀로 그립니다. 커스텀 모드는 직접 지원 여부를 확인하고, 없으면 가상 화면을 외장 화면에 축소 미러링합니다.")
                    .font(.caption).foregroundStyle(.secondary)
            }
        }
        .formStyle(.grouped)
        .onAppear { controller.reload() }
    }
}

/// 디스플레이 하나: 이름·지금 모드, 종류·주사율 고르기, 모드 목록.
///
/// 주사율을 고르면 지금 해상도에서 그 주사율 모드로 바로 바꾼다. 지금 해상도에 그 주사율이 없으면
/// 안내와 함께 그 주사율을 쓸 수 있는 해상도 목록을 보여 주고 거기서 고르게 한다.
struct DisplaySection: View {
    @ObservedObject var controller: DisplayController
    let display: DisplayInfo
    @State private var filter: DisplayModeFilter = .all
    /// 골랐지만 지금 해상도에서는 쓸 수 없는 주사율 (그 주사율의 해상도 목록을 보여 주는 중).
    @State private var wantedRate: Int?

    init(controller: DisplayController, display: DisplayInfo, wantedRate: Int? = nil) {
        self.controller = controller
        self.display = display
        _wantedRate = State(initialValue: wantedRate)
    }

    private var options: [DisplayModeCatalog.RefreshOption] {
        DisplayModeCatalog.refreshOptions(in: display.modes, current: display.current)
    }

    /// 지금 해상도에서 쓸 수 없는 주사율을 고른 상태면 그 주사율과 안내 (이미 쓸 수 있게 됐으면 nil).
    private var unavailable: (rate: Int, maxHere: Int?, alternatives: [DisplayMode])? {
        guard let wantedRate,
              case .unavailable(let maxHere, let alternatives) = DisplayModeCatalog.resolveRefresh(wantedRate, in: display.modes, current: display.current)
        else { return nil }
        return (wantedRate, maxHere, alternatives)
    }

    var body: some View {
        Section {
            header
            let options = options
            if DisplayModeCatalog.hasBothKinds(display.modes) || options.count > 1 {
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
                    if options.count > 1 { refreshPicker(options) }
                }
            }
            if let unavailable {
                RefreshUnavailableNotice(rate: unavailable.rate, maxHere: unavailable.maxHere, current: display.current,
                                         viaHDMIAdapter: display.isLimitedByHDMIAdapter) {
                    wantedRate = nil
                }
                let modes = DisplayModeCatalog.visible(unavailable.alternatives, filter: filter, refresh: nil, current: nil)
                if modes.isEmpty {
                    Text("고른 종류에는 \(DisplayMode.refreshText(unavailable.rate) ?? "이 주사율") 해상도가 없습니다. 종류를 '전체' 로 바꿔 보세요.")
                        .font(.caption).foregroundStyle(.secondary)
                }
                ForEach(modes) { mode in
                    ModeRow(mode: mode, display: display, isDefault: mode.modeID == display.defaultMode?.modeID,
                            showsRefresh: false, disabled: controller.pending != nil) {
                        controller.apply(mode, to: display.id)
                        wantedRate = nil
                    }
                }
            } else {
                let rate = display.current?.refreshKey
                let visible = DisplayModeCatalog.visible(display.modes, filter: filter, refresh: options.count > 1 ? rate : nil,
                                                         current: display.current)
                ForEach(visible) { mode in
                    ModeRow(mode: mode, display: display, isDefault: mode.modeID == display.defaultMode?.modeID,
                            showsRefresh: options.count > 1 && mode.refreshKey != rate,
                            disabled: controller.pending != nil) {
                        controller.apply(mode, to: display.id)
                    }
                }
            }
        }
    }

    private var header: some View {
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
                Button("기본으로") {
                    controller.apply(def, to: display.id)
                    wantedRate = nil
                }
                .help("시스템 기본 모드: \(def.summary)")
            }
        }
        .padding(.vertical, 2)
    }

    /// 주사율 고르기: 지금 해상도에서 쓸 수 있는 것과 다른 해상도에서만 쓸 수 있는 것을 나눠 보여 준다.
    private func refreshPicker(_ options: [DisplayModeCatalog.RefreshOption]) -> some View {
        let here = options.filter(\.isAvailableHere)
        let elsewhere = options.filter { !$0.isAvailableHere }
        return HStack(spacing: 8) {
            Text("주사율")
            Picker("주사율", selection: Binding(get: { wantedRate ?? display.current?.refreshKey ?? 0 }, set: choose)) {
                Section("이 해상도") {
                    ForEach(here) { Text(DisplayMode.refreshText($0.rate) ?? "알 수 없음").tag($0.rate) }
                }
                if !elsewhere.isEmpty {
                    Section("다른 해상도에서") {
                        ForEach(elsewhere) { Text("\(DisplayMode.refreshText($0.rate) ?? "알 수 없음") · 다른 해상도").tag($0.rate) }
                    }
                }
            }
            .labelsHidden().fixedSize()
            .disabled(controller.pending != nil)
            .help("지금 해상도에서 고른 주사율로 바로 바꿉니다. '다른 해상도' 가 붙은 주사율은 그 주사율을 쓸 수 있는 해상도 목록을 보여 줍니다.")
        }
    }

    private func choose(_ rate: Int) {
        switch controller.applyRefresh(rate, to: display.id) {
        case .alreadyCurrent, .apply: wantedRate = nil
        case .unavailable: wantedRate = rate
        }
    }
}

/// 지금 해상도에 없는 주사율을 골랐을 때의 안내.
struct RefreshUnavailableNotice: View {
    let rate: Int
    let maxHere: Int?
    let current: DisplayMode?
    /// USB-C–HDMI 어댑터 때문에 묶인 것으로 보이면 어댑터 안내를 덧붙인다.
    var viaHDMIAdapter = false
    let cancel: () -> Void

    private var rateText: String { DisplayMode.refreshText(rate) ?? "이 주사율" }

    var body: some View {
        HStack(alignment: .top, spacing: 8) {
            Image(systemName: "info.circle.fill").foregroundStyle(.orange)
            VStack(alignment: .leading, spacing: 4) {
                Text(headline).font(.callout).fixedSize(horizontal: false, vertical: true)
                Text("케이블·포트·어댑터가 넘길 수 있는 대역폭에 따라 높은 해상도에서는 높은 주사율이 제한될 수 있습니다. 더 빠른 규격을 지원하는 케이블이나 포트로 연결하면 지금 해상도에서도 쓸 수 있을 수 있습니다.")
                    .font(.caption).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
                if viaHDMIAdapter {
                    Text(Self.adapterAdvice)
                        .font(.caption).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
                }
            }
            Spacer(minLength: 4)
            Button("닫기", action: cancel).controlSize(.small)
        }
        .padding(.vertical, 2)
    }

    static let adapterAdvice = "USB-C–HDMI 어댑터로 연결되어 있습니다. HDMI 2.0 이상을 지원하는 어댑터나 USB-C–DisplayPort 케이블을 쓰면 높은 해상도에서도 60Hz 를 쓸 수 있습니다."

    private var headline: String {
        let tail = "\(rateText) 는 아래 해상도에서 쓸 수 있습니다."
        guard let current else { return tail }
        if let maxHere, let maxText = DisplayMode.refreshText(maxHere) {
            return "이 해상도(\(current.resolutionText))에서는 최대 \(maxText) 입니다. " + tail
        }
        return "이 해상도(\(current.resolutionText))에서는 \(rateText) 를 쓸 수 없습니다. " + tail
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

/// 디스플레이마다 지금 모드와 바꾸기 메뉴. 해상도 목록은 지금 주사율의 모드만, 주사율은 하위 메뉴에서 바꾼다.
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
        let options = DisplayModeCatalog.refreshOptions(in: display.modes, current: display.current)
        if options.count > 1 {
            Divider()
            Menu("주사율 · \(display.current?.refreshText ?? "알 수 없음")") { refreshItems(display, options: options) }
        }
        Divider()
        Button("모든 모드 보기…") { QuickTools.shared.openSettings(page: "display") }
    }

    /// 주사율 메뉴: 지금 해상도에서 쓸 수 있는 주사율은 바로 바꾸고,
    /// 다른 해상도에서만 쓸 수 있는 주사율은 그 주사율의 해상도 목록을 하위 메뉴로 보여 준다.
    @ViewBuilder
    private func refreshItems(_ display: DisplayInfo, options: [DisplayModeCatalog.RefreshOption]) -> some View {
        let current = display.current
        Section("이 해상도") {
            ForEach(options.filter(\.isAvailableHere)) { option in
                let text = DisplayMode.refreshText(option.rate) ?? "알 수 없음"
                Button {
                    controller.applyRefresh(option.rate, to: display.id)
                } label: {
                    if option.rate == current?.refreshKey { Label(text, systemImage: "checkmark") } else { Text(text) }
                }
            }
        }
        let elsewhere = options.filter { !$0.isAvailableHere }
        if !elsewhere.isEmpty {
            Section("다른 해상도에서") {
                ForEach(elsewhere) { option in
                    let text = DisplayMode.refreshText(option.rate) ?? "알 수 없음"
                    Menu("\(text) · 다른 해상도") {
                        if let current, let maxHere = DisplayModeCatalog.refreshRates(atResolutionOf: current, in: display.modes).first,
                           let maxText = DisplayMode.refreshText(maxHere) {
                            Text("이 해상도에서는 최대 \(maxText) 입니다")
                        }
                        if display.isLimitedByHDMIAdapter {
                            Text("USB-C–HDMI 어댑터 연결 · 자세한 안내는 설정에서")
                        }
                        ForEach(DisplayModeCatalog.modes(withRefresh: option.rate, in: display.modes)) { mode in
                            Button(mode.isHiDPI ? "\(mode.resolutionText) · HiDPI" : mode.resolutionText) {
                                controller.apply(mode, to: display.id)
                            }
                        }
                    }
                }
            }
        }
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

    func show(_ change: PendingModeChange, keep: (() -> Void)? = nil, revert: (() -> Void)? = nil) {
        close()
        let view = DisplayConfirmationView(change: change,
                                           keep: keep ?? { [weak controller] in controller?.keep() },
                                           revert: revert ?? { [weak controller] in controller?.revert() })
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
