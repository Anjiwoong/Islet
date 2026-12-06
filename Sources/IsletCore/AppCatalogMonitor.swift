import CoreServices
import Foundation

/// 설치된 앱 목록을 공용으로 들고 있고, 앱 폴더가 바뀌면 다시 훑어 알려 준다.
///
/// - `AppCatalog.defaultFolders`(하위 폴더 포함)를 FSEvents 로 지켜본다. 폴더가 아직 없어도(~/Applications) 생기면 잡힌다.
/// - 변화가 오면 잠깐 모았다가(`AppCatalogDebounce`) 백그라운드에서 다시 훑고, 목록이 실제로 달라졌을 때만 알린다.
///   설치 중(.app 을 아직 복사 중)이면 복사가 이어지는 동안 계속 미뤄지고, 끝난 뒤 다시 훑어 완성된 번들을 읽는다.
/// - 지켜보는 쪽이 하나도 없으면 FSEvents 감시를 멈춘다.
///
/// 사용법:
/// ```swift
/// let observation = AppCatalogMonitor.shared.observe { apps in self.apps = apps }  // 메인 스레드에서 불림
/// AppCatalogMonitor.shared.refresh()   // 화면이 다시 보일 때 등, 지금 한 번 다시 훑기 (바뀐 게 없으면 알리지 않음)
/// observation.cancel()                 // 그만 받기 (토큰이 해제돼도 멈춤)
/// ```
public final class AppCatalogMonitor: @unchecked Sendable {
    public static let shared = AppCatalogMonitor()

    /// 목록이 바뀌면 메인 스레드에서 보낸다 (`object` 는 모니터, userInfo 없음 — `apps` 를 읽으면 된다).
    public static let didChangeNotification = Notification.Name("com.islet.appCatalog.didChange")

    private let queue = DispatchQueue(label: "com.islet.appCatalog.monitor", qos: .utility)
    private let roots: [String]
    private let scanner: @Sendable () -> [InstalledApp]
    private let latency: CFTimeInterval

    // 아래는 모두 `queue` 에서만 만진다.
    private var debounce: AppCatalogDebounce
    private var stream: FSEventStreamRef?
    private var observers: [UUID: @MainActor ([InstalledApp]) -> Void] = [:]
    private var snapshot: [InstalledApp]?
    private var checkScheduled = false
    private var scanning = false
    private var scanAgain = false

    /// 앱이 쓰는 기본 모니터.
    public convenience init() {
        self.init(folders: AppCatalog.defaultFolders.map(\.url), debounce: AppCatalogDebounce(), scanner: { AppCatalog.scan() })
    }

    /// 테스트용: 지켜볼 폴더·디바운스·훑는 함수를 바꿔 끼운다.
    init(folders: [URL], debounce: AppCatalogDebounce, latency: CFTimeInterval = 0.3, scanner: @escaping @Sendable () -> [InstalledApp]) {
        roots = folders.map { AppFolderChange.normalizedRoot($0) }
        self.debounce = debounce
        self.latency = latency
        self.scanner = scanner
    }

    deinit {
        if let stream {
            FSEventStreamStop(stream)
            FSEventStreamInvalidate(stream)
            FSEventStreamRelease(stream)
        }
    }

    /// 마지막으로 훑은 목록 (아직 한 번도 훑지 않았으면 빈 배열).
    public var apps: [InstalledApp] { queue.sync { snapshot ?? [] } }

    /// 한 번이라도 훑었는지.
    public var hasScanned: Bool { queue.sync { snapshot != nil } }

    /// 목록을 받는다. 이미 훑은 목록이 있으면 곧바로 한 번, 그 뒤에는 바뀔 때마다 메인 스레드에서 부른다.
    /// 처음 지켜보는 쪽이 생기면 감시를 시작하고 한 번 훑는다. 돌려받은 토큰을 들고 있어야 계속 받는다.
    public func observe(_ handler: @escaping @MainActor ([InstalledApp]) -> Void) -> AppCatalogObservation {
        let id = UUID()
        queue.async { [self] in
            observers[id] = handler
            if stream == nil { startStream() }
            if let snapshot {
                DispatchQueue.main.async { MainActor.assumeIsolated { handler(snapshot) } }
            } else {
                requestScan()
            }
        }
        return AppCatalogObservation { [weak self] in self?.removeObserver(id) }
    }

