import AppKit
import ScreenCaptureKit
import IsletCore

/// 창 썸네일 저장소 (순수 값 — 테스트 대상).
struct ThumbnailStore {
    private(set) var images: [CGWindowID: NSImage] = [:]
    private(set) var capturedAt: [CGWindowID: Date] = [:]
    /// 너무 많이 쌓이지 않게 보관할 최대 개수.
    var limit = 80

    /// 여러 장을 한 번에 반영.
    mutating func merge(_ batch: [CGWindowID: NSImage], at date: Date = Date()) {
        for (id, image) in batch {
            images[id] = image
            capturedAt[id] = date
        }
        trimToLimit()
    }

    /// 지금 존재하는 창만 남긴다.
    mutating func prune(keeping alive: Set<CGWindowID>) {
        for id in images.keys where !alive.contains(id) {
            images[id] = nil
            capturedAt[id] = nil
        }
    }

    func images(for ids: [CGWindowID]) -> [CGWindowID: NSImage] {
        var result: [CGWindowID: NSImage] = [:]
        for id in ids { if let image = images[id] { result[id] = image } }
        return result
    }

    /// 캐시에 없거나 `maxAge` 보다 오래된 창.
    func stale(_ ids: [CGWindowID], maxAge: TimeInterval, now: Date = Date()) -> [CGWindowID] {
        ids.filter { id in
            guard let at = capturedAt[id] else { return true }
            return now.timeIntervalSince(at) > maxAge
        }
    }

    private mutating func trimToLimit() {
        guard images.count > limit else { return }
        let oldest = capturedAt.sorted { $0.value < $1.value }.prefix(images.count - limit).map(\.key)
        for id in oldest { images[id] = nil; capturedAt[id] = nil }
    }
}

/// 창 썸네일을 백그라운드에서 미리 찍어 두는 캐시.
///
/// - 앱 전환 때: 방금 떠난 앱의 창을 찍는다 (마지막 모습이 가장 최신).
/// - 4초마다: 맨 앞 앱의 화면에 보이는 창을 갱신.
/// - 스위처를 열 때: 캐시를 바로 쓰고, 없거나 오래된 창만 한 번에 모아 찍어 `onBatch` 로 한꺼번에 돌려준다.
/// 화면 기록 권한이 없으면 아무것도 하지 않는다 (권한 요청 창이 뜨지 않도록 미리 확인).
@MainActor
final class ThumbnailCache {
    static let shared = ThumbnailCache()

    /// 스위처 썸네일 칸 안에 들어갈 크기 (pt).
    static let maxSize = CGSize(width: 204, height: 130)

    private(set) var store = ThumbnailStore()
    private var observers: [NSObjectProtocol] = []
    private var timer: Timer?
    private var lastFrontPID: pid_t?
    private var inFlight: Set<CGWindowID> = []
    var isEnabled = true

    static var isAvailable: Bool { Permission.screenRecording.isGranted }

    func start() {
        guard observers.isEmpty else { return }
        lastFrontPID = NSWorkspace.shared.frontmostApplication?.processIdentifier
        observers.append(NSWorkspace.shared.notificationCenter.addObserver(
            forName: NSWorkspace.didActivateApplicationNotification, object: nil, queue: .main) { [weak self] note in
            let pid = (note.userInfo?[NSWorkspace.applicationUserInfoKey] as? NSRunningApplication)?.processIdentifier
            MainActor.assumeIsolated { self?.appActivated(pid: pid) }
        })
        timer = Timer.scheduledTimer(withTimeInterval: 4, repeats: true) { [weak self] _ in
            MainActor.assumeIsolated { self?.refreshFrontmost() }
        }
        // 처음 한 번: 지금 보이는 창 전부.
        Task { await self.captureOnScreen(pids: nil) }
    }

    func stop() {
        observers.forEach { NSWorkspace.shared.notificationCenter.removeObserver($0) }
        observers.removeAll()
        timer?.invalidate()
        timer = nil
    }

    func cached(for ids: [CGWindowID]) -> [CGWindowID: NSImage] { store.images(for: ids) }

