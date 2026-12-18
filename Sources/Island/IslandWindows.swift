import Combine
import AppKit
import SwiftUI
import IsletCore

/// 화면 정보 (설정 목록·배치 계산용).
struct IslandScreen {
    let screen: NSScreen
    let id: String
    let name: String

    var notchSize: CGSize? {
        guard screen.safeAreaInsets.top > 0 else { return nil }
        let left = screen.auxiliaryTopLeftArea?.width ?? 0
        let right = screen.auxiliaryTopRightArea?.width ?? 0
        let width = screen.frame.width - left - right
        return width > 0 ? CGSize(width: width, height: screen.safeAreaInsets.top) : nil
    }

    var menuBarHeight: CGFloat { max(0, screen.frame.maxY - screen.visibleFrame.maxY) }

    /// 맥 내장 화면인지 (내장 화면은 노치가 없어도 크기를 줄이지 않는다).
    var isBuiltin: Bool {
        guard let number = screen.deviceDescription[NSDeviceDescriptionKey("NSScreenNumber")] as? NSNumber else { return false }
        return CGDisplayIsBuiltin(CGDirectDisplayID(number.uint32Value)) != 0
    }

    static func all() -> [IslandScreen] {
        NSScreen.screens.compactMap { screen in
            guard let number = screen.deviceDescription[NSDeviceDescriptionKey("NSScreenNumber")] as? NSNumber else { return nil }
            let displayID = CGDirectDisplayID(number.uint32Value)
            let uuid = CGDisplayCreateUUIDFromDisplayID(displayID).map { CFUUIDCreateString(nil, $0.takeRetainedValue()) as String }
            return IslandScreen(screen: screen, id: uuid ?? "display-\(displayID)", name: screen.localizedName)
        }
    }

    /// - Parameter externalSize: 외부 모니터 크기 설정 (노치·내장 화면에는 쓰지 않는다).
    func geometry(placement: IslandPlacement, externalSize: IslandExternalSize = .auto) -> IslandGeometry {
        // "디스플레이마다 별도 Spaces" 를 끄면 주 화면에만 메뉴바가 있어 다른 화면은 높이가 0 으로 나온다.
        // 그때는 상태 막대 높이를 쓴다. (NSApp.mainMenu?.menuBarHeight 는 단축키용 숨은 메인 메뉴가 생기면서 값이
        // 달라지므로 쓰지 않는다 — 메인 메뉴가 없던 때 실제로 쓰이던 값이 이것이다.)
        let height = menuBarHeight > 0 ? menuBarHeight : NSStatusBar.system.thickness
        let notch = notchSize
        let scale = IslandGeometry.contentScale(screenSize: screen.frame.size, menuBarHeight: height, hasNotch: notch != nil,
                                                isBuiltin: isBuiltin, preference: externalSize)
        return IslandGeometry(screenFrame: screen.frame, notch: notch, menuBarHeight: height, placement: placement, scale: scale)
    }

    /// 이 화면에서 전체화면 앱이 앞에 있는지 (화면 전체 크기, 또는 노치 화면에서 노치 띠 아래 전체를 덮는 일반 레벨 창).
    func isShowingFullscreenApp(windows: [[String: Any]], primaryHeight: CGFloat, ownPID: pid_t) -> Bool {
        let f = screen.frame
        let cgFrame = CGRect(x: f.minX, y: primaryHeight - f.maxY, width: f.width, height: f.height)
        let topBand = (notchSize?.height, menuBarHeight)
        return windows.contains { info in
            guard (info[kCGWindowLayer as String] as? Int) == 0,
                  let pid = info[kCGWindowOwnerPID as String] as? pid_t, pid != ownPID,
                  let dict = info[kCGWindowBounds as String] as? NSDictionary,
                  let bounds = CGRect(dictionaryRepresentation: dict) else { return false }
            let match = IslandFullscreen.match(window: bounds, screen: cgFrame, notchHeight: topBand.0, menuBarHeight: topBand.1)
            // 노치 띠 아래만 덮는 창은 최대화한 일반 창(Dock 가림)과 모양이 같아, 그때만 손쉬운 사용으로 전체 화면인지 묻는다.
            return IslandFullscreen.isFullscreen(match, axFullScreen: match == .belowNotch ? IslandFullscreen.appHasFullScreenWindow(pid: pid) : nil)
        }
    }
}

/// 전체 화면 앱 판별 (순수 로직 — 테스트 대상).
///
/// 노치가 있는 화면에서 전체 화면 앱 창은 보통 노치 띠(메뉴바 높이)를 비우고 그 아래만 덮는다.
/// 화면 전체 크기만 찾으면 바로 그 노치 화면에서 전체 화면을 놓친다.
enum IslandFullscreen {
    enum Match: Equatable {
        case none
        /// 화면 전체를 덮는다.
        case fullScreen
        /// 노치 띠 아래 전체를 덮는다 (노치 화면의 전체 화면, 또는 Dock 을 가린 채 최대화한 창).
        case belowNotch
    }

    static func match(window: CGRect, screen: CGRect, notchHeight: CGFloat?, menuBarHeight: CGFloat) -> Match {
        let tolerance: CGFloat = 1
        guard abs(window.minX - screen.minX) < tolerance, abs(window.width - screen.width) < tolerance,
              abs(window.maxY - screen.maxY) < tolerance else { return .none }
        let top = window.minY - screen.minY
        if abs(top) < tolerance { return .fullScreen }
        guard let notchHeight, notchHeight > 0 else { return .none }
        let band = [notchHeight, menuBarHeight].filter { $0 > 0 }
        guard let low = band.min(), let high = band.max() else { return .none }
        return top >= low - tolerance && top <= high + tolerance ? .belowNotch : .none
    }

    /// - Parameter axFullScreen: 손쉬운 사용으로 확인한 결과 (권한이 없거나 묻지 못하면 nil → 전체 화면으로 본다).
    static func isFullscreen(_ match: Match, axFullScreen: Bool?) -> Bool {
        switch match {
        case .none: false
        case .fullScreen: true
        case .belowNotch: axFullScreen ?? true
        }
    }