    /// 지금 다시 훑는다 (짧게 모아서). 목록이 달라졌을 때만 알린다.
    public func refresh() {
        queue.async { [self] in requestScan() }
    }

    private func removeObserver(_ id: UUID) {
        queue.async { [self] in
            observers[id] = nil
            if observers.isEmpty { stopStream() }
        }
    }

    // MARK: - FSEvents

    private func startStream() {
        guard !roots.isEmpty else { return }
        var context = FSEventStreamContext(version: 0, info: Unmanaged.passUnretained(self).toOpaque(),
                                           retain: nil, release: nil, copyDescription: nil)
        let callback: FSEventStreamCallback = { _, info, count, paths, flags, _ in
            guard let info else { return }
            let monitor = Unmanaged<AppCatalogMonitor>.fromOpaque(info).takeUnretainedValue()
            let list = Unmanaged<CFArray>.fromOpaque(paths).takeUnretainedValue() as? [String] ?? []
            let events = (0..<count).map { (list.indices.contains($0) ? list[$0] : "", flags[$0]) }
            monitor.handle(events)
        }
        let flags = FSEventStreamCreateFlags(kFSEventStreamCreateFlagUseCFTypes | kFSEventStreamCreateFlagFileEvents
                                             | kFSEventStreamCreateFlagWatchRoot | kFSEventStreamCreateFlagNoDefer)
        guard let stream = FSEventStreamCreate(nil, callback, &context, roots as CFArray,
                                               FSEventStreamEventId(kFSEventStreamEventIdSinceNow), latency, flags) else {
            IsletLog.apps.error("앱 폴더 감시를 시작할 수 없음")
            return
        }
        FSEventStreamSetDispatchQueue(stream, queue)
        FSEventStreamStart(stream)
        self.stream = stream
    }

    private func stopStream() {
        guard let stream else { return }
        FSEventStreamStop(stream)
        FSEventStreamInvalidate(stream)
        FSEventStreamRelease(stream)
        self.stream = nil
    }

    /// FSEvents 콜백 (`queue` 에서 불림).
    private func handle(_ events: [(path: String, flags: FSEventStreamEventFlags)]) {
        guard events.contains(where: { AppFolderChange.isRelevant(path: $0.path, flags: $0.flags, roots: roots) }) else { return }
        requestScan()
    }

    // MARK: - 디바운스 · 훑기

    private func requestScan() {
        debounce.record(at: Date())
        scheduleCheck()
    }

    private func scheduleCheck() {
        guard !checkScheduled, let fire = debounce.fireDate else { return }
        checkScheduled = true
        queue.asyncAfter(deadline: .now() + max(0, fire.timeIntervalSinceNow)) { [weak self] in
            guard let self else { return }
            checkScheduled = false
            if debounce.shouldFire(at: Date()) { scan() } else { scheduleCheck() }
        }
    }

    private func scan() {
        guard !scanning else { scanAgain = true; return }
        scanning = true
        let scanner = scanner
        DispatchQueue.global(qos: .utility).async { [weak self] in
            let apps = scanner()
            self?.queue.async { self?.finishScan(apps) }
        }
    }

    private func finishScan(_ apps: [InstalledApp]) {
        scanning = false
        let changed = snapshot != apps
        snapshot = apps
        if changed {
            let handlers = Array(observers.values)
            DispatchQueue.main.async { [self] in
                MainActor.assumeIsolated { handlers.forEach { $0(apps) } }
                NotificationCenter.default.post(name: Self.didChangeNotification, object: self)
            }
        }
        if scanAgain {
            scanAgain = false
            requestScan()
        }
    }
}

/// `AppCatalogMonitor.observe` 가 돌려주는 토큰. `cancel()` 하거나 해제되면 더 받지 않는다.
public final class AppCatalogObservation: @unchecked Sendable {
    private var onCancel: (() -> Void)?
    private let lock = NSLock()

