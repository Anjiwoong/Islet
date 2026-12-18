import AppKit
import Combine
import SwiftUI
import IsletCore

/// 다이내믹 아일랜드: 화면 상단 가운데(노치 없는 외장 모니터 포함)에 음악 컨트롤과 이벤트를 띄운다.
@MainActor
public final class IslandFeature: IsletFeature {
    public let id = "island"
    public let title = "아일랜드"
    public let systemImage = "capsule"

    public let settings: IslandSettings
    public let nowPlaying = NowPlayingCenter()
    /// 받은 알림 목록 (재시작 후에도 최근 것 유지).
    public let inbox: NotificationInbox
    /// 노치로 끌어 온 파일 보관함 (재시작 후에도 유지).
    public let shelf = ShelfStore()
    /// 최근 스크린샷 (시스템 스크린샷 저장 위치 감시).
    public let screenshots = ScreenshotStore()
    /// 다운로드 폴더에 새로 받은 파일.
    public let downloads = DownloadsStore()
    private lazy var manager = IslandManager(settings: settings, nowPlaying: nowPlaying, inbox: inbox, shelf: shelf, screenshots: screenshots,
                                             downloads: downloads)
    private let mirror = NotificationMirror()
    /// 앱 번들 ID → 그 앱의 마지막 배너 ID (누르면 그 배너를 열기).
    private var lastBanner: [String: String] = [:]
    /// 아일랜드가 알림 카드로 실제로 보여 준 배너 ID (이것만 시스템 배너를 숨긴다).
    private var shownBannerIDs: [String: Date] = [:]
    private var installedApps: [InstalledApp] = []
    private var appsObservation: AppCatalogObservation?
    private var permissionTimer: Timer?
    private let power = PowerMonitor()
    private let bluetooth = BluetoothMonitor()
    private let volume = VolumeMonitor()
    private let brightness = BrightnessMonitor()
    private let mediaKeys = MediaKeyController()
    private var eventObserver: NSObjectProtocol?
    private var activationObserver: NSObjectProtocol?
    private var cancellables: Set<AnyCancellable> = []

    public init(settings: IslandSettings? = nil, inbox: NotificationInbox? = nil) {
        let settings = settings ?? IslandSettings()
        self.settings = settings
        self.inbox = inbox ?? NotificationInbox(fileURL: NotificationInbox.defaultFileURL, retention: settings.values.notificationRetention)
    }

    /// 다른 앱 알림을 켜면 손쉬운 사용 권한이 필요하다 (설정 창 배너·점·칩).
    public var requiredPermissions: [Permission] {
        settings.values.showAppNotifications || settings.values.replaceSystemHUD ? [.accessibility] : []
    }