    /// 이 앱의 창 중 전체 화면(AXFullScreen)인 것이 있는지. 손쉬운 사용 권한이 없거나 답이 없으면 nil.
    static func appHasFullScreenWindow(pid: pid_t) -> Bool? {
        guard AXIsProcessTrusted() else { return nil }
        let app = AXUIElementCreateApplication(pid)
        AXUIElementSetMessagingTimeout(app, 0.25)
        var value: CFTypeRef?
        guard AXUIElementCopyAttributeValue(app, kAXWindowsAttribute as CFString, &value) == .success,
              let windows = value as? [AXUIElement] else { return nil }
        return windows.contains { window in
            var flag: CFTypeRef?
            return AXUIElementCopyAttributeValue(window, "AXFullScreen" as CFString, &flag) == .success && (flag as? Bool) == true
        }
    }
}

/// 화면 하나의 아일랜드 창.
@MainActor
final class IslandWindowController {
    let screenID: String
    let model: IslandViewModel
    private let panel: NSPanel
    private(set) var isPinned = false
    /// 알림을 눌렀을 때 그 앱 열기 (관리자가 연결).
    var onOpenApp: ((String) -> Void)?
    /// 알림 카드의 닫기 버튼 (관리자가 모든 화면의 카드를 접는다).
    var onDismissNotice: (() -> Void)?
    /// 노치에 파일을 놓았을 때 (관리자가 보관함에 넣는다). 넣은 개수.
    var onDropFiles: (([URL]) -> Int)?
    /// 마우스가 이 창에 들어오거나 움직이거나 나갔을 때 (관리자가 올림 펼치기를 판단).
    var onMouseActivity: (() -> Void)?
    private var hiddenForFullscreen = false
    /// Space 를 넘기는 동안 숨김 (`SpaceSwitch`).
    private var hiddenForSpaceSwitch = false
    /// 넘긴 뒤 다시 나타날 때 짧게 페이드인.
    private var fadeInAfterSpaceSwitch = false
    /// 숨김 애니메이션이 끝날 때 그 사이 상태가 바뀌었는지 확인.
    private var visibilityGeneration = 0
    private let hostingView: IslandDropView
    /// 파일을 끌어 와 펼친 경우 (끌기를 거두면 다시 접는다).
    private var expandedForDrag = false
    /// 펼친 뒤 커서가 한 번이라도 안에 들어왔는지 (`IslandHover.wasInside`). 들어왔다 나가야 저절로 접힌다.
    var cursorWasInside = false

    init(screen: IslandScreen, geometry: IslandGeometry, nowPlaying: NowPlayingCenter, inbox: NotificationInbox, shelf: ShelfStore,
         screenshots: ScreenshotStore, downloads: DownloadsStore) {
        screenID = screen.id
        model = IslandViewModel(geometry: geometry, nowPlaying: nowPlaying, shelf: shelf)
        model.inbox = inbox
        model.screenshots = screenshots
        model.downloads = downloads
        panel = NSPanel(contentRect: .zero, styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: false)
        panel.isOpaque = false
        panel.backgroundColor = .clear
        panel.hasShadow = false
        // 메뉴바(24)·상태 아이템 위, 메뉴(101) 아래.
        panel.level = NSWindow.Level(rawValue: NSWindow.Level.statusBar.rawValue + 1)
        panel.collectionBehavior = IslandSpaces.collectionBehavior
        panel.hidesOnDeactivate = false
        panel.isReleasedWhenClosed = false
        panel.isMovable = false
        hostingView = IslandDropView(content: NSHostingView(rootView: IslandView(model: model)))
        panel.contentView = hostingView
        model.onTap = { [weak self] in self?.tapped() }
        model.onShelveFiles = { [weak self] urls in self?.onDropFiles?(urls) ?? 0 }
        model.onDismissNotice = { [weak self] in self?.onDismissNotice?() }
        hostingView.onDragEntered = { [weak self] in self?.dragEntered() }
        hostingView.onDragExited = { [weak self] in self?.dragExited() }
        hostingView.onDropFiles = { [weak self] urls in self?.dropFiles(urls) ?? false }
        hostingView.onMouseActivity = { [weak self] in self?.onMouseActivity?() }
        layout()
    }

    /// 보관함 사용 여부 (설정).
    func setShelfEnabled(_ enabled: Bool) {
        model.shelfEnabled = enabled
        hostingView.acceptsFiles = enabled
        if !enabled && model.tab == .shelf { model.tab = .tools }
    }

    /// 메뉴바 패널 등에서 보관함 열기: 고정 펼침 + 보관함 탭.
    func showShelf() {
        isPinned = true
        model.tab = model.tabs.contains(.shelf) ? .shelf : model.preferredTab()
        model.mode = .expanded
    }

    // MARK: 파일 끌어오기

    private func dragEntered() {
        guard !hiddenForFullscreen, !eventsOnly else { return }
        model.isDropTargeted = true
        if !isExpanded { expandedForDrag = true }
        model.tab = .shelf
        model.mode = .expanded
    }

    private func dragExited() {
        model.isDropTargeted = false
        // 끌어 온 것 때문에 펼쳤다면, 마우스가 아일랜드를 떠났을 때 다시 접는다.
        if expandedForDrag && !shapeFrame.insetBy(dx: -4, dy: -4).contains(NSEvent.mouseLocation) {
            expandedForDrag = false
            if !isPinned { restoreMode() }
        }
    }

    private func dropFiles(_ urls: [URL]) -> Bool {
        model.isDropTargeted = false
        expandedForDrag = false
        let added = onDropFiles?(urls) ?? 0
        model.tab = .shelf
        return added > 0
    }

