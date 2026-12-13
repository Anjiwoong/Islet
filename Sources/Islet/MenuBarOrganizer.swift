import AppKit
import Combine
import SwiftUI
import IsletCore

// MARK: - 설정

/// 메뉴바 정리 설정. 변경 즉시 저장된다.
@MainActor
final class MenuBarOrganizerSettings: ObservableObject {
    struct Values: Codable, Equatable {
        /// 메뉴바에 구분선(│)과 화살표를 두고, 구분선 왼쪽 아이콘을 숨기기.
        var enabled = false
        /// 펼친 뒤 자동으로 다시 숨기기까지 (초, 0 = 자동으로 숨기지 않음).
        var autoCollapseSeconds = 10
        /// Islet 패널을 열 때 숨긴 아이콘도 함께 펼치기.
        var expandWithPanel = false

        init() {}

        init(from decoder: Decoder) throws {
            let c = try decoder.container(keyedBy: CodingKeys.self)
            let d = Values()
            enabled = try c.decodeIfPresent(Bool.self, forKey: .enabled) ?? d.enabled
            autoCollapseSeconds = try c.decodeIfPresent(Int.self, forKey: .autoCollapseSeconds) ?? d.autoCollapseSeconds
            expandWithPanel = try c.decodeIfPresent(Bool.self, forKey: .expandWithPanel) ?? d.expandWithPanel
        }
    }

    static let autoCollapseChoices = [0, 5, 10, 30, 60]

    @Published var values: Values {
        didSet {
            guard values != oldValue else { return }
            storage.save(values)
            onChange?()
        }
    }
    var onChange: (() -> Void)?
    private let storage: CodableDefaults<Values>

    init(defaults: UserDefaults = .standard, key: String = "menuBarOrganizer.v1") {
        storage = CodableDefaults(key: key, defaults: defaults)
        values = storage.load() ?? Values()
    }
}

// MARK: - 메뉴바 아이템

/// 메뉴바 정리: [숨길 아이콘들] │ ‹ [Islet] 순서로 두고, 화살표를 누르면 구분선을 아주 길게 늘려
/// 구분선 왼쪽 아이콘을 메뉴바 밖으로 밀어 숨긴다. 다시 누르면 원래 길이로 돌려 보인다.
/// 공개 API(NSStatusItem 길이)만 쓰며, 다른 앱 아이콘의 순서를 대신 바꾸지는 않는다 (사용자가 ⌘ 끌기로 옮김).
@MainActor
final class MenuBarOrganizer: ObservableObject {
    let settings: MenuBarOrganizerSettings
    @Published private(set) var isCollapsed = false
    /// 구분선이 화살표 오른쪽에 있어 숨길 수 없을 때.
    @Published private(set) var misplaced = false
    private var separator: NSStatusItem?
    private var toggle: NSStatusItem?
    private var collapseWork: DispatchWorkItem?

    init(settings: MenuBarOrganizerSettings) {
        self.settings = settings
    }

    var isActive: Bool { separator != nil }

    func apply() {
        if settings.values.enabled { install() } else { uninstall() }
    }

    private func install() {
        guard separator == nil else { return }
        // 새 아이템은 기존 아이템 왼쪽에 붙으므로 화살표를 먼저, 구분선을 나중에 만든다 → 구분선 │ 화살표 ‹ Islet.
        let toggle = NSStatusBar.system.statusItem(withLength: NSStatusItem.squareLength)
        toggle.autosaveName = "islet.menubar.toggle"
        toggle.button?.target = self
        toggle.button?.action = #selector(togglePressed)
        toggle.button?.setAccessibilityLabel("숨긴 메뉴바 아이콘 펼치기")
        let separator = NSStatusBar.system.statusItem(withLength: MenuBarOrganizerRules.separatorLength)
        separator.autosaveName = "islet.menubar.separator"
        separator.button?.image = Self.separatorImage()
        separator.button?.setAccessibilityLabel("메뉴바 정리 구분선")
        separator.button?.toolTip = "⌘ 를 누른 채 숨길 아이콘을 이 선 왼쪽으로 끌어 오세요"
        self.toggle = toggle
        self.separator = separator
        // 처음 켤 때는 숨기지 않고 보여 준다 (사용자가 아이콘을 옮길 수 있게).
        isCollapsed = false
        updateToggleImage()
    }