    public func start() {
        manager.start()
        inbox.startAutoPrune()
        manager.onOpenApp = { [weak self] bid in self?.openNotificationApp(bid) }
        inbox.onDismissNative = { [weak self] item in
            guard let self, let id = item.bannerID else { return false }
            return self.mirror.close(bannerID: id)
        }
        inbox.onOpen = { [weak self] item in self?.open(item) }
        activationObserver = NSWorkspace.shared.notificationCenter.addObserver(
            forName: NSWorkspace.didActivateApplicationNotification, object: nil, queue: .main) { [weak self] note in
            let bid = (note.userInfo?[NSWorkspace.applicationUserInfoKey] as? NSRunningApplication)?.bundleIdentifier
            MainActor.assumeIsolated { self?.appActivated(bid) }
        }
        QuickTools.shared.onShowSystemStatus = { [weak self] in self?.manager.showTab(.system) }
        QuickTools.shared.onShowAppVolume = { [weak self] in self?.manager.showTab(.music, appVolume: true) }
        screenshots.onNewShot = { shot in
            IsletEvents.post(IsletEvent(kind: .screenshot, symbol: "camera.viewfinder", title: "스크린샷",
                                        detail: "눌러서 보기 · 끌어서 놓기", duration: 4.5, imagePath: shot.path))
        }
        downloads.onArrivals = { arrivals in
            IsletEvents.post(IsletEvent(kind: .download, symbol: "arrow.down.circle.fill", title: "받은 파일",
                                        detail: DownloadArrivals.summary(arrivals.map(\.name)), duration: 4.5,
                                        filePaths: arrivals.map(\.path)))
        }
        mirror.onBanner = { [weak self] banner in self?.handle(banner) }
        mirror.shouldHideNative = { [weak self] banner in
            guard let self else { return false }
            return SystemBannerPolicy.shouldHide(showAppNotifications: self.settings.values.showAppNotifications,
                                                 hideSystemBanners: self.settings.values.hideSystemBanners,
                                                 shownByIsland: self.shownBannerIDs[banner.id] != nil)
        }
        appsObservation = AppCatalogMonitor.shared.observe { [weak self] apps in self?.installedApps = apps }
        settings.onChange = { [weak self] in self?.applySettings() }
        eventObserver = NotificationCenter.default.addObserver(forName: IsletEvents.notification, object: nil, queue: .main) { [weak self] note in
            guard let event = IsletEvents.event(from: note) else { return }
            MainActor.assumeIsolated { _ = self?.manager.show(event) }
        }
        nowPlaying.onTrackChange = { info in
            IsletEvents.post(IsletEvent(kind: .music, symbol: "music.note", title: info.title, detail: info.artist))
        }
        inbox.$items
            .map { $0.contains { !$0.isRead } }
            .removeDuplicates()
            .receive(on: DispatchQueue.main)
            .sink { [weak self] _ in self?.manager.collapsedActivityChanged() }
            .store(in: &cancellables)
        // 방해금지를 켜고 끄면 접힌 노치 모양(재생·알림 날개)을 다시 정한다.
        QuietMode.shared.$isOn
            .removeDuplicates()
            .receive(on: DispatchQueue.main)
            .sink { [weak self] _ in self?.manager.collapsedActivityChanged() }
            .store(in: &cancellables)
        shelf.$items
            .map(\.count)
            .removeDuplicates()
            .receive(on: DispatchQueue.main)
            .sink { [weak self] _ in self?.manager.collapsedActivityChanged() }
            .store(in: &cancellables)
        let post: (IsletEvent) -> Void = { IsletEvents.post($0) }
        power.onEvent = post
        bluetooth.onEvent = post
        volume.onEvent = post
        brightness.onEvent = post
        mediaKeys.onEvent = post
        mediaKeys.onBrightnessSet = { [weak self] in self?.brightness.noteChanged(to: $0) }
        mediaKeys.canShow = { [weak self] kind in self?.manager.canShowCached(kind) ?? false }
        manager.onShowabilityChange = { [weak self] in self?.mediaKeys.refresh() }
        applySettings()
        power.start()
        bluetooth.start()
        volume.start()
    }

    public func stop() {
        mirror.stop()
        appsObservation?.cancel(); appsObservation = nil
        shownBannerIDs.removeAll()
        inbox.stopAutoPrune()
        screenshots.stop()
        downloads.stop()
        permissionTimer?.invalidate(); permissionTimer = nil
        manager.stop()
        nowPlaying.stop()
        power.stop(); bluetooth.stop(); volume.stop(); brightness.stop()
        mediaKeys.setEnabled(false)
        manager.onShowabilityChange = nil
        if let eventObserver { NotificationCenter.default.removeObserver(eventObserver) }
        if let activationObserver { NSWorkspace.shared.notificationCenter.removeObserver(activationObserver) }
        activationObserver = nil
        eventObserver = nil
        cancellables.removeAll()
    }

    /// 펼친 아일랜드의 보관함 탭 열기 (메뉴바 패널 '파일 보관함').
    public func showShelf() {
        guard settings.values.shelfEnabled, manager.showShelf() else {
            IsletSettingsNavigation.open(page: id)
            return
        }
    }

    public func makeSettingsView() -> AnyView {
        AnyView(IslandSettingsView(settings: settings, nowPlaying: nowPlaying, shelf: shelf, inbox: inbox))
    }

    // MARK: 다른 앱 알림

    private func source(of banner: NotificationMirror.Banner) -> NotificationSourceResolver.App? {
        NotificationSourceResolver.resolve(header: banner.appName, summary: banner.summary, title: banner.title,
                                           among: NotificationSourceResolver.candidates(installed: installedApps))
    }