    /// 창 크기는 가장 큰 상태(펼침) 기준으로 고정한다. 투명한 부분은 클릭이 아래로 통과한다.
    func layout() {
        let g = model.geometry
        let expanded = g.frame(for: .expanded)
        let notification = g.frame(for: .notification(left: IslandGeometry.leftWingRange.upperBound, right: IslandGeometry.rightWingRange.upperBound))
        // 펼친 패널 둘레의 화면 버튼과 그 이름표가 들어갈 자리까지 (아래·양옆).
        let ring = (IslandGeometry.ringBand + 26) * g.scale
        let expandedWithRing = CGRect(x: expanded.minX - ring, y: expanded.minY - ring, width: expanded.width + ring * 2, height: expanded.height + ring)
        // 가장 큰 알림 카드(큰 글자 · 본문 3줄 · 뒷장)와 그 그림자까지.
        let card = g.frame(for: .card(height: IslandNoticeLayout(geometry: g.layout, title: "가", body: String(repeating: "가나다라 ", count: 80),
                                                                    hasThumbnail: true, scale: 1.6).height))
        let shadow = 28 * g.scale, shadowBelow = 40 * g.scale
        let cardShadow = CGRect(x: card.minX - shadow, y: card.minY - shadowBelow, width: card.width + shadow * 2, height: card.height + shadowBelow)
        var frame = expandedWithRing.union(notification).union(cardShadow).insetBy(dx: -8, dy: -8)
        // 내용은 창 가운데를 기준으로 그리므로(비대칭 날개는 offset), 창을 화면 가운데 기준 좌우 대칭으로 넓힌다.
        let half = max(g.screenFrame.midX - frame.minX, frame.maxX - g.screenFrame.midX)
        frame.origin.x = (g.screenFrame.midX - half).rounded(.down)
        frame.size.width = (half * 2).rounded(.up)
        // 화면 위에 붙는 모양은 창 위쪽도 화면 맨 위에 정확히 맞춘다 (화면 밖으로 나가면 시스템이 밀어 내림).
        if g.attachedToTop { frame.origin.y = g.topY - frame.height + 8; frame.size.height -= 8 }
        panel.setFrame(frame, display: true)
    }

    func update(geometry: IslandGeometry) {
        guard geometry != model.geometry else { return }
        model.geometry = geometry
        layout()
    }

    /// 이벤트 전용(노치 화면이 없을 때 주 모니터): 평소엔 숨겨 두고 이벤트가 있을 때만 잠깐 보인다.
    var eventsOnly = false {
        didSet { if eventsOnly != oldValue { applyVisibility() } }
    }

    func setVisible(_ visible: Bool) {
        hiddenForFullscreen = !visible
        applyVisibility()
    }

    /// Space 전환 시작(숨김)·끝. 끝날 때는 `apply` 를 false 로 주고 전체 화면 확인(`setVisible`)에서 띄운다.
    func setSwitchingSpaces(_ switching: Bool, apply: Bool = true) {
        guard switching != hiddenForSpaceSwitch else { return }
        hiddenForSpaceSwitch = switching
        if !switching { fadeInAfterSpaceSwitch = true }
        if apply { applyVisibility() }
    }

    /// 지금 이벤트를 날개로 보여 줄 수 있는 상태인지 (`show(_:)` 와 같은 조건).
    var displayState: SystemBannerPolicy.IslandState {
        .init(isExpanded: isExpanded, hiddenForFullscreen: hiddenForFullscreen)
    }

    private func applyVisibility() {
        let show = IslandSpaces.shouldShow(hiddenForFullscreen: hiddenForFullscreen, eventsOnly: eventsOnly, isNotification: model.mode.isNotification)
        let presentation = IslandSpaces.presentation(shouldShow: show, switchingSpaces: hiddenForSpaceSwitch, fadeIn: fadeInAfterSpaceSwitch,
                                                     isVisible: panel.isVisible, isOnActiveSpace: panel.isOnActiveSpace)
        if !hiddenForSpaceSwitch { fadeInAfterSpaceSwitch = false }
        visibilityGeneration += 1
        let generation = visibilityGeneration
        switch presentation {
        case .hide:
            panel.orderOut(nil)
        case .fadeOut:
            NSAnimationContext.runAnimationGroup { context in
                context.duration = IslandSpaces.fadeOutDuration
                panel.animator().alphaValue = 0
            } completionHandler: { [weak self] in
                MainActor.assumeIsolated {
                    guard let self, self.visibilityGeneration == generation else { return }
                    self.panel.orderOut(nil)
                }
            }
        case .show:
            // 이미 보이는 창은 알파를 건드리지 않는다 (나타나는 페이드인을 끊지 않게).
            if !panel.isVisible { panel.alphaValue = 1 }
            panel.orderFrontRegardless()
        case .bringToActiveSpace:
            // 창은 Space 전환 때 이전 Space 와 함께 밀려 나가거나 넘기는 동안 숨겨 두었다. 지금 Space 로 데려와 짧게 나타나게 한다.
            panel.orderOut(nil)
            panel.alphaValue = 0
            panel.orderFrontRegardless()
            NSAnimationContext.runAnimationGroup { context in
                context.duration = IslandSpaces.fadeInDuration
                panel.animator().alphaValue = 1
            }
        }
    }

    func close() { panel.orderOut(nil) }

    /// 현재 모양이 차지하는 화면 영역 (마우스 판정용, 펼친 상태는 둘레 버튼까지).
    var shapeFrame: CGRect { model.geometry.interactiveFrame(for: model.mode, placement: model.buttonPlacement) }

    var isExpanded: Bool { model.mode == .expanded }

    func setExpanded(_ expanded: Bool) {
        if expanded {
            expand()
        } else {
            isPinned = false
            restoreMode()
        }
    }

    /// - Parameter stacked: 알림 카드가 떠 있는 동안 더 들어온 알림 수 (카드 아래 뒷장 · '+N').
    func show(_ event: IsletEvent, stacked: Int = 0) {
        guard displayState.canShowEvent else { return }
        model.event = event
        model.noticeStack = IslandNotice.usesCard(event) ? stacked : 0
        if !IslandNotice.usesCard(event) { model.isNoticeHovered = false }
        model.mode = IslandNotice.mode(for: event, geometry: model.layoutGeometry, textScale: model.textScale)
        applyVisibility()
    }