    private func uninstall() {
        collapseWork?.cancel()
        if let separator { NSStatusBar.system.removeStatusItem(separator) }
        if let toggle { NSStatusBar.system.removeStatusItem(toggle) }
        separator = nil
        toggle = nil
        isCollapsed = false
        misplaced = false
    }

    @objc private func togglePressed() {
        setCollapsed(!isCollapsed)
    }

    /// 숨기기/펼치기. 구분선이 화살표 오른쪽에 있으면 숨기지 않는다.
    func setCollapsed(_ collapse: Bool) {
        guard let separator else { return }
        collapseWork?.cancel()
        if collapse {
            guard MenuBarOrganizerRules.canCollapse(separatorMinX: separator.button?.window?.frame.minX,
                                                    toggleMinX: toggle?.button?.window?.frame.minX) else {
                misplaced = true
                IsletLog.menuBar.info("구분선이 화살표 오른쪽에 있어 숨기지 않음")
                return
            }
            misplaced = false
            separator.length = fittedLength()
        } else {
            separator.length = MenuBarOrganizerRules.separatorLength
            scheduleAutoCollapse()
        }
        isCollapsed = collapse
        updateToggleImage()
    }

    /// 숨길 길이: 구분선에서 앞 앱 메뉴(노치 화면은 노치) 오른쪽 끝까지.
    ///
    /// 아일랜드의 상시 날개(재생 중)는 여기서 넣지 않는다. 구분선 길이는 구분선 *왼쪽* 아이콘이 놓일 자리만 정하고,
    /// 오른쪽 아이콘은 메뉴바 오른쪽 끝에서부터 쌓여 구분선 길이와 상관없이 제자리에 있다. 날개 폭만큼 구분선을 줄이면
    /// 숨긴 아이콘 하나가 날개 밑(노치 오른쪽 틈)에 놓였다가 날개가 접힐 때 드러날 뿐이다. 날개 밑은 이미 늘어난
    /// 구분선이 비워 두므로 숨긴 상태에서 날개가 가리는 건 빈 구분선뿐이고, 오른쪽 아이콘이 날개 밑까지 차 있으면
    /// 설정 페이지가 그 아이콘을 알려 준다(`MenuBarIconArea`).
    private func fittedLength() -> CGFloat {
        guard let window = separator?.button?.window, let screen = window.screen ?? NSScreen.main else {
            return MenuBarOrganizerRules.separatorLength
        }
        let notchMaxX = screen.auxiliaryTopRightArea.map { screen.frame.maxX - $0.width }
        let limit = MenuBarOrganizerRules.leftLimit(screenMinX: screen.frame.minX, appMenusMaxX: Self.frontAppMenusMaxX(), notchMaxX: notchMaxX)
        return MenuBarOrganizerRules.fittedLength(separatorMaxX: window.frame.maxX, leftLimit: limit)
    }

    /// 앞 앱 메뉴(파일·편집…)의 오른쪽 끝 x. 손쉬운 사용 권한이 없으면 nil (화면 왼쪽 끝까지로 본다).
    private static func frontAppMenusMaxX() -> CGFloat? {
        guard AXIsProcessTrusted(), let app = NSWorkspace.shared.menuBarOwningApplication ?? NSWorkspace.shared.frontmostApplication else { return nil }
        let element = AXUIElementCreateApplication(app.processIdentifier)
        AXUIElementSetMessagingTimeout(element, 0.2)
        var bar: CFTypeRef?
        guard AXUIElementCopyAttributeValue(element, kAXMenuBarAttribute as CFString, &bar) == .success, let bar else { return nil }
        var children: CFTypeRef?
        AXUIElementCopyAttributeValue(bar as! AXUIElement, kAXChildrenAttribute as CFString, &children)
        var maxX: CGFloat?
        for child in (children as? [AXUIElement]) ?? [] {
            var p: CFTypeRef?, s: CFTypeRef?
            AXUIElementCopyAttributeValue(child, kAXPositionAttribute as CFString, &p)
            AXUIElementCopyAttributeValue(child, kAXSizeAttribute as CFString, &s)
            var point = CGPoint.zero, size = CGSize.zero
            if let p, CFGetTypeID(p) == AXValueGetTypeID() { AXValueGetValue(p as! AXValue, .cgPoint, &point) }
            if let s, CFGetTypeID(s) == AXValueGetTypeID() { AXValueGetValue(s as! AXValue, .cgSize, &size) }
            maxX = max(maxX ?? point.x + size.width, point.x + size.width)
        }
        return maxX
    }