    /// 알림 받을 앱 설정(모든 앱·제외 목록 / 고른 앱만)에 따라 거른다.
    private func isFiltered(_ app: NotificationSourceResolver.App?) -> Bool {
        !NotificationAppFilter.allows(bundleIdentifier: app?.bundleIdentifier, settings: settings.values)
    }

    private func handle(_ banner: NotificationMirror.Banner) {
        guard settings.values.showAppNotifications else { return }
        let app = source(of: banner)
        guard !isFiltered(app) else {
            IsletLog.notifications.debug("알림 받지 않는 앱: \(app?.bundleIdentifier ?? "앱 알 수 없음", privacy: .private)")
            return
        }
        // Islet 자신의 알림은 다시 띄우지 않는다.
        if app?.bundleIdentifier == Bundle.main.bundleIdentifier { return }
        let appName = app?.name ?? banner.appName ?? banner.title
        IsletLog.notifications.debug("배너 → 아일랜드: \(app?.bundleIdentifier ?? "앱 알 수 없음", privacy: .private)")
        let item = NotificationInbox.Item(appName: appName, appBundleIdentifier: app?.bundleIdentifier,
                                          title: banner.title, subtitle: banner.subtitle, body: banner.body, bannerID: banner.id)
        // 지금 보고 있는 앱의 알림은 노치에 잠깐 띄우기만 하고 목록·개수에는 쌓지 않는다 (설정에 따라).
        let stored = inbox.receive(item, frontmostBundleIdentifier: NSWorkspace.shared.frontmostApplication?.bundleIdentifier,
                                   behavior: settings.values.seenBehavior)
        if !stored { IsletLog.notifications.debug("보고 있는 앱의 알림 → 목록에 쌓지 않음") }
        if let bid = app?.bundleIdentifier { lastBanner[bid] = banner.id }
        // 전체 화면·펼친 상태·아일랜드 창 없음이면 알림 카드가 뜨지 않으므로 시스템 배너를 그대로 둔다.
        let now = Date()
        shownBannerIDs = shownBannerIDs.filter { now.timeIntervalSince($0.value) < 15 * 60 }
        // 방해금지 중에는 카드를 띄우지 않고 목록에만 조용히 쌓으므로, 시스템 배너 숨기기를 켰다면 배너도 숨긴다.
        if manager.canShowNow(.appNotification) || QuietMode.shared.isOn { shownBannerIDs[banner.id] = now }
        IsletEvents.post(IsletEvent(kind: .appNotification, symbol: "app.badge.fill", title: banner.title,
                                    detail: item.message.isEmpty ? nil : item.message,
                                    appBundleIdentifier: app?.bundleIdentifier,
                                    duration: settings.values.notificationSeconds))
    }

    /// 알림을 누르면: 배너가 아직 있으면 배너를 누른 것처럼(그 대화로), 아니면 앱을 연다.
    private func openNotificationApp(_ bundleIdentifier: String) {
        if let id = lastBanner[bundleIdentifier], mirror.press(bannerID: id) { return }
        guard let url = NSWorkspace.shared.urlForApplication(withBundleIdentifier: bundleIdentifier) else { return }
        let config = NSWorkspace.OpenConfiguration()
        config.activates = true
        NSWorkspace.shared.openApplication(at: url, configuration: config)
    }

    /// 알림을 보낸 앱이 앞으로 오면 바로 그 앱 알림을 목록에서 지우거나 읽음 처리 (설정에 따라).
    private func appActivated(_ bundleIdentifier: String?) {
        guard let bundleIdentifier, settings.values.seenBehavior != .keep, inbox.hasItems(from: bundleIdentifier) else { return }
        let n = inbox.appWasSeen(bundleIdentifier: bundleIdentifier, behavior: settings.values.seenBehavior)
        IsletLog.notifications.debug("\(bundleIdentifier, privacy: .private) 을 열어 확인 → 알림 \(n)개 \(self.settings.values.seenBehavior.rawValue, privacy: .public)")
    }