    /// 알림 카드 위에 마우스가 있는지 (닫기 버튼 표시).
    func setNoticeHovered(_ hovered: Bool) {
        let value = hovered && model.mode.isCard
        if model.isNoticeHovered != value { model.isNoticeHovered = value }
    }

    func endNotification() {
        guard model.mode.isNotification else { return }
        model.isNoticeHovered = false
        model.noticeStack = 0
        restoreMode()
        if eventsOnly {
            // 접히는 애니메이션이 끝난 뒤 숨긴다.
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.4) { [weak self] in self?.applyVisibility() }
        }
    }

    func refreshCollapsed() {
        if case .collapsed = model.mode { restoreMode() }
    }

    private func restoreMode() {
        model.isDropTargeted = false
        model.showAppVolume = false
        model.mode = .collapsed(hasActivity: model.hasCollapsedActivity)
    }

    /// 아일랜드를 눌렀을 때. 펼친 아일랜드 안쪽(버튼 사이 빈 곳·여백 포함)을 눌러서는 닫지 않는다 — 닫힘은 커서가 나가거나 바깥을 눌렀을 때만.
    private func tapped() {
        switch IslandTap.action(mode: model.mode, event: model.event) {
        case .openApp(let bid):
            onOpenApp?(bid)
        case .openTab(let tab):
            isPinned = true
            model.tab = tab
            model.mode = .expanded
        case .expand:
            isPinned = true
            expand()
        case .none:
            break
        }
    }

    /// 펼칠 때 탭 고르기: 음악이 재생 중이면 음악, 아니면 도구.
    private func expand() {
        model.tab = model.preferredTab()
        model.mode = .expanded
    }
}

/// 모든 화면의 아일랜드를 관리: 화면 구성 변경, 마우스 올림, 전체화면 숨김, 이벤트 표시.
///
/// 쉬는 동안 도는 일을 줄이기 위해: 마우스 올림은 전역 감시 대신 아일랜드 창의 추적 영역으로 알고
/// (올려 둔 동안만 0.1초마다 위치 확인), 전체 화면 여부는 Space 변경·앱 전환 때 확인하고 그 밖에는 10초마다 한 번,
/// 잠자기·화면 꺼짐·화면 잠금 동안에는 확인하지 않는다.
@MainActor
final class IslandManager {
    let settings: IslandSettings
    let nowPlaying: NowPlayingCenter
    private var controllers: [String: IslandWindowController] = [:]
    private var monitors: [Any] = []
    private var observers: [NSObjectProtocol] = []
    private var fullscreenTimer: Timer?
    private var hoverTimer: Timer?
    private var activityObserver: NSObjectProtocol?
    static let fullscreenCheckInterval: TimeInterval = 10
    private var notificationWork: DispatchWorkItem?
    /// 화면별 예약된 펼침·접힘과 그 시각에 다시 판단할 작업.
    private var hoverPending: [String: IslandHover.Pending] = [:]
    private var hoverWork: [String: DispatchWorkItem] = [:]
    private var currentEvent: IsletEvent?
    /// 지금 떠 있는 이벤트가 접힐 시각 (알림 카드에 마우스를 올리면 멈췄다가 이어 간다).
    private var notificationDeadline: Date?
    /// 마우스를 올려 멈춘 동안 남아 있던 표시 시간.
    private var pausedRemaining: TimeInterval?
    /// 알림 카드가 떠 있는 동안 더 들어온 다른 앱 알림 수.
    private var noticeStack = 0
    /// 날개를 띄울 수 있는 상태(전체 화면 숨김·펼침)가 바뀌었을 수 있을 때 (볼륨·밝기 키 가로채기가 다시 판단).
    var onShowabilityChange: (() -> Void)?
    private var modeObservers: [String: AnyCancellable] = [:]
    /// Space 전환 시작(스와이프·단축키) 감지. 손쉬운 사용 권한이 없으면 붙지 않고, 창이 이전 Space 와 함께 밀려 나간다.
    private let spaceTap = SpaceSwitchTap()
    private var spaceSwitch = SpaceSwitch.Tracker()
    private var spaceSwitchWork: DispatchWorkItem?

    let inbox: NotificationInbox
    let shelf: ShelfStore
    let screenshots: ScreenshotStore
    let downloads: DownloadsStore
    /// 방해금지: 켜 둔 동안 저절로 생긴 이벤트는 띄우지 않는다 (`show` 한 곳에서 거름).
    let quiet: QuietMode
    /// 알림을 눌렀을 때 (번들 ID) — 기능이 연결.
    var onOpenApp: ((String) -> Void)?

    init(settings: IslandSettings, nowPlaying: NowPlayingCenter, inbox: NotificationInbox, shelf: ShelfStore, screenshots: ScreenshotStore,
         downloads: DownloadsStore, quiet: QuietMode? = nil) {
        self.downloads = downloads
        self.quiet = quiet ?? .shared
        self.settings = settings
        self.nowPlaying = nowPlaying
        self.inbox = inbox
        self.shelf = shelf
        self.screenshots = screenshots
    }

    /// 보관함에 넣고, 모든 화면의 접힌 모양(개수 배지)을 갱신.
    private func store(_ urls: [URL]) -> Int {
        let added = shelf.add(urls, mode: settings.values.shelfMode)
        if added > 0 {
            IsletEvents.post(IsletEvent(kind: .general, symbol: "tray.and.arrow.down.fill", title: "보관함",
                                        detail: added == 1 ? urls.first?.lastPathComponent : "\(added)개 보관"))
        }
        return added
    }

    private func openApp(_ bundleIdentifier: String) {
        onOpenApp?(bundleIdentifier)
        // 연 뒤에는 날개를 접는다.
        endNotifications()
    }