    /// 앞 앱이 바뀌면(메뉴 길이가 달라짐) 숨긴 길이를 다시 맞춘다.
    func frontAppChanged() {
        guard isCollapsed, let separator else { return }
        separator.length = MenuBarOrganizerRules.separatorLength
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.15) { [weak self] in
            guard let self, self.isCollapsed else { return }
            self.separator?.length = self.fittedLength()
        }
    }

    /// Islet 패널을 열 때 (설정에 따라 함께 펼치기).
    func panelWillOpen() {
        if settings.values.enabled, settings.values.expandWithPanel, isCollapsed { setCollapsed(false) }
    }

    /// 지금 구분선의 화면 위치 (설정의 아이콘 목록에서 숨김 영역 판단).
    var separatorFrame: CGRect? { separator?.button?.window?.frame }

    /// 화면 하나의 메뉴바에서 노치·아일랜드(상시 날개 포함)에 가려지는 곳.
    static func iconArea(on screen: NSScreen, footprints: IslandFootprints) -> MenuBarIconArea {
        let notchMaxX = screen.safeAreaInsets.top > 0 ? screen.auxiliaryTopRightArea.map { screen.frame.maxX - $0.width } : nil
        return MenuBarIconArea(screenMinX: screen.frame.minX, screenMaxX: screen.frame.maxX, notchMaxX: notchMaxX,
                               island: footprints.footprint(for: screen))
    }

    private func scheduleAutoCollapse() {
        let seconds = settings.values.autoCollapseSeconds
        guard seconds > 0 else { return }
        let work = DispatchWorkItem { [weak self] in self?.setCollapsed(true) }
        collapseWork = work
        DispatchQueue.main.asyncAfter(deadline: .now() + .seconds(seconds), execute: work)
    }

    private func updateToggleImage() {
        let name = isCollapsed ? "chevron.left" : "chevron.right"
        let image = NSImage(systemSymbolName: name, accessibilityDescription: isCollapsed ? "펼치기" : "숨기기")?
            .withSymbolConfiguration(.init(pointSize: 12, weight: .semibold))
        image?.isTemplate = true
        toggle?.button?.image = image
        toggle?.button?.toolTip = isCollapsed ? "숨긴 메뉴바 아이콘 펼치기" : "구분선 왼쪽 아이콘 숨기기"
    }

    private static func separatorImage() -> NSImage {
        let image = NSImage(size: NSSize(width: 4, height: 16), flipped: false) { rect in
            NSColor.black.withAlphaComponent(0.55).setFill()
            NSBezierPath(roundedRect: NSRect(x: rect.midX - 0.75, y: 2, width: 1.5, height: 12), xRadius: 0.75, yRadius: 0.75).fill()
            return true
        }
        image.isTemplate = true
        return image
    }
}

// MARK: - 메뉴바 아이콘 목록 (설정 안내용)

/// 지금 메뉴바에 있는 다른 앱 아이콘 (손쉬운 사용으로 각 앱의 AXExtrasMenuBar 를 읽는다).
struct MenuBarIcon: Identifiable, Equatable {
    let id: String
    let appName: String
    let bundleIdentifier: String?
    let title: String
    let frame: CGRect