    init(onCancel: @escaping () -> Void) { self.onCancel = onCancel }

    public func cancel() {
        lock.lock(); let action = onCancel; onCancel = nil; lock.unlock()
        action?()
    }

    deinit { cancel() }
}

/// 변화를 잠깐 모으는 규칙 (순수 값 — 테스트 대상).
/// 마지막 변화 뒤 `delay` 만큼 조용하면 훑되, 변화가 계속 이어져도 첫 변화 뒤 `maxDelay` 가 지나면 한 번은 훑는다.
public struct AppCatalogDebounce: Equatable, Sendable {
    public var delay: TimeInterval
    public var maxDelay: TimeInterval
    private(set) var first: Date?
    private(set) var last: Date?

    public init(delay: TimeInterval = 1.0, maxDelay: TimeInterval = 5.0) {
        self.delay = delay
        self.maxDelay = max(delay, maxDelay)
    }

    /// 변화가 있었다.
    public mutating func record(at date: Date) {
        if first == nil { first = date }
        last = date
    }

    /// 기다리는 변화가 있으면 훑을 시각.
    public var fireDate: Date? {
        guard let first, let last else { return nil }
        return min(last.addingTimeInterval(delay), first.addingTimeInterval(maxDelay))
    }

    /// 지금 훑어야 하면 true 를 돌려주고 모은 변화를 비운다.
    public mutating func shouldFire(at date: Date) -> Bool {
        guard let fireDate, date >= fireDate else { return false }
        first = nil
        last = nil
        return true
    }
}

/// FSEvents 경로가 앱 목록을 바꿀 수 있는 변화인지 (순수 함수 — 테스트 대상).
public enum AppFolderChange {
    /// 비교에 쓸 폴더 경로 (FSEvents 는 /tmp → /private/tmp 처럼 실제 경로로 알려 준다).
    /// `resolvingSymlinksInPath` 는 /private 를 도로 떼어 내므로 realpath 를 쓴다. 아직 없는 폴더는 그대로.
    public static func normalizedRoot(_ url: URL) -> String {
        let path = url.standardizedFileURL.path
        guard let resolved = realpath(path, nil) else { return path }
        defer { free(resolved) }
        return String(cString: resolved)
    }

    /// 앱 목록에 영향을 줄 수 있으면 true.
    /// - 폴더 자체, 2단계까지의 하위 폴더(Utilities 등), 그 안의 `.app` 번들 자체와 `Contents/Info.plist` 는 본다.
    /// - 번들 안 깊은 파일(실행 파일·리소스 등, 앱이 스스로 업데이트할 때 쏟아지는 변화)은 무시한다.
    public static func isRelevant(path: String, flags: FSEventStreamEventFlags = 0, roots: [String]) -> Bool {
        let mustRescan = FSEventStreamEventFlags(kFSEventStreamEventFlagMustScanSubDirs | kFSEventStreamEventFlagRootChanged
                                                 | kFSEventStreamEventFlagUserDropped | kFSEventStreamEventFlagKernelDropped)
        if flags & mustRescan != 0 { return true }
        let path = path.hasSuffix("/") && path.count > 1 ? String(path.dropLast()) : path
        for root in roots {
            let rel: [Substring]
            if path == root {
                rel = []
            } else if path.hasPrefix(root.hasSuffix("/") ? root : root + "/") {
                rel = path.dropFirst(root.count).split(separator: "/")
            } else {
                continue
            }
            // 숨김 항목(.DS_Store, 내려받는 중인 임시 이름 등)은 훑을 때도 건너뛴다.
            if rel.contains(where: { $0.hasPrefix(".") }) { return false }
            guard let appIndex = rel.firstIndex(where: { $0.hasSuffix(".app") }) else {
                return rel.count <= 2
            }
            guard appIndex <= 1 else { return false }
            let inside = rel[(appIndex + 1)...].map(String.init)
            return inside.isEmpty || inside == ["Contents"] || inside == ["Contents", "Info.plist"]
        }
        return false
    }
}