    /// 떠 있는 날개·알림 카드를 모두 접는다 (시간이 다 됐거나, 닫기·열기를 눌렀을 때).
    private func endNotifications() {
        notificationWork?.cancel(); notificationWork = nil
        notificationDeadline = nil
        pausedRemaining = nil
        noticeStack = 0
        controllers.values.forEach { $0.endNotification() }
        currentEvent = nil
    }

    private func scheduleEnd(after delay: TimeInterval) {
        notificationWork?.cancel()
        let work = DispatchWorkItem { [weak self] in self?.endNotifications() }
        notificationWork = work
        notificationDeadline = Date().addingTimeInterval(delay)
        DispatchQueue.main.asyncAfter(deadline: .now() + delay, execute: work)
    }

    /// 날개·알림 카드에 마우스를 올리면 사라지는 타이머를 멈추고, 내리면 남은 시간(최소 2초) 뒤에 접는다.
    private func setNoticeHovered(_ hovered: Bool) {
        if hovered {
            guard pausedRemaining == nil, let deadline = notificationDeadline else { return }
            notificationWork?.cancel(); notificationWork = nil
            pausedRemaining = max(0, deadline.timeIntervalSinceNow)
        } else if let remaining = pausedRemaining {
            pausedRemaining = nil
            scheduleEnd(after: IslandNoticeTimer.resumeDelay(remaining: remaining))
        }
    }

    func start() {
        rebuild()
        let center = NotificationCenter.default
        observers.append(center.addObserver(forName: NSApplication.didChangeScreenParametersNotification, object: nil, queue: .main) { [weak self] _ in
            MainActor.assumeIsolated { self?.rebuild() }
        })
        let ws = NSWorkspace.shared.notificationCenter
        observers.append(ws.addObserver(forName: NSWorkspace.activeSpaceDidChangeNotification, object: nil, queue: .main) { [weak self] _ in
            MainActor.assumeIsolated {
                self?.spaceSignal(.spaceChanged)
                self?.attachSpaceTap()
                self?.fullscreenMayHaveChanged()
            }
        })
        observers.append(ws.addObserver(forName: NSWorkspace.didActivateApplicationNotification, object: nil, queue: .main) { [weak self] _ in
            MainActor.assumeIsolated {
                self?.attachSpaceTap()
                self?.fullscreenMayHaveChanged()
            }
        })
        spaceTap.onSignal = { [weak self] signal in self?.spaceSignal(signal) }
        attachSpaceTap()
        activityObserver = SystemActivity.shared.observe { [weak self] active in self?.activityChanged(active) }
        activityChanged(SystemActivity.shared.isActive)
        // 클릭만 전역으로 본다 (펼친 아일랜드 바깥을 누르면 바로 닫기). 마우스 움직임은 창의 추적 영역으로.
        let handler: (NSEvent) -> Void = { [weak self] event in
            MainActor.assumeIsolated { self?.mouseDown() }
        }
        if let m = NSEvent.addGlobalMonitorForEvents(matching: [.leftMouseDown], handler: handler) { monitors.append(m) }
        if let m = NSEvent.addLocalMonitorForEvents(matching: [.leftMouseDown], handler: { handler($0); return $0 }) { monitors.append(m) }
    }

    func stop() {
        monitors.forEach(NSEvent.removeMonitor); monitors.removeAll()
        observers.forEach { NotificationCenter.default.removeObserver($0); NSWorkspace.shared.notificationCenter.removeObserver($0) }
        observers.removeAll()
        if let activityObserver { NotificationCenter.default.removeObserver(activityObserver) }
        activityObserver = nil
        fullscreenTimer?.invalidate(); fullscreenTimer = nil
        stopHoverTimer()
        hoverWork.values.forEach { $0.cancel() }
        hoverWork.removeAll()
        hoverPending.removeAll()
        spaceTap.stop()
        spaceTap.onSignal = nil
        spaceSwitchWork?.cancel(); spaceSwitchWork = nil
        spaceSwitch = SpaceSwitch.Tracker()
        controllers.values.forEach { $0.close() }
        controllers.removeAll()
    }

    /// 잠자기·화면 잠금 동안에는 전체 화면 확인을 멈추고, 돌아오면 바로 한 번 확인한 뒤 다시 돈다.
    private func activityChanged(_ active: Bool) {
        if active {
            updateFullscreen()
            guard fullscreenTimer == nil else { return }
            fullscreenTimer = Timer.scheduledTimer(withTimeInterval: Self.fullscreenCheckInterval, repeats: true) { [weak self] _ in
                MainActor.assumeIsolated { self?.updateFullscreen() }
            }
            fullscreenTimer?.tolerance = 2
        } else {
            fullscreenTimer?.invalidate(); fullscreenTimer = nil
            stopHoverTimer()
        }
    }

    /// 손쉬운 사용 권한이 있으면 전환 감지 탭을 붙이고, 시스템 단축키 설정을 다시 읽는다 (Space 변경·앱 전환 때, 따로 폴링하지 않음).
    private func attachSpaceTap() {
        guard spaceTap.isRunning || Permission.accessibility.isGranted else { return }
        spaceTap.setShortcuts(SpaceSwitch.readSystemShortcuts())
        if !spaceTap.isRunning && !spaceTap.start() {
            IsletLog.island.info("Space 전환 감지 탭을 만들지 못함")
        }
    }

    /// 전환 신호 → 숨김·표시. 숨긴 동안에만 시간 초과 작업 하나를 걸어 둔다.
    private func spaceSignal(_ signal: SpaceSwitch.Signal) {
        let wasHidden = spaceSwitch.isHidden
        spaceSwitch.handle(signal, now: ProcessInfo.processInfo.systemUptime)
        spaceSwitchChanged(from: wasHidden)
    }