    /// 실행 중인 앱들의 메뉴바 아이콘을 왼쪽부터. 권한이 없으면 빈 목록.
    @MainActor
    static func scan() -> [MenuBarIcon] {
        guard AXIsProcessTrusted() else { return [] }
        var result: [MenuBarIcon] = []
        for app in NSWorkspace.shared.runningApplications where app.activationPolicy != .prohibited || app.bundleIdentifier != nil {
            let element = AXUIElementCreateApplication(app.processIdentifier)
            AXUIElementSetMessagingTimeout(element, 0.1)
            var bar: CFTypeRef?
            guard AXUIElementCopyAttributeValue(element, "AXExtrasMenuBar" as CFString, &bar) == .success, let bar else { continue }
            var children: CFTypeRef?
            AXUIElementCopyAttributeValue(bar as! AXUIElement, kAXChildrenAttribute as CFString, &children)
            for (index, child) in ((children as? [AXUIElement]) ?? []).enumerated() {
                var p: CFTypeRef?, s: CFTypeRef?, d: CFTypeRef?, t: CFTypeRef?
                AXUIElementCopyAttributeValue(child, kAXPositionAttribute as CFString, &p)
                AXUIElementCopyAttributeValue(child, kAXSizeAttribute as CFString, &s)
                AXUIElementCopyAttributeValue(child, kAXDescriptionAttribute as CFString, &d)
                AXUIElementCopyAttributeValue(child, kAXTitleAttribute as CFString, &t)
                var point = CGPoint.zero, size = CGSize.zero
                if let p, CFGetTypeID(p) == AXValueGetTypeID() { AXValueGetValue(p as! AXValue, .cgPoint, &point) }
                if let s, CFGetTypeID(s) == AXValueGetTypeID() { AXValueGetValue(s as! AXValue, .cgSize, &size) }
                guard size.width > 0 else { continue }
                let label = [(d as? String), (t as? String)].compactMap { $0 }.first { !$0.isEmpty } ?? ""
                result.append(MenuBarIcon(id: "\(app.processIdentifier)-\(index)", appName: app.localizedName ?? "",
                                          bundleIdentifier: app.bundleIdentifier, title: label,
                                          frame: CGRect(origin: point, size: size)))
            }
        }
        return result.sorted { $0.frame.minX < $1.frame.minX }
    }
}

// MARK: - 설정 페이지

@MainActor
final class MenuBarOrganizerFeature: IsletFeature {
    let id = "menuBarOrganizer"
    let title = "메뉴바 정리"
    let systemImage = "menubar.arrow.up.rectangle"
    let settings = MenuBarOrganizerSettings()
    lazy var organizer = MenuBarOrganizer(settings: settings)

    private var activationObserver: NSObjectProtocol?

    func start() {
        settings.onChange = { [weak self] in self?.organizer.apply() }
        activationObserver = NSWorkspace.shared.notificationCenter.addObserver(
            forName: NSWorkspace.didActivateApplicationNotification, object: nil, queue: .main) { [weak self] _ in
            MainActor.assumeIsolated { self?.organizer.frontAppChanged() }
        }
        organizer.apply()
        // 시작할 때 켜져 있으면 잠깐 뒤 숨긴다 (아이템 위치가 정해진 다음).
        if settings.values.enabled {
            DispatchQueue.main.asyncAfter(deadline: .now() + 1.5) { [weak self] in self?.organizer.setCollapsed(true) }
        }
    }

    func stop() {
        organizer.setCollapsed(false)
    }

    func makeSettingsView() -> AnyView {
        AnyView(MenuBarOrganizerSettingsView(settings: settings, organizer: organizer))
    }
}

struct MenuBarOrganizerSettingsView: View {
    @ObservedObject var settings: MenuBarOrganizerSettings
    @ObservedObject var organizer: MenuBarOrganizer
    @State private var icons: [MenuBarIcon] = []
    @ObservedObject private var permissions = PermissionMonitor.shared
    /// 아일랜드가 메뉴바에서 차지하는 범위 (재생 중 상시 날개가 생기고 없어질 때 안내를 다시 그린다).
    @ObservedObject private var footprints = IslandFootprints.shared

