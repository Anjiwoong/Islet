import AppKit
import SwiftUI
import IsletCore

/// 검색창: 단축키(기본 ⌥Space)로 화면 가운데 위에 띄워 앱·파일·폴더·열린 창·Islet 명령·시스템 명령을 찾고,
/// 계산·단위 변환·웹 검색 키워드를 바로 쓴다.
@MainActor
public final class SearchFeature: IsletFeature {
    public let id = "search"
    public let title = "검색창"
    public let systemImage = "magnifyingglass"

    public let settings: SearchSettings
    public let usage: SearchUsageStore
    private lazy var panel = SearchPanelController(settings: settings, usage: usage)
    private var token: HotKeyCenter.Token?

    /// 검색창을 열 때마다 부르는 명령 목록 (앱이 각 기능의 명령을 이어 준다). 시스템 명령은 여기서 더한다.
    public var commands: () -> [SearchCommand] = { [] }
    /// 열린 창 목록 읽기 (앱 스위처의 창 목록, 메인 스레드 밖에서).
    public var loadWindows: (@Sendable () async -> [SearchWindow])?

    static let ownerName = "검색창"

    public init(settings: SearchSettings? = nil, usage: SearchUsageStore? = nil) {
        self.settings = settings ?? SearchSettings()
        self.usage = usage ?? SearchUsageStore()
    }

    public func start() {
        panel.commands = { [weak self] in (self?.commands() ?? []) + SystemCommands.all() }
        panel.loadWindows = { [weak self] in await self?.loadWindows?() ?? [] }
        settings.onChange = { [weak self] new, old in
            guard let self else { return }
            if new.enabled != old.enabled || new.hotKey != old.hotKey { self.registerHotKey() }
            self.publishShortcut()
        }
        registerHotKey()
        QuickTools.shared.onOpenSearch = { [weak self] in self?.showPanel() }
        publishShortcut()
    }

    public func stop() {
        unregisterHotKey()
        panel.close()
        settings.onChange = nil
    }

    public func makeSettingsView() -> AnyView {
        AnyView(SearchSettingsView(settings: settings, usage: usage, feature: self))
    }

    public func showPanel() {
        guard settings.values.enabled else { NSSound.beep(); return }
        panel.show()
    }

    private func publishShortcut() {
        QuickTools.shared.searchShortcut = settings.values.enabled ? (settings.values.hotKey?.displayString ?? "") : ""
    }

    // MARK: 단축키

    private func registerHotKey() {
        unregisterHotKey()
        settings.registrationError = nil
        guard settings.values.enabled, let combo = settings.values.hotKey else { return }
        switch HotKeyCenter.shared.register(combo, owner: Self.ownerName, handler: { [weak self] in self?.panel.toggle() }) {
        case .success(let token):
            self.token = token
        case .failure(.alreadyTaken):
            settings.registrationError = "다른 앱이나 시스템이 이미 \(combo.displayString) 를 쓰고 있습니다."
        case .failure(.failed(let status)):
            settings.registrationError = "단축키 등록 실패 (OSStatus \(status))"
        }
    }

    private func unregisterHotKey() {
        if let token { HotKeyCenter.shared.unregister(token) }
        token = nil
    }

    // MARK: 시스템 검색 대신 쓰기

    /// 지금 시스템 검색 단축키 상태 ("⌘Space · 켜짐").
    public var systemSearchStatus: String {
        let entry = SystemSearchShortcut.entry(in: SystemSearchShortcut.readHotKeys())
        let combo = SystemSearchShortcut.combo(entry).displayString
        return SystemSearchShortcut.isEnabled(entry) ? "\(combo) · 켜짐" : "\(combo) · 꺼짐"
    }

    /// 시스템 검색 말고 시스템 검색 키를 같이 쓰는 켜진 시스템 단축키 (설정 화면 경고용).
    public var systemSearchKeyConflicts: [String] {
        let hotkeys = SystemSearchShortcut.readHotKeys()
        let combo = SystemSearchShortcut.combo(SystemSearchShortcut.entry(in: hotkeys))
        return SystemSearchShortcut.otherShortcuts(using: combo, in: hotkeys)
    }

    /// 켜진 시스템 검색이 검색창 단축키를 먼저 가져가는지 (겹침 경고용).
    public var systemSearchTakesHotKey: Bool {
        settings.values.takeover == nil
            && SystemSearchShortcut.systemSearchTakes(settings.values.hotKey, in: SystemSearchShortcut.readHotKeys())
    }