    private func spaceSwitchChanged(from wasHidden: Bool) {
        spaceSwitchWork?.cancel(); spaceSwitchWork = nil
        if let deadline = spaceSwitch.deadline {
            let work = DispatchWorkItem { [weak self] in
                guard let self else { return }
                if self.spaceSwitch.expire(now: ProcessInfo.processInfo.systemUptime) {
                    self.spaceSwitchChanged(from: true)
                } else {
                    self.spaceSwitchChanged(from: self.spaceSwitch.isHidden)
                }
            }
            spaceSwitchWork = work
            DispatchQueue.main.asyncAfter(deadline: .now() + max(0, deadline - ProcessInfo.processInfo.systemUptime), execute: work)
        }
        let hidden = spaceSwitch.isHidden
        guard hidden != wasHidden else { return }
        IsletLog.island.debug("Space 전환 \(hidden ? "시작: 숨김" : "끝: 표시", privacy: .public)")
        if hidden {
            controllers.values.forEach { $0.setSwitchingSpaces(true) }
        } else {
            // 새 Space 의 전체 화면 여부를 확인하고 나서 띄운다.
            controllers.values.forEach { $0.setSwitchingSpaces(false, apply: false) }
            updateFullscreen()
        }
    }

    /// Space 변경·앱 전환: 바로 한 번, 전체 화면 전환 애니메이션이 끝날 즈음 한 번 더 확인.
    private func fullscreenMayHaveChanged() {
        updateFullscreen()
        for delay in [0.6, 1.5] {
            DispatchQueue.main.asyncAfter(deadline: .now() + delay) { [weak self] in self?.updateFullscreen() }
        }
    }

    /// 설정·화면 구성이 바뀌면 창을 다시 맞춘다.
    func rebuild() {
        let all = IslandScreen.all()
        let plan = IslandScreenPlan.make(
            screens: all.map { .init(id: $0.id, hasNotch: $0.notchSize != nil) },
            isEnabled: { settings.isEnabled(screen: $0.id, hasNotch: $0.hasNotch) },
            eventsFallback: settings.values.eventsOnMainScreenWithoutNotch)
        let screens = all.filter { plan.screenIDs.contains($0.id) }
        let ids = Set(screens.map(\.id))
        for (id, controller) in controllers where !ids.contains(id) {
            controller.close()
            controllers[id] = nil
            modeObservers[id] = nil
            hoverPending[id] = nil
            hoverWork.removeValue(forKey: id)?.cancel()
        }
        for screen in screens {
            let geometry = screen.geometry(placement: settings.values.placement, externalSize: settings.values.externalSize)
            if let controller = controllers[screen.id] {
                controller.update(geometry: geometry)
            } else {
                let controller = IslandWindowController(screen: screen, geometry: geometry, nowPlaying: nowPlaying, inbox: inbox, shelf: shelf,
                                                        screenshots: screenshots, downloads: downloads)
                controller.onOpenApp = { [weak self] bid in self?.openApp(bid) }
                controller.onDismissNotice = { [weak self] in self?.endNotifications() }
                controller.onDropFiles = { [weak self] urls in self?.store(urls) ?? 0 }
                controller.onMouseActivity = { [weak self] in self?.updateHover() }
                controllers[screen.id] = controller
                // @Published 는 바뀌기 전에 알리므로 다음 차례에 판단한다.
                // 펼치거나 접힌 뒤 커서 위치를 다시 본다 (클릭으로 펼친 경우에도 나가면 닫히게).
                modeObservers[screen.id] = controller.model.$mode.map { $0 == .expanded }.removeDuplicates()
                    .receive(on: DispatchQueue.main)
                    .sink { [weak self] _ in
                        self?.onShowabilityChange?()
                        self?.updateHover()
                    }
            }
            controllers[screen.id]?.model.showMusic = settings.values.showMusic
            controllers[screen.id]?.model.screenshotsEnabled = settings.values.screenshotsEnabled
            controllers[screen.id]?.model.downloadsEnabled = settings.values.downloadsEnabled
            controllers[screen.id]?.model.showUnreadBadge = settings.values.showAppNotifications && settings.values.showUnreadBadge
            controllers[screen.id]?.setShelfEnabled(settings.values.shelfEnabled)
            controllers[screen.id]?.eventsOnly = plan.eventsOnlyID == screen.id
            controllers[screen.id]?.refreshCollapsed()
        }
        updateFullscreen()
    }

    /// 보관함 탭을 펼친다 (노치 화면 우선). 띄운 아일랜드가 없으면 false.
    @discardableResult
    func showShelf() -> Bool {
        let screens = IslandScreen.all()
        let candidates = controllers.values.filter { !$0.eventsOnly }
        let preferred = candidates.first { c in screens.first { $0.id == c.screenID }?.notchSize != nil } ?? candidates.first
        guard let controller = preferred else { return false }
        controller.showShelf()
        return true
    }

    /// 지금 펼쳐 둔 아일랜드의 화면 바꾸기 (도구 탭의 '시스템 상태' 타일).
    func showTab(_ tab: IslandTab, appVolume: Bool = false) {
        for controller in controllers.values where controller.isExpanded {
            controller.model.tab = tab
            if appVolume { controller.model.showAppVolume = true }
        }
    }

    /// 펼친 아일랜드를 모두 접는다 (알림 목록에서 앱을 열었을 때).
    func collapseAll() {
        controllers.values.forEach { $0.setExpanded(false) }
    }

    /// 보관함 개수·안 읽은 알림·방해금지가 바뀌면 접힌 모양(활동 표시 유무)을 갱신.
    func collapsedActivityChanged() {
        controllers.values.forEach { $0.refreshCollapsed() }
    }

    /// 이 종류의 이벤트를 지금 날개로 보여 줄 아일랜드가 하나라도 있는지.
    /// 전체 화면 여부는 그 자리에서 다시 확인한다.
    func canShowNow(_ kind: IsletEvent.Kind) -> Bool {
        updateFullscreen()
        return canShowCached(kind)
    }

