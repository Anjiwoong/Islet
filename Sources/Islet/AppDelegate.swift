import AppKit
import Carbon
import Combine
import SwiftUI
import IsletCore
import Launcher
import InputSource
import Window
import AppSwitcher
import Uninstaller
import KeepAwake
import Island
import KeyboardClean
import Clipboard
import AppVolume
import Snippets
import ColorPicker
import Microphone
import Display
import Search

@MainActor
final class AppDelegate: NSObject, NSApplicationDelegate {
    let general = GeneralFeature()
    let launcher = LauncherFeature()
    let inputSource = InputSourceFeature()
    let keepAwake = KeepAwakeFeature()
    let keyboardClean = KeyboardCleanFeature()
    let island = IslandFeature()
    let clipboard = ClipboardFeature()
    lazy var screenshots = ScreenshotsFeature(island: island)
    lazy var downloads = DownloadsFeature(island: island)
    let menuBarOrganizer = MenuBarOrganizerFeature()
    let appVolume = AppVolumeFeature()
    let snippets = SnippetsFeature()
    let colorPicker = ColorPickerFeature()
    let microphone = MicrophoneFeature()
    let display = DisplayFeature()
    let search = SearchFeature()
    let window = WindowFeature()
    lazy var apps = AppsFeature(launcher: launcher.store, inputSource: inputSource.store)
    lazy var notchLayout = LayoutFeature(kind: .notch) { [unowned self] in self.island.layoutPreview() }
    lazy var menuBarLayout = LayoutFeature(kind: .menuBar) { [unowned self] in AnyView(self.makePanel()) }

    /// 시작·종료 순서. 설정 창 사이드바 배치는 SettingsLayout 이 정한다.
    lazy var features: [IsletFeature] = [
        general,
        apps,
        launcher,
        search,
        inputSource,
        window,
        AppSwitcherFeature(),
        UninstallerFeature(),
        keepAwake,
        keyboardClean,
        clipboard,
        snippets,
        colorPicker,
        appVolume,
        microphone,
        display,
        island,
        screenshots,
        downloads,
        notchLayout,
        menuBarLayout,
        menuBarOrganizer,
    ]

    private var menuBar: MenuBarController!
    private lazy var settingsWindow = SettingsWindowController(features: features)
    private lazy var onboarding = OnboardingWindowController(
        clipboardRecording: .init(get: { [unowned self] in self.clipboard.settings.values.enabled },
                                  set: { [unowned self] in self.clipboard.settings.values.enabled = $0 }),
        clipboardHotKey: .init(get: { [unowned self] in self.clipboard.settings.values.hotKey },
                               set: { [unowned self] in self.clipboard.settings.values.hotKey = $0 }),
        openSettings: { [weak self] in self?.showSettings(page: "general") })
    let tools = QuickTools.shared
    private lazy var updater = AppUpdater(controls: general.updates)
    private var cancellables: Set<AnyCancellable> = []
    private var terminationSignal: DispatchSourceSignal?

