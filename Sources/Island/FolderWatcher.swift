import Foundation
import IsletCore

/// 폴더 하나에 새 항목이 생기는지 지켜본다 (스크린샷 저장 위치·다운로드 폴더가 함께 쓴다).
///
/// 폴더에 항목이 생기거나 이름이 바뀌면(DispatchSource) 잠깐 모았다가(`debounce`, 그사이 또 바뀌면 다시 기다림)
/// 처음 본 이름들만 `onNewNames` 로 넘긴다. 폴더를 열 수 없으면(파일 및 폴더 접근을 거부한 경우 등) `isAccessible` 이 false.
@MainActor
public final class FolderWatcher {
    public private(set) var folder: URL?
    public private(set) var isAccessible = true
    /// 새로 생긴 이름들 (이름순).
    public var onNewNames: (([String]) -> Void)?
    /// 감시를 시작했거나 접근 가능 여부가 바뀌었을 때.
    public var onStateChange: (() -> Void)?

    private let debounce: TimeInterval
    private let label: String
    private var source: DispatchSourceFileSystemObject?
    private var known = FolderSnapshot()
    private var pending: DispatchWorkItem?
    private var generation = UUID()
    private var initializing = false
    private var scanGeneration = UUID()

    public init(debounce: TimeInterval, label: String) {
        self.debounce = debounce
        self.label = label
    }

    public var isWatching: Bool { source != nil || initializing }

    /// 폴더 감시를 예약한다. 접근 결과는 onStateChange로 알린다.
    /// 느린 파일 공급자·권한 응답이 앱의 UI와 디스플레이 복원 타이머를 막지 않게 IO는 백그라운드에서 한다.
    @discardableResult
    public func watch(_ url: URL) -> Bool {
        if url == folder, isWatching { return true }
        stop()
        folder = url
        initializing = true
        let token = generation
        DispatchQueue.global(qos: .utility).async { [weak self] in
            let names = Self.contents(of: url)
            let fd = names == nil ? -1 : Darwin.open(url.path, O_EVTONLY)
            DispatchQueue.main.async {
                MainActor.assumeIsolated {
                    guard let self, self.generation == token else {
                        if fd >= 0 { Darwin.close(fd) }
                        return
                    }
                    self.initializing = false
                    guard let names, fd >= 0 else { _ = self.fail(url); return }
                    self.installSource(url, names: names, fd: fd)
                }
            }
        }
        return true
    }

    private func installSource(_ url: URL, names: [String], fd: Int32) {
        known = FolderSnapshot(names: names)
        let source = DispatchSource.makeFileSystemObjectSource(fileDescriptor: fd, eventMask: [.write, .rename, .link], queue: .main)
        source.setEventHandler { [weak self] in
            MainActor.assumeIsolated { self?.scheduleScan() }
        }
        source.setCancelHandler { Darwin.close(fd) }
        source.resume()
        self.source = source
        setAccessible(true)
        IsletLog.screenshots.info("\(self.label, privacy: .public) 감시 시작: \(url.path, privacy: .private)")
    }

    public func stop() {
        generation = UUID()
        scanGeneration = UUID()
        initializing = false
        pending?.cancel(); pending = nil
        source?.cancel(); source = nil
        folder = nil
    }

    /// 아직 다 받지 않은 항목처럼 나중에 다시 '새 항목'으로 볼 이름.
    public func recheckLater(_ names: [String]) {
        known.forget(names)
    }

    private func fail(_ url: URL) -> Bool {
        IsletLog.screenshots.error("\(self.label, privacy: .public) 폴더를 열 수 없음: \(url.path, privacy: .private)")
        setAccessible(false)
        return false
    }

    private func setAccessible(_ value: Bool) {
        guard value != isAccessible else { onStateChange?(); return }
        isAccessible = value
        onStateChange?()
    }

    private func scheduleScan() {
        pending?.cancel()
        let work = DispatchWorkItem { [weak self] in self?.scan() }
        pending = work
        DispatchQueue.main.asyncAfter(deadline: .now() + debounce, execute: work)
    }

    private func scan() {
        guard let folder else { return }
        scanGeneration = UUID()
        let token = scanGeneration
        DispatchQueue.global(qos: .utility).async { [weak self] in
            let names = Self.contents(of: folder)
            DispatchQueue.main.async {
                MainActor.assumeIsolated {
                    guard let self, self.scanGeneration == token, let names else { return }
                    let fresh = self.known.update(names: names)
                    if !fresh.isEmpty { self.onNewNames?(fresh) }
                }
            }
        }
    }

    /// 폴더 안 이름들. 읽을 수 없으면 nil.
    nonisolated static func contents(of folder: URL) -> [String]? {
        try? FileManager.default.contentsOfDirectory(atPath: folder.path)
    }
}

/// 폴더에서 이미 본 이름들 (순수 값 — 테스트 대상).
public struct FolderSnapshot: Equatable, Sendable {
    private(set) var names: Set<String>

    public init(names: [String] = []) { self.names = Set(names) }

    /// 지금 이름들로 바꾸고, 처음 본 것만 이름순으로 돌려준다.
    public mutating func update(names current: [String]) -> [String] {
        let fresh = current.filter { !names.contains($0) }.sorted()
        names = Set(current)
        return fresh
    }

    /// 다음 확인 때 다시 새것으로 보게 한다.
    public mutating func forget(_ list: [String]) {
        list.forEach { names.remove($0) }
    }
}