    /// 마지막으로 확인한 전체 화면 상태로 판단 (다시 확인하지 않음).
    func canShowCached(_ kind: IsletEvent.Kind) -> Bool {
        SystemBannerPolicy.islandCanShow(kindEnabled: settings.shows(kind) && QuietModePolicy.allowsShow(kind, quiet: quiet.isOn),
                                         islands: controllers.values.map(\.displayState))
    }

    /// 이 이벤트를 띄울지: 종류별 표시 설정, 음악 표시, 방해금지 (노치가 저절로 뜨는 모든 경로가 여기를 지난다).
    static func accepts(_ event: IsletEvent, settings: IslandSettings, quiet: Bool) -> Bool {
        guard settings.shows(event.kind) else { return false }
        if event.kind == .music && !settings.values.showMusic { return false }
        return QuietModePolicy.allowsShow(event.kind, quiet: quiet)
    }

    /// - Returns: 띄웠으면 true (방해금지·표시 설정으로 걸렀으면 false).
    @discardableResult
    func show(_ event: IsletEvent) -> Bool {
        guard Self.accepts(event, settings: settings, quiet: quiet.isOn) else { return false }
        // 알림 카드가 떠 있는 동안 또 알림이 오면 새 알림으로 바꾸고 쌓인 수를 늘린다.
        noticeStack = IslandNotice.usesCard(event) && currentEvent.map(IslandNotice.usesCard) == true ? noticeStack + 1 : 0
        currentEvent = event
        controllers.values.forEach { $0.show(event, stacked: noticeStack) }
        let duration = event.duration ?? 2.2
        if pausedRemaining != nil && IslandNotice.usesCard(event) {
            // 마우스를 올려 둔 채라면 계속 멈춰 두고, 내리면 새 알림의 표시 시간만큼.
            pausedRemaining = duration
            notificationWork?.cancel(); notificationWork = nil
        } else {
            pausedRemaining = nil
            scheduleEnd(after: duration)
        }
        updateHover()
        return true
    }

    private func updateFullscreen() {
        let windows = settings.values.hideInFullscreen
            ? (CGWindowListCopyWindowInfo([.optionOnScreenOnly, .excludeDesktopElements], kCGNullWindowID) as? [[String: Any]] ?? [])
            : []
        let primaryHeight = NSScreen.screens.first?.frame.height ?? 0
        let ownPID = ProcessInfo.processInfo.processIdentifier
        for screen in IslandScreen.all() {
            guard let controller = controllers[screen.id] else { continue }
            let hide = settings.values.hideInFullscreen
                && screen.isShowingFullscreenApp(windows: windows, primaryHeight: primaryHeight, ownPID: ownPID)
            controller.setVisible(!hide)
        }
        onShowabilityChange?()
    }

    /// 펼친 아일랜드 바깥(가장자리 여유 밖)을 클릭하면 바로 닫는다. 안쪽 클릭은 닫지 않는다.
    /// 커서가 나가면 어차피 유예 뒤 닫히지만, 메뉴바 패널에서 열어 커서가 한 번도 들어오지 않은 경우와 바로 닫고 싶을 때를 위해 둔다.
    private func mouseDown() {
        let point = NSEvent.mouseLocation
        for controller in controllers.values where !controller.eventsOnly {
            if IslandHitRegion.closesOnClick(at: point, frame: controller.shapeFrame, isExpanded: controller.isExpanded) {
                controller.setExpanded(false)
            }
        }
        updateHover()
    }

    /// 마우스 위치로 펼치기·접기를 정한다 (`IslandHover`). 펼쳐 두었거나 올려 둔 동안만 0.1초마다 다시 본다.
    private func updateHover() {
        let point = NSEvent.mouseLocation
        let now = ProcessInfo.processInfo.systemUptime
        let mouseDown = NSEvent.pressedMouseButtons != 0
        let expandOnHover = settings.values.expandOnHover
        var states: [IslandHover.State] = []
        var noticeHovered = false
        for controller in controllers.values {
            let mode = controller.model.mode
            let inside = IslandHitRegion.contains(point, frame: controller.shapeFrame, isExpanded: controller.isExpanded)
            // 알림 카드는 올려 둔 동안 닫기 버튼을 보인다.
            controller.setNoticeHovered(inside && mode.isCard)
            controller.cursorWasInside = IslandHover.wasInside(previous: controller.cursorWasInside, inside: inside, isExpanded: controller.isExpanded)
            let state = IslandHover.State(inside: inside, isExpanded: controller.isExpanded && !controller.eventsOnly,
                                          wasInside: controller.cursorWasInside, isMouseDown: mouseDown,
                                          isNotification: mode.isNotification, isCard: mode.isCard)
            // 날개·카드는 올려 둔 동안 사라지지 않는다 (올림 펼치기 설정·이벤트 전용 화면과 상관없이).
            if IslandHover.pausesNotice(state) { noticeHovered = true }
            // 이벤트 전용 화면은 평소 숨겨 두므로 날개·카드가 떠 있을 때만 본다.
            if !controller.eventsOnly || mode.isNotification { states.append(state) }
            let id = controller.screenID
            let action = controller.eventsOnly ? .none : IslandHover.action(for: state, expandOnHover: expandOnHover)
            schedule(id, IslandHover.Pending.next(hoverPending[id], action: action, now: now), now: now) { action in
                controller.setExpanded(action == .expand)
            }
        }
        setNoticeHovered(noticeHovered)
        if IslandHover.needsTracking(states, pendingWork: !hoverPending.isEmpty, expandOnHover: expandOnHover) {
            startHoverTimer()
        } else {
            stopHoverTimer()
        }
    }