    func applicationDidFinishLaunching(_ notification: Notification) {
        // 메뉴바 상주 앱이므로 창이 없어도 시스템이 자동 종료(automatic/sudden termination)하지 않게 한다.
        ProcessInfo.processInfo.disableAutomaticTermination("Islet 은 메뉴바에 상주하는 앱입니다")
        ProcessInfo.processInfo.disableSuddenTermination()
        // 보이지 않는 메인 메뉴: 설정 창 등 일반 창에서 ⌘W·⌘C/⌘V·⌘, 같은 표준 단축키가 동작하게 (HiddenMainMenu 참고).
        NSApp.mainMenu = HiddenMainMenu(settingsTarget: self, settingsAction: #selector(openSettings))
        general.permissionUsage = Self.permissionUsage(features)
        general.onShowOnboarding = { [weak self] in self?.onboarding.show() }
        connectQuickTools()
        connectSearch()
        if let dir = Snapshot.directory {
            renderSnapshots(to: dir)
            NSApp.terminate(nil)
            return
        }
        updater.start()
        menuBar = MenuBarController(panel: makePanel(), shortMenu: { [weak self] in self?.makeShortMenu() ?? NSMenu() })
        menuBar.onPanelWillOpen = { [weak self] in self?.menuBarOrganizer.organizer.panelWillOpen() }
        tools.onWillNavigate = { [weak self] in self?.menuBar.closePanel() }
        updateStatusIcon()
        NotificationCenter.default.addObserver(forName: IsletFeatureStatus.didChange, object: nil, queue: .main) { [weak self] _ in
            MainActor.assumeIsolated { self?.updateStatusIcon() }
        }
        features.filter(\.isImplemented).forEach { $0.start() }
        handleTerminationSignal()
        NotificationCenter.default.addObserver(forName: IsletSettingsNavigation.openPage, object: nil, queue: .main) { [weak self] note in
            let page = note.userInfo?[IsletSettingsNavigation.pageKey] as? String
            let appPath = note.userInfo?[IsletSettingsNavigation.appPathKey] as? String
            MainActor.assumeIsolated { self?.showSettings(page: page, appPath: appPath) }
        }
        onboarding.showIfNeeded()
    }

    func applicationWillTerminate(_ notification: Notification) {
        features.forEach { $0.stop() }
    }

    /// `kill`·업데이트 교체 등으로 SIGTERM 을 받아도 정상 종료 경로(기능 정지 → 숨긴 알림 배너 되돌리기 등)를 거친다.
    private func handleTerminationSignal() {
        signal(SIGTERM, SIG_IGN)
        let source = DispatchSource.makeSignalSource(signal: SIGTERM, queue: .main)
        source.setEventHandler {
            MainActor.assumeIsolated { NSApp.terminate(nil) }
        }
        source.resume()
        terminationSignal = source
    }

    /// Finder 등에서 이미 실행 중인 Islet 을 다시 열면 설정 창을 보여 준다.
    func applicationShouldHandleReopen(_ sender: NSApplication, hasVisibleWindows flag: Bool) -> Bool {
        openSettings()
        return false
    }

    private func makePanel() -> MenuBarPanel {
        MenuBarPanel(tools: tools, nowPlaying: island.nowPlaying,
                     requiredPermissions: features.flatMap(\.requiredPermissions))
    }

    /// 상태를 알리는 기능(키보드 청소 > 마이크 꺼짐 > 방해금지 > 잠자기 방지)이 켜져 있으면 그 아이콘, 아니면 기본 아이콘.
    private func updateStatusIcon() {
        let state: StatusIconState = keyboardClean.isActive ? .keyboardClean
            : microphone.showsMutedStatus ? .micMuted
            : QuietMode.shared.isOn ? .quiet
            : keepAwake.controller.isActive ? .keepAwake : .normal
        menuBar?.setIcon(state)
    }

    /// 오른쪽 클릭 메뉴: 짧게 (설정 · 로그인 시 자동 실행 · 종료).
    private func makeShortMenu() -> NSMenu {
        let menu = NSMenu()
        let settings = NSMenuItem(title: "설정…", action: #selector(openSettings), keyEquivalent: ",")
        settings.target = self
        menu.addItem(settings)
        let quiet = NSMenuItem(title: "방해금지", action: #selector(toggleQuietMode), keyEquivalent: "")
        quiet.target = self
        quiet.state = QuietMode.shared.isOn ? .on : .off
        quiet.image = NSImage(systemSymbolName: "moon", accessibilityDescription: nil)
        menu.addItem(quiet)
        general.makeMenuItems().forEach(menu.addItem)
        let update = NSMenuItem(title: "업데이트 확인…", action: #selector(checkForUpdates), keyEquivalent: "")
        update.target = self
        update.isEnabled = general.updates.isAvailable
        menu.addItem(update)
        menu.addItem(.separator())
        menu.addItem(NSMenuItem(title: "Islet 종료", action: #selector(NSApplication.terminate(_:)), keyEquivalent: "q"))
        return menu
    }

    @objc private func toggleQuietMode() {
        QuietMode.shared.toggle()
    }

    /// 메뉴바 패널·아일랜드 도구 탭이 쓰는 공용 모델에 각 기능의 상태와 동작을 연결한다.
    private func connectQuickTools() {
        tools.onCheckForUpdates = { [weak self] in self?.updater.checkForUpdates() }
        tools.onOpenClipboard = { [weak self] in self?.clipboard.showPopup() }
        tools.onOpenShelf = { [weak self] in self?.island.showShelf() }
        clipboard.history.$items.map(\.count).removeDuplicates()
            .sink { [tools] in tools.clipboardCount = $0 }.store(in: &cancellables)
        clipboard.settings.$values.map { $0.hotKey?.displayString ?? "" }.removeDuplicates()
            .sink { [tools] in tools.clipboardShortcut = $0 }.store(in: &cancellables)
        island.shelf.$items.map(\.count).removeDuplicates()
            .sink { [tools] in tools.shelfCount = $0 }.store(in: &cancellables)
        let controller = keepAwake.controller
        tools.onActivateKeepAwake = { controller.activate(for: $0) }
        tools.onDeactivateKeepAwake = { controller.deactivate() }
        controller.$isActive.combineLatest(controller.$endDate)
            .sink { [tools] active, end in
                tools.keepAwakeActive = active
                tools.keepAwakeEndDate = end
            }
            .store(in: &cancellables)

        tools.onToggleKeyboardClean = { [weak self] in
            self?.menuBar?.closePanel()
            self?.keyboardClean.toggle()
        }
        keyboardClean.$isActive.sink { [tools] in tools.keyboardCleanActive = $0 }.store(in: &cancellables)
        keyboardClean.settings.$durationSeconds.sink { [tools] in tools.keyboardCleanSeconds = $0 }.store(in: &cancellables)

        tools.onToggleInputSource = { [weak self] in
            InputSourceCatalog.toggleKoreanEnglish()
            self?.refreshInputSource()
        }
        refreshInputSource()
        DistributedNotificationCenter.default().publisher(for: Notification.Name(kTISNotifySelectedKeyboardInputSourceChanged as String))
            .receive(on: DispatchQueue.main)
            .sink { [weak self] _ in self?.refreshInputSource() }
            .store(in: &cancellables)
    }

    private func refreshInputSource() {
        guard let id = InputSourceCatalog.currentID() else { return }
        let name = InputSourceCatalog.available().first { $0.id == id }?.name ?? id
        tools.inputSourceLabel = InputSourceCatalog.shortLabel(id: id, name: name)
        tools.inputSourceName = name
    }

    @objc private func checkForUpdates() {
        updater.checkForUpdates()
    }

    @objc func openSettings() {
        settingsWindow.show()
    }

    func showSettings(page: String?, appPath: String? = nil) {
        if let appPath { apps.model.select(path: appPath) }
        settingsWindow.show(page: appPath != nil ? apps.id : page)
    }

    private func renderSnapshots(to dir: URL) {
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        let router = SettingsRouter()
        tools.clipboardCount = 24
        tools.shelfCount = 3
        for page in ["general", "apps", "search", "window", "keepAwake", "clipboard", "island", "notchLayout", "menuBarLayout", "menuBarOrganizer", "screenshots", "downloads", "snippets", "colorPicker", "appVolume", "microphone", "display"] {
            router.selection = page
            if page == "apps" { apps.model.select(path: "/System/Applications/Calculator.app") }
            Snapshot.render(SettingsRootView(features: features, router: router), size: CGSize(width: 880, height: 600),
                            name: "settings-\(page)", to: dir)
        }
        // 디스플레이: 예시 외장 모니터(4K 30Hz)에서 60Hz 를 고른 상태 · 메뉴바 패널 디스플레이 영역 (모드는 바꾸지 않음).
        Snapshot.render(DisplayFeature.snapshotSettingsView(), size: CGSize(width: 620, height: 900), name: "display-refresh-unavailable", to: dir)
        Snapshot.render(DisplayFeature.snapshotQuickView().padding(14).frame(width: 320).background(.regularMaterial, in: RoundedRectangle(cornerRadius: 16)).fixedSize(),
                        size: CGSize(width: 320, height: 130), name: "display-quick", to: dir, titled: false)
        // 첫 실행 안내: 환영 · 기능 소개 · 기록 선택 · 권한 · 완료.
        let onboardingModel = OnboardingModel()
        for (name, steps) in [("welcome", 0), ("feature", 1), ("recording", OnboardingContent.features.count + 1), ("permission", OnboardingContent.features.count + 2), ("done", onboardingModel.flow.steps.count - 1)] {
            onboardingModel.restart()
            for _ in 0..<steps { onboardingModel.flow.next() }
            Snapshot.render(OnboardingView(model: onboardingModel), size: OnboardingView.size, name: "onboarding-\(name)", to: dir)
        }
        // 메뉴바 패널: 잠자기 방지 2시간 켠 상태로.
        tools.keepAwakeActive = true
        tools.keepAwakeSelection = tools.keepAwakeDurations[2]
        tools.keepAwakeEndDate = Date().addingTimeInterval(5050)
        Snapshot.render(makePanel().background(.regularMaterial, in: RoundedRectangle(cornerRadius: 16)).fixedSize(),
                        size: CGSize(width: 320, height: 380), name: "menubar-panel", to: dir, titled: false)
        #if DEBUG
        // 아일랜드 펼친 상태: 도구 탭, 음악 탭.
        tools.inputSourceLabel = "한"
        Snapshot.render(island.snapshotView(tab: .tools), size: CGSize(width: 700, height: 240), name: "island-tools", to: dir, titled: false)
        island.nowPlaying.setPreview(NowPlayingInfo(title: "Midnight Harbor", artist: "Low Tide Club", album: "Islet Sessions",
                                                    duration: 197, elapsed: 72, timestamp: Date(), playbackRate: 1, isPlaying: true))
        Snapshot.render(island.snapshotView(tab: .music), size: CGSize(width: 700, height: 240), name: "island-music", to: dir, titled: false)
        // 날개형 이벤트·알림 (높이는 노치 그대로)
        // 실제 알림 목록은 건드리지 않도록 예시 목록으로 바꿔 그린다.
        let demoInbox = NotificationInbox()
        demoInbox.add(.init(appName: "메일", appBundleIdentifier: "com.apple.mail", title: "박서준",
                            subtitle: "디자인 시안", body: "시안 2-A 로 확정됐습니다", date: Date().addingTimeInterval(-3600)))
        demoInbox.add(.init(appName: "메시지", appBundleIdentifier: "com.apple.MobileSMS", title: "김민지",
                            subtitle: nil, body: "오늘 저녁 7시에 강남역에서 보는 거 맞지?", date: Date().addingTimeInterval(-600)))
        demoInbox.add(.init(appName: "메시지", appBundleIdentifier: "com.apple.MobileSMS", title: "김민지",
                            subtitle: nil, body: "늦으면 연락 줘!"))
        let events: [(String, IsletEvent)] = [
            ("notice-message", IsletEvent(kind: .appNotification, symbol: "app.badge.fill", title: "김민지",
                                        detail: "오늘 저녁 7시에 강남역에서 보는 거 맞지? 늦으면 연락 줘!", appBundleIdentifier: "com.apple.MobileSMS")),
            ("notice-volume", IsletEvent(kind: .volume, symbol: "speaker.wave.2.fill", title: "볼륨", progress: 0.62)),
            ("notice-input", IsletEvent(kind: .inputSource, symbol: "keyboard", title: "한국어", detail: "2벌식")),
            ("notice-power", IsletEvent(kind: .power, symbol: "battery.100.bolt", title: "충전 중", detail: "85%")),
        ]
        for (name, event) in events {
            Snapshot.render(island.snapshotView(tab: .music, event: event), size: CGSize(width: 1100, height: 240), name: name, to: dir, titled: false)
        }
        // 다른 앱 알림: 짧은 알림 · 긴 제목·본문 · 보낸 사람 사진 · 여러 개가 연달아 온 경우.
        let photo = "/Library/User Pictures/Animals/Parrot.heic"
        let notices: [(String, IsletEvent)] = [
            ("short", IsletEvent(kind: .appNotification, symbol: "app.badge.fill", title: "김민지", detail: "응 좋아!",
                                 appBundleIdentifier: "com.apple.MobileSMS")),
            ("long", IsletEvent(kind: .appNotification, symbol: "app.badge.fill", title: "박서준 — 2분기 디자인 시스템 개편 일정과 시안 검토 요청",
                                detail: "안녕하세요, 지난주 회의에서 이야기한 대로 시안 2-A 와 2-B 를 정리해 공유드립니다. 색상 토큰과 간격 규칙이 바뀌었으니 목요일 오후 3시 회의 전까지 검토해 주시고, 의견은 문서에 댓글로 남겨 주세요. 감사합니다!",
                                appBundleIdentifier: "com.apple.mail")),
            ("image", IsletEvent(kind: .appNotification, symbol: "app.badge.fill", title: "이도윤", detail: "사진을 보냈습니다. 어제 찍은 거!",
                                 appBundleIdentifier: "com.apple.MobileSMS", imagePath: photo)),
        ]
        let noticeSize = CGSize(width: 1100, height: 300)
        for (name, event) in notices {
            Snapshot.render(island.snapshotNoticeView(event: event), size: noticeSize, name: "island-notice-\(name)", to: dir, titled: false)
        }
        Snapshot.render(island.snapshotNoticeView(event: notices[0].1, stacked: 2), size: noticeSize, name: "island-notice-stack", to: dir, titled: false)
        Snapshot.render(island.snapshotNoticeView(event: notices[1].1, hovering: true), size: noticeSize, name: "island-notice-hover", to: dir, titled: false)
        Snapshot.render(island.snapshotNoticeView(event: notices[2].1, notch: false), size: noticeSize, name: "island-notice-nonotch", to: dir, titled: false)
        Snapshot.render(island.snapshotView(tab: nil, inbox: demoInbox), size: CGSize(width: 700, height: 240), name: "island-unread", to: dir, titled: false)
        Snapshot.render(island.snapshotView(tab: .alerts, inbox: demoInbox), size: CGSize(width: 700, height: 240), name: "island-alerts", to: dir, titled: false)
        // 둘레 화면 버튼 시안: 아래 둘레 · 양옆 둘레 (실제 설정은 건드리지 않도록 임시 구성으로).
        let suite = "com.islet.app.snapshot-\(UUID().uuidString)"
        if let demoDefaults = UserDefaults(suiteName: suite) {
            let demoLayout = QuickLayoutStore(defaults: demoDefaults)
            for placement in IslandButtonPlacement.allCases {
                demoLayout.values.buttonPlacement = placement
                Snapshot.render(island.snapshotView(tab: .music, inbox: demoInbox, layout: demoLayout), size: CGSize(width: 760, height: 240),
                                name: "island-ring-\(placement.rawValue)", to: dir, titled: false)
            }
            demoDefaults.removePersistentDomain(forName: suite)
        }
        // 클립보드 기록 팝업: 예시 기록으로 (실제 기록은 건드리지 않음).
        let clipDir = FileManager.default.temporaryDirectory.appendingPathComponent("islet-snapshot-clip-\(UUID().uuidString)")
        let demoHistory = ClipboardHistory(directory: clipDir)
        let now = Date()
        demoHistory.add(.files(["/System/Applications/Calculator.app"], source: "com.apple.finder", date: now.addingTimeInterval(-3600 * 26)))
        demoHistory.add(.text("https://github.com/Anjiwoong/Islet", source: "com.apple.Safari", date: now.addingTimeInterval(-3600 * 3)))
        demoHistory.add(.text("회의 시간: 목요일 오후 3시, 3층 대회의실", source: "com.apple.Notes", date: now.addingTimeInterval(-1800)))
        demoHistory.add(.text("swift build -c release", source: "com.apple.Terminal", date: now.addingTimeInterval(-240)))
        demoHistory.add(.text("안녕하세요! 보내 주신 시안 잘 받았습니다.\n내일 오전까지 의견 정리해서 드릴게요.", source: "com.apple.mail", date: now.addingTimeInterval(-60)))
        if let first = demoHistory.items.last { demoHistory.togglePin(first.id) }
        Snapshot.render(ClipboardFeature.snapshotView(history: demoHistory), size: CGSize(width: 460, height: 500), name: "clipboard-popup", to: dir, titled: false)
        try? FileManager.default.removeItem(at: clipDir)
        // 보관함: 파일 몇 개를 담은 임시 보관함으로 (실제 보관함은 건드리지 않음).
        let shelfDir = FileManager.default.temporaryDirectory.appendingPathComponent("islet-snapshot-shelf-\(UUID().uuidString)")
        let demoShelf = ShelfStore(directory: shelfDir.appendingPathComponent("store"))
        let demoFiles = ["회의록.txt", "디자인 시안.png", "견적서.rtf", "발표 자료.key", "로고.svg"].map { shelfDir.appendingPathComponent($0) }
        try? FileManager.default.createDirectory(at: shelfDir, withIntermediateDirectories: true)
        demoFiles.forEach { FileManager.default.createFile(atPath: $0.path, contents: Data("islet".utf8)) }
        Snapshot.render(island.snapshotView(tab: .shelf, shelf: ShelfStore(directory: shelfDir.appendingPathComponent("empty")), dropTargeted: true),
                        size: CGSize(width: 700, height: 240), name: "island-shelf-drop", to: dir, titled: false)
        demoShelf.add(demoFiles.reversed(), mode: .reference)
        Snapshot.render(island.snapshotView(tab: .shelf, shelf: demoShelf), size: CGSize(width: 700, height: 240), name: "island-shelf", to: dir, titled: false)
        // 접힌 모양(상시 표시): 재생 중(넓어지지 않음) · 재생 중 + 안 읽은 알림 · 노치 없는 화면 · 보관함만. 빨간 점선은 (가상) 노치 자리.
        let emptyShelf = ShelfStore(directory: shelfDir.appendingPathComponent("empty-collapsed"))
        let collapsedSize = CGSize(width: 700, height: 240)
        Snapshot.render(island.snapshotView(tab: nil, shelf: emptyShelf, inbox: NotificationInbox(), markNotch: true),
                        size: collapsedSize, name: "island-collapsed-playing", to: dir, titled: false)
        Snapshot.render(island.snapshotView(tab: nil, shelf: emptyShelf, inbox: demoInbox, markNotch: true),
                        size: collapsedSize, name: "island-collapsed-playing-unread", to: dir, titled: false)
        Snapshot.render(island.snapshotView(tab: nil, shelf: emptyShelf, inbox: NotificationInbox(), notch: false, markNotch: true),
                        size: collapsedSize, name: "island-collapsed-playing-nonotch", to: dir, titled: false)
        island.nowPlaying.setPreview(nil)
        Snapshot.render(island.snapshotView(tab: nil, shelf: demoShelf, inbox: NotificationInbox(), markNotch: true),
                        size: collapsedSize, name: "island-collapsed-shelf", to: dir, titled: false)
        try? FileManager.default.removeItem(at: shelfDir)
        // 검색창: 초성 · 한영 오타 · 계산 · 단위 변환 · 웹 키워드 · 명령.
        for (name, query) in [("initials", "ㄱㅅㄱ"), ("typo", "rPtksrl"), ("calc", "1,200*(3+4)+10%"), ("convert", "30평"),
                              ("web", "g 날씨"), ("command", "창 정렬 왼"), ("empty", "")] {
            Snapshot.render(SearchFeature.snapshotView(query: query), size: CGSize(width: 680, height: 500), name: "search-\(name)", to: dir, titled: false)
        }
        Snapshot.render(AppSwitcherFeature.snapshotView(), size: CGSize(width: 6 * 120 + 5 * 10 + 32, height: 152),
                        name: "app-switcher", to: dir, titled: false)
        #endif
        for state in [StatusIconState.normal, .keepAwake, .keyboardClean, .micMuted, .quiet] {
            let icon = Image(nsImage: StatusIcon.image(state)).resizable().frame(width: 72, height: 48)
            Snapshot.render(icon.padding(8), size: CGSize(width: 88, height: 64), name: "statusicon-\(state)", to: dir, titled: false)
        }
    }

    /// 권한 → 그 권한이 필요한 기능 이름 (+ 선택적으로 쓰는 곳).
    static func permissionUsage(_ features: [IsletFeature]) -> [Permission: [String]] {
        var usage: [Permission: [String]] = [:]
        for feature in features {
            for permission in feature.requiredPermissions { usage[permission, default: []].append(feature.title) }
        }
        usage[.screenRecording, default: []].append("앱 스위처 창 미리보기 (선택)")
        usage[.accessibility, default: []].append(contentsOf: ["볼륨·밝기 키를 아일랜드로 (선택)", "검색창의 열린 창 찾기·화면 잠금 (선택)"])
        usage[.inputMonitoring, default: []].append(contentsOf: ["키보드 청소 · 앱 스위처 키 입력 감지 (선택)"])
        usage[.bluetooth, default: []].append("아일랜드 기기 연결 알림 (선택)")
        return usage
    }
}