    /// 목록의 알림 열기: 배너가 아직 있으면 배너를 누른 것처럼(그 대화로), 아니면 앱을 연다.
    private func open(_ item: NotificationInbox.Item) {
        inbox.markRead(item.id)
        manager.collapseAll()
        if let id = item.bannerID, mirror.press(bannerID: id) { return }
        NotificationInbox.openApp(item)
    }

    private func updateMirror() {
        if settings.values.showAppNotifications {
            mirror.start()
            if !settings.values.hideSystemBanners { mirror.restoreNative() }
            // 권한이 나중에 생기면 다시 붙는다.
            if permissionTimer == nil {
                permissionTimer = Timer.scheduledTimer(withTimeInterval: 3, repeats: true) { [weak self] _ in
                    MainActor.assumeIsolated { self?.mirror.retryIfNeeded() }
                }
            }
        } else {
            mirror.stop()
            permissionTimer?.invalidate(); permissionTimer = nil
        }
    }

    private func applySettings() {
        updateMirror()
        inbox.retention = settings.values.notificationRetention
        screenshots.limit = settings.values.screenshotKeepCount
        if settings.values.screenshotsEnabled { screenshots.start() } else { screenshots.stop() }
        downloads.limit = settings.values.downloadsKeepCount
        if settings.values.downloadsEnabled { downloads.start() } else { downloads.stop() }
        if settings.values.showMusic { nowPlaying.start() } else { nowPlaying.stop() }
        // 밝기는 폴링이므로 표시할 때만 돌린다.
        if settings.shows(.brightness) { brightness.start() } else { brightness.stop() }
        manager.rebuild()
        mediaKeys.setEnabled(settings.values.replaceSystemHUD)
    }
}

/// 설정 › 아일랜드 맨 위의 방해금지 토글.
struct QuietModeSection: View {
    @ObservedObject var quiet = QuietMode.shared

    var body: some View {
        Section {
            Toggle(isOn: $quiet.isOn) {
                Label("방해금지", systemImage: quiet.isOn ? "moon.fill" : "moon")
                Text("켜 둔 동안 다른 앱 알림·곡 변경·충전·기기 연결·받은 파일·마이크 사용·입력기 자동 전환으로 노치가 저절로 뜨거나 넓어지지 않습니다. 알림은 목록에 조용히 쌓이고, 마우스를 올리거나 클릭하면 평소처럼 펼쳐집니다. 볼륨·밝기 키처럼 직접 누른 키의 표시는 그대로 보입니다.")
                    .font(.caption).foregroundStyle(.secondary)
            }
        } footer: {
            Text("메뉴바 아이콘을 오른쪽 클릭한 메뉴, 메뉴바 패널, 펼친 아일랜드 오른쪽 위의 달 버튼으로도 켜고 끌 수 있습니다. 켜져 있으면 메뉴바 아이콘에 달이 보입니다.")
                .font(.caption).foregroundStyle(.secondary)
        }
    }
}

struct IslandSettingsView: View {
    @ObservedObject var settings: IslandSettings
    @ObservedObject var nowPlaying: NowPlayingCenter
    @ObservedObject var shelf: ShelfStore
    @ObservedObject var inbox: NotificationInbox
    @State private var screens: [(id: String, name: String, hasNotch: Bool)] = []

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text("맥북 내장(노치) 화면 상단 가운데에 노치를 감싸는 아일랜드를 띄웁니다. 볼륨·밝기·충전·입력기·곡 변경은 노치 양옆으로 넓어지며 잠깐 보이고(왼쪽: 아이콘, 오른쪽: 짧은 글), 다른 앱 알림은 노치 아래로 넓은 카드가 펼쳐져 보입니다. 마우스를 올리거나 클릭하면 아래로 펼쳐져 음악·도구·보관함·알림 탭이 나옵니다. 외장 모니터는 기본으로 꺼져 있으며 아래에서 화면별로 켤 수 있습니다.")
                .foregroundStyle(.secondary)