    var body: some View {
        Form {
            Section {
                Toggle(isOn: $settings.values.enabled) {
                    Text("메뉴바 아이콘 숨기기")
                    Text("메뉴바에 구분선(│)과 화살표(‹)를 둡니다. 구분선 왼쪽에 둔 아이콘은 평소 숨겨 두고, 화살표를 누르면 펼쳐 보입니다.")
                        .font(.caption).foregroundStyle(.secondary)
                }
                if settings.values.enabled {
                    LabeledContent("지금") {
                        HStack {
                            Text(organizer.isCollapsed ? "숨김" : "펼침").foregroundStyle(.secondary)
                            Button(organizer.isCollapsed ? "펼치기" : "숨기기") { organizer.setCollapsed(!organizer.isCollapsed) }
                        }
                    }
                    if organizer.misplaced {
                        Label("구분선(│)이 화살표(‹) 오른쪽에 있어 숨기지 않았습니다. ⌘ 를 누른 채 구분선을 화살표 왼쪽으로 옮겨 주세요.",
                              systemImage: "exclamationmark.triangle.fill")
                            .font(.caption).foregroundStyle(.orange)
                    }
                    Picker("펼친 뒤 자동으로 숨기기", selection: $settings.values.autoCollapseSeconds) {
                        ForEach(MenuBarOrganizerSettings.autoCollapseChoices, id: \.self) { Text($0 == 0 ? "안 함" : "\($0)초 뒤").tag($0) }
                    }
                    Toggle("Islet 패널을 열 때 숨긴 아이콘도 펼치기", isOn: $settings.values.expandWithPanel)
                }
            } footer: {
                Text("숨길 아이콘 고르기: ⌘(Command) 키를 누른 채 메뉴바 아이콘을 끌어 구분선(│) 왼쪽에 놓으면 숨김 영역, 오른쪽에 놓으면 늘 보입니다. 다른 앱 아이콘의 순서는 macOS 가 정하며 Islet 이 대신 옮길 수 없어 직접 끌어야 합니다. 위치는 기억되어 다시 시작해도 유지됩니다.")
                    .font(.caption).foregroundStyle(.secondary)
            }

            Section {
                if !permissions.missing([.accessibility]).isEmpty {
                    Text("손쉬운 사용 권한이 있으면 지금 메뉴바에 있는 아이콘과 숨김 여부를 여기에 보여 줍니다.")
                        .font(.caption).foregroundStyle(.secondary)
                } else if icons.isEmpty {
                    Text("메뉴바 아이콘을 찾지 못했습니다.").foregroundStyle(.secondary)
                } else {
                    ForEach(icons) { icon in
                        HStack(spacing: 8) {
                            Group {
                                if let bid = icon.bundleIdentifier, let url = NSWorkspace.shared.urlForApplication(withBundleIdentifier: bid) {
                                    Image(nsImage: NSWorkspace.shared.icon(forFile: url.path)).resizable()
                                } else {
                                    Image(systemName: "app.dashed")
                                }
                            }
                            .frame(width: 18, height: 18)
                            VStack(alignment: .leading, spacing: 0) {
                                Text(icon.appName)
                                if !icon.title.isEmpty && icon.title != icon.appName {
                                    Text(icon.title).font(.caption).foregroundStyle(.secondary).lineLimit(1)
                                }
                            }
                            Spacer()
                            status(icon)
                        }
                    }
                }
                if let note = notchNote {
                    Label(note, systemImage: "rectangle.topthird.inset.filled").font(.caption).foregroundStyle(.orange)
                }
                Button("다시 읽기") { reload() }
            } header: {
                Text("지금 메뉴바 아이콘 (왼쪽부터)")
            } footer: {
                Text("노치가 있는 화면에서는 메뉴바 오른쪽에 들어가지 않는 아이콘이 노치 뒤로 가려집니다. 노래가 재생되는 동안(보관함에 파일이 있거나 안 읽은 알림이 있을 때도)에는 노치 아일랜드가 양옆으로 조금 넓어져 노치 바로 오른쪽 아이콘이 더 가려질 수 있습니다. 자주 쓰지 않는 아이콘을 구분선 왼쪽으로 옮겨 숨기면 나머지가 노치와 날개 오른쪽에 들어갑니다.")
                    .font(.caption).foregroundStyle(.secondary)
            }
        }
        .formStyle(.grouped)
        .onAppear(perform: reload)
        .onChange(of: organizer.isCollapsed) { _, _ in
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.3) { reload() }
        }
    }

    @ViewBuilder
    private func status(_ icon: MenuBarIcon) -> some View {
        let isOwn = icon.bundleIdentifier == Bundle.main.bundleIdentifier
        if isOwn && isSeparator(icon) {
            Text("Islet").font(.caption).foregroundStyle(.secondary)
        } else if !isOwn, isBehindSeparator(icon) {
            Label(organizer.isCollapsed ? "숨김" : "숨김 영역", systemImage: "eye.slash").font(.caption).foregroundStyle(.secondary)
        } else {
            switch area?.coverage(minX: icon.frame.minX, maxX: icon.frame.maxX) ?? .clear {
            case .always:
                Label(area?.notchMaxX != nil ? "노치에 가려짐" : "아일랜드에 가려짐", systemImage: "rectangle.topthird.inset.filled")
                    .font(.caption).foregroundStyle(.orange)
            case .whileWings:
                Label(area?.island?.wingsShown == true ? "날개에 가려짐" : "재생 중 가려짐", systemImage: "music.note")
                    .font(.caption).foregroundStyle(.orange)
            case .clear:
                if isOwn {
                    Text("Islet").font(.caption).foregroundStyle(.secondary)
                } else {
                    Label("보임", systemImage: "eye").font(.caption).foregroundStyle(.green)
                }
            }
        }
    }

    private func isBehindSeparator(_ icon: MenuBarIcon) -> Bool {
        guard settings.values.enabled, let sep = organizer.separatorFrame?.minX else { return false }
        return MenuBarOrganizerRules.isHidden(iconMidX: icon.frame.midX, separatorMinX: sep)
    }

    /// 메뉴바 정리의 구분선 자신 (숨기는 동안 길게 늘어나 있어 아이콘 수에 넣지 않는다).
    private func isSeparator(_ icon: MenuBarIcon) -> Bool {
        guard let sep = organizer.separatorFrame else { return false }
        return abs(icon.frame.minX - sep.minX) < 2 && abs(icon.frame.width - sep.width) < 2
    }

    /// 메뉴바 아이콘이 놓인 화면: 가장 오른쪽 아이콘이 있는 화면, 못 찾으면 노치 화면, 그것도 없으면 주 화면.
    private var menuBarScreen: NSScreen? {
        if let x = icons.last?.frame.midX, let screen = NSScreen.screens.first(where: { $0.frame.minX <= x && x < $0.frame.maxX }) {
            return screen
        }
        return NSScreen.screens.first { $0.safeAreaInsets.top > 0 } ?? NSScreen.screens.first
    }

    private var area: MenuBarIconArea? {
        _ = footprints.byDisplay   // 바뀌면 다시 그리게
        return menuBarScreen.map { MenuBarOrganizer.iconArea(on: $0, footprints: footprints) }
    }

    /// 노치·아일랜드(재생 중 상시 날개 포함)에 가려지는 아이콘 안내.
    private var notchNote: String? {
        guard let area else { return nil }
        // 숨김 영역 아이콘과 구분선 자신은 빼고, 오른쪽에 보여야 할 아이콘만 본다.
        let visible = icons.filter { icon in
            icon.frame.width < 1000 && !isSeparator(icon) && !isBehindSeparator(icon)
                && icon.frame.midX >= area.screenMinX && icon.frame.midX < area.screenMaxX
        }
        // 노치는 아이콘 폭으로 어림하고(노치 뒤로 밀린 아이콘은 위치를 알 수 없음), 날개는 지금 놓인 위치로 센다.
        let notchCount = MenuBarOrganizerRules.estimatedIconCount(overflow: area.alwaysCoveredWidth(iconWidths: visible.map(\.frame.width)))
        let wingCount = area.wingCoveredCount(visible.map { $0.frame.minX...$0.frame.maxX })
        return MenuBarOrganizerRules.coverageNote(notchCount: notchCount, wingCount: wingCount,
                                                  wingsShown: area.island?.wingsShown == true, hasNotch: area.notchMaxX != nil)
    }

    private func reload() {
        icons = MenuBarIcon.scan()
    }
}