    /// 확인한 뒤 지금 시스템 검색에 걸린 키(⌘Space, ⌥Space 등 무엇이든)를 시스템 검색에서 끄고 검색창에 그대로 넘긴다.
    /// 시스템 검색 말고 다른 시스템 단축키(입력 소스 전환 등)는 건드리지 않는다. 다시 로그인하지 않아도 바로 적용된다.
    public func useInsteadOfSystemSearch() {
        guard settings.values.takeover == nil else { return }
        let hotkeys = SystemSearchShortcut.readHotKeys()
        let entry = SystemSearchShortcut.entry(in: hotkeys)
        let plan = SystemSearchShortcut.takeover(hotkeys)
        let key = plan.combo.displayString
        let isletNow = settings.values.hotKey?.displayString ?? "없음"
        let others = SystemSearchShortcut.otherShortcuts(using: plan.combo, in: hotkeys)
        let warning = others.isEmpty ? "" : """


        주의: \(key) 는 '\(others.joined(separator: "', '"))' 에도 쓰이고 있어 그쪽이 먼저 동작합니다. Islet 은 그 단축키를 바꾸지 않습니다.
        """

        let alert = NSAlert()
        alert.messageText = "\(key) 를 시스템 검색 대신 Islet 검색창에 쓸까요?"
        alert.informativeText = """
        다음이 바뀝니다.

        • 시스템 검색 단축키 \(key) (지금 \(plan.wasEnabled ? "켜짐" : "꺼져 있음")) → 꺼짐
        • Islet 검색창 단축키 (지금 \(isletNow)) → \(key)

        시스템 설정 › 키보드 › 키보드 단축키 › Spotlight 의 값만 바꾸고, 입력 소스 전환 같은 다른 단축키는 그대로 둡니다. 다시 로그인하지 않아도 바로 적용됩니다. 지금 값은 보관해 두고, 설정 › 검색창의 '원래대로' 를 누르면 그대로 되돌립니다.
        """ + warning
        alert.addButton(withTitle: "바꾸기")
        alert.addButton(withTitle: "취소")
        NSApp.activate(ignoringOtherApps: true)
        guard alert.runModal() == .alertFirstButtonReturn else { return }

        settings.values.takeover = SearchSettings.Takeover(originalEntry: SystemSearchShortcut.archive(entry),
                                                          previousHotKey: settings.values.hotKey,
                                                          movedHotKey: plan.combo)
        // 시스템 검색이 키를 먼저 놓아야 검색창이 받는다.
        SystemSearchShortcut.write(plan.hotkeys)
        var values = settings.values
        values.enabled = true
        values.hotKey = plan.combo
        settings.values = values
        IsletLog.search.info("시스템 검색 대신 쓰기 적용")
    }

    /// 보관해 둔 시스템 검색 단축키(원래 키·켜짐 상태)와 Islet 검색창의 이전 단축키로 되돌린다.
    public func restoreSystemSearch() {
        guard let takeover = settings.values.takeover else { return }
        // 검색창이 키를 먼저 놓아야 시스템 단축키가 깨끗이 돌아온다.
        var values = settings.values
        values.takeover = nil
        values.hotKey = takeover.previousHotKey
        settings.values = values
        let original = SystemSearchShortcut.unarchive(takeover.originalEntry)
        SystemSearchShortcut.write(SystemSearchShortcut.restoring(SystemSearchShortcut.readHotKeys(), original: original))
        IsletLog.search.info("시스템 검색 단축키 되돌림")
    }
}

#if DEBUG
public extension SearchFeature {
    /// 개발용 `--snapshot`: 예시 결과를 채운 검색창.
    static func snapshotView(query: String) -> AnyView {
        let suite = "com.islet.app.snapshot-search-\(UUID().uuidString)"
        let defaults = UserDefaults(suiteName: suite) ?? .standard
        let settings = SearchSettings(defaults: defaults)
        settings.values.searchFiles = false
        settings.values.searchWindows = false
        let usage = SearchUsageStore(directory: nil)
        let catalog = SearchCatalog()
        catalog.fillForSnapshot(apps: AppCatalog.scan(), commands: SystemCommands.all() + [
            SearchCommand(id: "keepAwake", title: "잠자기 방지 켜기", symbol: "cup.and.saucer.fill") {},
            SearchCommand(id: "window.leftHalf", title: "창 정렬: 왼쪽 절반", symbol: "rectangle.lefthalf.filled") {},
        ])
        let model = SearchModel(settings: settings, usage: usage, catalog: catalog)
        model.query = query
        defaults.removePersistentDomain(forName: suite)
        let height = SearchPanelController.height(rows: model.items.count, hasFooter: !model.items.isEmpty)
        return AnyView(SearchView(model: model, onHeightChange: {}).frame(height: height))
    }
}
#endif