            Form {
                QuietModeSection()
                Section("화면") {
                    ForEach(screens, id: \.id) { screen in
                        Toggle(isOn: Binding(get: { settings.isEnabled(screen: screen.id, hasNotch: screen.hasNotch) },
                                             set: { settings.setEnabled($0, screen: screen.id, hasNotch: screen.hasNotch) })) {
                            Label(screen.name, systemImage: screen.hasNotch ? "laptopcomputer" : "display")
                            Text(screen.hasNotch ? "노치 화면" : "노치 없음").font(.caption).foregroundStyle(.secondary)
                        }
                    }
                    Toggle(isOn: $settings.values.eventsOnMainScreenWithoutNotch) {
                        Text("노치 화면이 없을 때 이벤트만 주 모니터에 잠깐 표시")
                        Text("뚜껑을 닫고 외장 모니터만 쓸 때 볼륨·입력기 등 이벤트를 주 모니터 상단에 2초 정도 띄웁니다.")
                            .font(.caption).foregroundStyle(.secondary)
                    }
                    Picker("노치 없는 화면에서 위치", selection: $settings.values.placement) {
                        ForEach(IslandPlacement.allCases, id: \.self) { Text($0.title).tag($0) }
                    }
                    Picker(selection: $settings.values.externalSize) {
                        ForEach(IslandExternalSize.allCases, id: \.self) { Text($0.title).tag($0) }
                    } label: {
                        Text("외부 모니터 크기")
                        Text("노치 없는 외부 모니터에서 아일랜드·알림·펼친 화면의 크기입니다. 자동은 화면 크기와 메뉴바 높이에 맞춰 줄이고, 크게는 맥북 노치 화면과 같은 크기입니다.")
                            .font(.caption).foregroundStyle(.secondary)
                    }
                    Toggle("전체화면 앱에서는 숨기기", isOn: $settings.values.hideInFullscreen)
                    Toggle("마우스를 올리면 펼치기 (끄면 클릭으로만)", isOn: $settings.values.expandOnHover)
                }
                Section("음악") {
                    Toggle(isOn: $settings.values.showMusic) {
                        Text("지금 재생 중 표시 · 컨트롤")
                        Text("곡이 바뀔 때 노치 양옆에 제목과 아티스트가 잠깐 보이고, 펼친 아일랜드의 음악 화면에서 재생을 제어합니다. 재생하는 동안에도 접힌 노치는 넓어지지 않아 앱 메뉴와 메뉴바 아이콘을 가리지 않습니다.")
                            .font(.caption).foregroundStyle(.secondary)
                    }
                    LabeledContent("정보 출처", value: nowPlaying.backend.description)
                    if let info = nowPlaying.info {
                        LabeledContent("지금 재생 중", value: [info.title, info.artist].compactMap { $0 }.joined(separator: " — "))
                    }
                }
                Section {
                    Toggle(isOn: $settings.values.showAppNotifications) {
                        Text("다른 앱 알림을 아일랜드에 표시")
                        Text("메신저·메일 등 화면에 뜨는 알림 배너를 읽어 노치 아래로 펼쳐지는 카드에 앱 아이콘·제목·본문(최대 3줄)으로 보여 줍니다. 누르면 그 앱(대화)을 엽니다. 손쉬운 사용 권한이 필요합니다.")
                            .font(.caption).foregroundStyle(.secondary)
                    }
                    if settings.values.showAppNotifications {
                        Toggle(isOn: $settings.values.hideSystemBanners) {
                            Text("시스템 배너는 숨기고 아일랜드에만 표시")
                            Text("오른쪽 위 알림 배너를 화면 밖으로 치웁니다. 알림 센터 목록에는 그대로 남고, 알림 센터를 열면 원래대로 돌아옵니다. 알림을 받지 않는 앱, 그리고 전체 화면이거나 아일랜드를 펼쳐 둬서 아일랜드에 뜨지 못한 알림은 숨기지 않습니다.")
                                .font(.caption).foregroundStyle(.secondary)
                        }
                        Stepper(value: $settings.values.notificationSeconds, in: 2...15, step: 1) {
                            LabeledContent("표시 시간", value: "\(Int(settings.values.notificationSeconds))초")
                        }
                        Toggle(isOn: $settings.values.showUnreadBadge) {
                            Text("안 읽은 알림이 있는 앱 수를 접힌 노치 옆에 표시")
                            Text("펼친 아일랜드의 '알림' 탭을 열면 읽음으로 바뀌어 배지가 사라집니다.")
                                .font(.caption).foregroundStyle(.secondary)
                        }
                        Picker(selection: $settings.values.seenBehavior) {
                            ForEach(NotificationSeenBehavior.allCases, id: \.self) { Text($0.title).tag($0) }
                        } label: {
                            Text("알림을 보낸 앱을 직접 열면")
                            Text("앱을 앞으로 가져오면 바로 처리합니다. 그 앱을 보고 있는 중에 온 알림은 노치에 잠깐 보여 주기만 하고 목록에 쌓지 않습니다(읽음 표시만 고르면 읽음으로 넣음). 배지는 안 읽은 알림만 셉니다.")
                                .font(.caption).foregroundStyle(.secondary)
                        }
                        Picker("목록 보관 개수", selection: $settings.values.notificationKeepCount) {
                            ForEach(IslandSettings.Values.keepCountChoices, id: \.self) { Text("최근 \($0)개").tag($0) }
                        }
                        Picker("목록 보관 기간", selection: $settings.values.notificationKeepDays) {
                            ForEach(IslandSettings.Values.keepDayChoices, id: \.self) { Text($0 == 1 ? "하루" : "\($0)일").tag($0) }
                        }
                        LabeledContent("받은 알림") {
                            HStack {
                                Text("\(inbox.items.count)개 · 안 읽음 \(inbox.unreadCount)개").monospacedDigit()
                                Button("모두 지우기") { inbox.clear() }
                                    .disabled(inbox.items.isEmpty)
                            }
                        }
                        NotificationAppRows(settings: settings, inbox: inbox)
                    }
                } header: {
                    Text("다른 앱 알림")
                } footer: {
                    Text("알림 센터 데이터베이스는 읽지 않고, 화면에 뜬 배너만 읽어 이 Mac 에만 저장합니다. 펼친 아일랜드의 '알림' 탭에서 앱별로 다시 보고 지울 수 있으며, 배너가 아직 떠 있는 동안 지우면 알림 센터에서도 함께 닫힙니다. 미리보기를 끈 앱은 배너에 보이는 문구만 표시됩니다.")
                        .font(.caption).foregroundStyle(.secondary)
                }
                Section {
                    Toggle(isOn: $settings.values.shelfEnabled) {
                        Text("파일을 노치로 끌어 와 보관")
                        Text("파일을 노치 위로 끌어 오면 아일랜드가 펼쳐지며 놓을 곳이 보입니다. 펼친 아일랜드의 '보관함' 탭에서 다른 앱이나 Finder 로 다시 끌어낼 수 있고, 보관 중이면 접힌 노치 옆에 개수가 보입니다.")
                            .font(.caption).foregroundStyle(.secondary)
                    }
                    if settings.values.shelfEnabled {
                        Picker("보관 방식", selection: $settings.values.shelfMode) {
                            ForEach(ShelfStorageMode.allCases, id: \.self) { Text($0.title).tag($0) }
                        }
                        Text(settings.values.shelfMode == .reference
                             ? "원본 위치만 기억합니다. 원본을 지우면 보관함에서도 사라지고, 옮기면 따라갑니다."
                             : "Islet 보관 폴더에 복사해 둡니다. 원본을 지워도 남고, 보관함에서 빼면 복사본만 지웁니다.")
                            .font(.caption).foregroundStyle(.secondary)
                        LabeledContent("보관 중") {
                            HStack {
                                Text("\(shelf.items.count)개")
                                Button("모두 비우기") { shelf.removeAll() }
                                    .disabled(shelf.items.isEmpty)
                            }
                        }
                    }
                } header: {
                    Text("파일 보관함")
                } footer: {
                    Text("원본 파일은 옮기지 않습니다. 보관 목록은 이 Mac 에만 저장되며 앱을 다시 시작해도 유지됩니다.")
                        .font(.caption).foregroundStyle(.secondary)
                }
                Section {
                    Toggle(isOn: $settings.values.replaceSystemHUD) {
                        Text("볼륨·밝기 표시를 아일랜드 하나로")
                        Text("볼륨·밝기 키를 Islet 이 직접 처리해 시스템 기본 표시 없이 노치 날개에만 보여 줍니다 (⇧⌥ 와 함께 누르면 4분의 1 단계). 손쉬운 사용 권한이 필요합니다.")
                            .font(.caption).foregroundStyle(.secondary)
                    }
                    if settings.values.replaceSystemHUD {
                        PermissionNotice(.accessibility, reason: "키를 가로채려면 필요합니다. 권한이 없으면 시스템 기본 표시가 그대로 뜹니다.")
                    }
                } header: {
                    Text("볼륨·밝기 키")
                } footer: {
                    Text("볼륨 조절이 없는 출력 장치(일부 HDMI·USB 장치), 외장 모니터 위에서 누른 밝기 키, 전체 화면이거나 아일랜드를 펼쳐 둔 동안, 아래에서 그 이벤트 표시를 끈 경우에는 키를 그대로 시스템에 넘겨 기본 표시가 뜹니다. ⌥ 만 누른 채 누르면 시스템 설정이 열리는 기본 동작도 그대로입니다.")
                        .font(.caption).foregroundStyle(.secondary)
                }
                Section("잠깐 표시할 이벤트") {
                    ForEach(IsletEvent.Kind.allCases.filter { ![.general, .appNotification, .screenshot, .color, .download, .microphone].contains($0) }, id: \.self) { kind in
                        Toggle(kind.title, isOn: Binding(get: { settings.shows(kind) }, set: { settings.setShows($0, kind) }))
                    }
                    Button("테스트 이벤트 보내기") {
                        IsletEvents.post(IsletEvent(kind: .general, symbol: "sparkles", title: "Islet 아일랜드", detail: "이벤트가 이렇게 표시됩니다"))
                    }
                }
            }
            .formStyle(.grouped)
        }
        .padding(20)
        .onAppear(perform: reloadScreens)
        .onReceive(NotificationCenter.default.publisher(for: NSApplication.didChangeScreenParametersNotification)) { _ in reloadScreens() }
    }

    private func reloadScreens() {
        screens = IslandScreen.all().map { ($0.id, $0.name, $0.notchSize != nil) }
    }
}