    /// 예약이 바뀌면 그 시각에 다시 판단하도록 건다. 시각이 지났으면 바로 한다 (그 사이 상태가 바뀌었으면 예약이 지워져 있다).
    private func schedule(_ id: String, _ pending: IslandHover.Pending?, now: TimeInterval, perform: (IslandHover.Action) -> Void) {
        let previous = hoverPending[id]
        guard let pending else {
            hoverPending[id] = nil
            hoverWork.removeValue(forKey: id)?.cancel()
            return
        }
        if pending.isDue(now: now) {
            hoverPending[id] = nil
            hoverWork.removeValue(forKey: id)?.cancel()
            perform(pending.action)
            return
        }
        hoverPending[id] = pending
        guard pending != previous || hoverWork[id] == nil else { return }
        hoverWork[id]?.cancel()
        let work = DispatchWorkItem { [weak self] in
            self?.hoverWork[id] = nil
            self?.updateHover()
        }
        hoverWork[id] = work
        DispatchQueue.main.asyncAfter(deadline: .now() + max(0, pending.deadline - now), execute: work)
    }

    private func startHoverTimer() {
        guard hoverTimer == nil else { return }
        hoverTimer = Timer.scheduledTimer(withTimeInterval: 0.1, repeats: true) { [weak self] _ in
            MainActor.assumeIsolated { self?.updateHover() }
        }
    }

    private func stopHoverTimer() {
        hoverTimer?.invalidate()
        hoverTimer = nil
    }
}

/// 아일랜드 창과 Space(데스크톱·전체 화면 앱) 전환 (순수 로직 — 테스트 대상).
///
/// 모든 Space 에 붙는 창(`.canJoinAllSpaces`)은 세 손가락 스와이프·⌃←/⌃→ 로 넘기는 애니메이션 동안에도 제자리에 떠 있다.
/// 그래서 창을 지금 Space 하나에만 두고(`.moveToActiveSpace`), 전환이 시작되면(`SpaceSwitch`: 스와이프·단축키) 바로 숨겼다가
/// Space 가 바뀌었다는 알림이 오면 새 Space 의 전체 화면 여부를 확인하고 그 Space 로 데려와 나타나게 한다.
/// 감지 탭이 없으면(권한 없음) 창은 전환 애니메이션 때 이전 Space 와 함께 밀려 나가고, 넘기다 취소하면 함께 되돌아온다.
enum IslandSpaces {
    /// `.stationary`: Mission Control 에서 창이 움직이지 않게. `.fullScreenAuxiliary`: 전체 화면 Space 에도 올 수 있게.
    static let collectionBehavior: NSWindow.CollectionBehavior = [.moveToActiveSpace, .stationary, .fullScreenAuxiliary, .ignoresCycle]
    static let fadeInDuration: TimeInterval = 0.18
    /// 전환이 시작될 때 숨기는 시간 (0.1초 이내).
    static let fadeOutDuration: TimeInterval = 0.08

    enum Presentation: Equatable {
        case hide
        /// Space 전환이 시작돼 짧게 사라지게.
        case fadeOut
        /// 지금 Space 에 그대로 띄운다 (이미 보이면 앞으로만).
        case show
        /// 다른 Space 에 남아 있는 창을 지금 Space 로 데려와 나타나게.
        case bringToActiveSpace
    }

    /// 띄울지: 전체 화면이라 숨긴 게 아니고, 이벤트 전용 화면이면 날개를 보이는 중일 때만.
    static func shouldShow(hiddenForFullscreen: Bool, eventsOnly: Bool, isNotification: Bool) -> Bool {
        !hiddenForFullscreen && (!eventsOnly || isNotification)
    }

    /// - Parameters:
    ///   - switchingSpaces: Space 를 넘기는 중 (보이면 짧게 사라지게).
    ///   - fadeIn: 넘기기가 끝나 다시 나타나는 참 (짧게 페이드인).
    static func presentation(shouldShow: Bool, switchingSpaces: Bool = false, fadeIn: Bool = false,
                             isVisible: Bool, isOnActiveSpace: Bool) -> Presentation {
        if switchingSpaces { return isVisible ? .fadeOut : .hide }
        guard shouldShow else { return .hide }
        return (isVisible && !isOnActiveSpace) || fadeIn ? .bringToActiveSpace : .show
    }
}

/// 어느 화면에 아일랜드를 띄울지 (순수 로직 — 테스트 대상).
struct IslandScreenPlan: Equatable {
    struct Screen: Equatable {
        let id: String
        let hasNotch: Bool
    }

    /// 아일랜드 창을 만들 화면들.
    var screenIDs: [String]
    /// 이벤트 전용으로 쓰는 화면 (노치 화면이 없을 때 주 모니터).
    var eventsOnlyID: String?

    /// - Parameter screens: NSScreen.screens 순서 (첫 번째가 메뉴바가 있는 주 화면).
    static func make(screens: [Screen], isEnabled: (Screen) -> Bool, eventsFallback: Bool) -> IslandScreenPlan {
        let enabled = screens.filter(isEnabled).map(\.id)
        if enabled.isEmpty, eventsFallback, !screens.contains(where: \.hasNotch), let main = screens.first {
            return IslandScreenPlan(screenIDs: [main.id], eventsOnlyID: main.id)
        }
        return IslandScreenPlan(screenIDs: enabled, eventsOnlyID: nil)
    }
}

/// 시스템 알림 배너를 숨길지 (순수 로직 — 테스트 대상).
///
/// 아일랜드가 그 알림을 날개로 실제로 보여 줬을 때만 숨긴다. 전체 화면이라 아일랜드가 숨었거나,
/// 펼쳐 둔 상태이거나, 아일랜드 창이 하나도 없으면 시스템 배너를 그대로 둬서 알림을 놓치지 않게 한다.
enum SystemBannerPolicy {
    struct IslandState: Equatable {
        var isExpanded: Bool
        var hiddenForFullscreen: Bool

        var canShowEvent: Bool { !isExpanded && !hiddenForFullscreen }
    }

    static func islandCanShow(kindEnabled: Bool, islands: [IslandState]) -> Bool {
        kindEnabled && islands.contains(where: \.canShowEvent)
    }

    static func shouldHide(showAppNotifications: Bool, hideSystemBanners: Bool, shownByIsland: Bool) -> Bool {
        showAppNotifications && hideSystemBanners && shownByIsland
    }
}