    /// 스위처용: 없거나 오래된 썸네일만 찍어 다 모이면 한 번에 돌려준다.
    func refresh(_ ids: [CGWindowID], maxAge: TimeInterval = 2, onBatch: @escaping @MainActor ([CGWindowID: NSImage]) -> Void) -> Task<Void, Never>? {
        let targets = store.stale(ids, maxAge: maxAge)
        guard isEnabled, Self.isAvailable, !targets.isEmpty else { return nil }
        return Task {
            let batch = await capture(windowIDs: targets)
            guard !Task.isCancelled, !batch.isEmpty else { return }
            onBatch(batch)
        }
    }

    private func appActivated(pid: pid_t?) {
        let previous = lastFrontPID
        lastFrontPID = pid
        guard let previous, previous != pid else { return }
        Task { await captureOnScreen(pids: [previous]) }
    }

    private func refreshFrontmost() {
        guard let pid = NSWorkspace.shared.frontmostApplication?.processIdentifier else { return }
        Task { await captureOnScreen(pids: [pid]) }
    }

    /// 화면에 보이는 일반 창(레이어 0)을 찍는다. `pids` 가 nil 이면 모든 앱.
    private func captureOnScreen(pids: Set<pid_t>?) async {
        guard isEnabled, Self.isAvailable else { return }
        let myPID = ProcessInfo.processInfo.processIdentifier
        guard let content = try? await SCShareableContent.excludingDesktopWindows(true, onScreenWindowsOnly: true) else { return }
        let ids = content.windows.filter { w in
            guard w.windowLayer == 0, w.frame.width >= 50, w.frame.height >= 50,
                  let pid = w.owningApplication?.processID, pid != myPID else { return false }
            return pids?.contains(pid) ?? true
        }.map(\.windowID)
        let batch = await capture(windowIDs: Array(ids.prefix(30)), content: content)
        store.merge(batch)
    }

    /// 여러 창을 동시에 찍어 결과를 한꺼번에 돌려준다.
    private func capture(windowIDs: [CGWindowID], content existing: SCShareableContent? = nil) async -> [CGWindowID: NSImage] {
        let ids = windowIDs.filter { !inFlight.contains($0) }
        guard !ids.isEmpty else { return [:] }
        inFlight.formUnion(ids)
        defer { inFlight.subtract(ids) }

        let content: SCShareableContent
        if let existing { content = existing } else {
            guard let fetched = try? await SCShareableContent.excludingDesktopWindows(false, onScreenWindowsOnly: false) else { return [:] }
            content = fetched
        }
        let byID = Dictionary(content.windows.map { ($0.windowID, $0) }, uniquingKeysWith: { a, _ in a })
        let scale = NSScreen.main?.backingScaleFactor ?? 2
        let maxSize = Self.maxSize

        let shots: [(CGWindowID, CGImage, CGSize)] = await withTaskGroup(of: (CGWindowID, CGImage, CGSize)?.self) { group in
            for id in ids {
                guard let window = byID[id], window.frame.width > 0, window.frame.height > 0 else { continue }
                let ratio = min(maxSize.width / window.frame.width, maxSize.height / window.frame.height, 1)
                let size = CGSize(width: window.frame.width * ratio, height: window.frame.height * ratio)
                let config = SCStreamConfiguration()
                config.width = max(1, Int(size.width * scale))
                config.height = max(1, Int(size.height * scale))
                config.showsCursor = false
                let filter = SCContentFilter(desktopIndependentWindow: window)
                group.addTask {
                    guard let image = try? await SCScreenshotManager.captureImage(contentFilter: filter, configuration: config) else { return nil }
                    return (id, image, size)
                }
            }
            var results: [(CGWindowID, CGImage, CGSize)] = []
            for await result in group { if let result { results.append(result) } }
            return results
        }
        var batch: [CGWindowID: NSImage] = [:]
        for (id, cgImage, size) in shots { batch[id] = NSImage(cgImage: cgImage, size: size) }
        store.merge(batch)
        return batch
    }

    func prune(keeping alive: Set<CGWindowID>) { store.prune(keeping: alive) }
}