#if DEBUG
public extension IslandFeature {
    /// 개발용 스냅샷: 노치 화면에서 펼친 아일랜드(지정한 탭)를 데스크톱 배경 위에 그린 뷰.
    func snapshotView(tab: IslandTab?, event: IsletEvent? = nil, shelf snapshotShelf: ShelfStore? = nil,
                      inbox snapshotInbox: NotificationInbox? = nil, layout: QuickLayoutStore? = nil,
                      dropTargeted: Bool = false, notch: Bool = true, markNotch: Bool = false) -> AnyView {
        let geometry = IslandGeometry(screenFrame: CGRect(x: 0, y: 0, width: 1512, height: 982),
                                      notch: notch ? CGSize(width: 185, height: 32) : nil, menuBarHeight: 32, placement: .overMenuBar)
        let model = IslandViewModel(geometry: geometry, nowPlaying: nowPlaying, shelf: snapshotShelf ?? shelf, layout: layout)
        model.inbox = snapshotInbox ?? inbox
        model.isDropTargeted = dropTargeted
        if tab == nil {
            model.mode = .collapsed(hasActivity: model.hasCollapsedActivity)
        } else if let event {
            model.event = event
            model.mode = IslandNotice.mode(for: event, geometry: geometry)
        } else {
            model.mode = .expanded
            model.tab = tab ?? .tools
        }
        return AnyView(ZStack(alignment: .top) {
            LinearGradient(colors: [Color(nsColor: .controlAccentColor).opacity(0.35), Color(nsColor: .windowBackgroundColor)],
                           startPoint: .top, endPoint: .bottom)
            Rectangle().fill(.bar).frame(height: 32)
            IslandView(model: model).frame(height: geometry.size(for: .expanded).height + IslandGeometry.ringBand + 30)
                .environment(\.colorScheme, .dark)
            // 접힌 모양 확인용: (가상) 노치 자리를 점선으로.
            if markNotch {
                Rectangle().stroke(Color.red.opacity(0.8), style: StrokeStyle(lineWidth: 1, dash: [3, 2]))
                    .frame(width: geometry.notch?.width ?? IslandGeometry.virtualNotchWidth, height: geometry.collapsedHeight)
            }
        })
    }
}
#endif
