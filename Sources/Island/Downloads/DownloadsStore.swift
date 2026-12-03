import AppKit
import Foundation
import IsletCore

/// 다운로드 폴더를 지켜보다가 다 받은 새 파일을 알려 주고, 최근 몇 개를 기억한다.
///
/// 받는 중인 임시 파일(.download · .crdownload · .part 등)과 그 짝이 남아 있는 파일, 아직 0바이트인 파일은
/// 다 받을 때까지 기다린다. 압축을 풀어 여러 개가 한꺼번에 생기면 조용해질 때까지 모았다가 한 번만 알린다.
/// 최근 목록은 경로만 저장하며, 지워진 파일은 목록에서 빠진다. 파일은 옮기거나 고치지 않는다.
@MainActor
public final class DownloadsStore: ObservableObject {
    public struct Arrival: Identifiable, Equatable, Sendable, Codable {
        public var path: String
        public var date: Date
        public var id: String { path }
        public var url: URL { URL(fileURLWithPath: path) }
        public var name: String { url.lastPathComponent }
    }

    @Published public private(set) var items: [Arrival] = []
    @Published public private(set) var folder: URL?
    /// 폴더에 접근할 수 없으면 false (파일 및 폴더 › 다운로드 폴더를 거부한 경우).
    @Published public private(set) var folderAccessible = true
    /// 새로 받은 파일들 (한 번에 생긴 것끼리 묶어서).
    public var onArrivals: (([Arrival]) -> Void)?
    public var limit = 10 {
        didSet { trim(); save() }
    }

    private let watcher = FolderWatcher(debounce: 1.0, label: "다운로드")
    private let defaults: UserDefaults?
    private let storageKey: String

    /// - Parameter defaults: nil 이면 저장하지 않는다 (미리보기·테스트).
    public init(defaults: UserDefaults? = .standard, key: String = "downloads.recent") {
        self.defaults = defaults
        storageKey = key
        if let data = defaults?.data(forKey: key), let saved = try? JSONDecoder().decode([Arrival].self, from: data) {
            items = saved.filter { FileManager.default.fileExists(atPath: $0.path) }
        }
        watcher.onNewNames = { [weak self] names in self?.handle(fresh: names) }
        watcher.onStateChange = { [weak self] in
            guard let self else { return }
            if self.folderAccessible != self.watcher.isAccessible { self.folderAccessible = self.watcher.isAccessible }
        }
    }

    public nonisolated static var defaultFolder: URL {
        FileManager.default.urls(for: .downloadsDirectory, in: .userDomainMask).first
            ?? FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent("Downloads", isDirectory: true)
    }

    public func start(folder: URL = DownloadsStore.defaultFolder) {
        self.folder = folder
        watcher.watch(folder)
    }

    public func stop() {
        watcher.stop()
        folder = nil
    }

    private func handle(fresh names: [String]) {
        guard let folder else { return }
        let all = Set(FolderWatcher.contents(of: folder) ?? names)
        let now = Date()
        let result = DownloadArrivals.classify(fresh: names, all: all, size: { name in
            Self.size(of: folder.appendingPathComponent(name))
        }, isRecent: { name in
            Self.isRecent(folder.appendingPathComponent(name), now: now)
        })
        // 아직 받는 중인 것은 다음 변화 때 다시 본다.
        watcher.recheckLater(result.pending)
        guard !result.ready.isEmpty else { return }
        let arrivals = result.ready.map { Arrival(path: folder.appendingPathComponent($0).path, date: now) }
        insert(arrivals)
    }

    func insert(_ arrivals: [Arrival], notify: Bool = true) {
        let paths = Set(arrivals.map(\.path))
        items.removeAll { paths.contains($0.path) }
        items.insert(contentsOf: arrivals, at: 0)
        trim()
        save()
        if notify { onArrivals?(arrivals) }
    }

    // MARK: 동작

    /// 지워진 파일은 목록에서 뺀다.
    public func refresh() {
        let before = items.count
        items.removeAll { !FileManager.default.fileExists(atPath: $0.path) }
        if items.count != before { save() }
    }

    public func reveal(_ item: Arrival) {
        NSWorkspace.shared.activateFileViewerSelecting([item.url])
    }

    public func open(_ item: Arrival) {
        NSWorkspace.shared.open(item.url)
    }

    public func openFolder() {
        NSWorkspace.shared.open(folder ?? Self.defaultFolder)
    }

    /// 목록에서만 지운다 (파일은 그대로).
    public func forget(_ item: Arrival) {
        items.removeAll { $0.path == item.path }
        save()
    }

    public func clear() {
        items.removeAll()
        save()
    }

    private func trim() {
        if items.count > limit { items.removeLast(items.count - limit) }
    }

    private func save() {
        if let defaults, let data = try? JSONEncoder().encode(items) { defaults.set(data, forKey: storageKey) }
    }

    nonisolated static func size(of url: URL) -> Int? {
        guard let values = try? url.resourceValues(forKeys: [.isDirectoryKey, .fileSizeKey]) else { return nil }
        // 폴더(압축을 푼 결과 등)는 크기를 따지지 않는다.
        if values.isDirectory == true { return Int.max }
        return values.fileSize
    }

    /// 방금 생겼거나 막 다 받은 파일인지 (다른 곳에서 옮겨 온 옛 파일은 건너뜀).
    nonisolated static func isRecent(_ url: URL, now: Date) -> Bool {
        let values = try? url.resourceValues(forKeys: [.creationDateKey, .contentModificationDateKey, .addedToDirectoryDateKey])
        let latest = [values?.creationDate, values?.contentModificationDate, values?.addedToDirectoryDate].compactMap { $0 }.max()
        return DownloadArrivals.isRecent(latest, now: now)
    }
}

/// 새로 생긴 다운로드 폴더 항목 가르기 (순수 로직 — 테스트 대상).
public enum DownloadArrivals {
    /// 받는 중인 임시 파일 확장자 (브라우저·다운로드 도구).
    public static let partialExtensions: Set<String> = ["download", "crdownload", "part", "partial", "opdownload", "tmp"]
    /// 이보다 오래된 파일은 새로 받은 것으로 보지 않는다.
    public static let recentWindow: TimeInterval = 120

    public struct Result: Equatable, Sendable {
        /// 다 받은 새 파일 (알릴 것).
        public var ready: [String] = []
        /// 아직 받는 중: 다음 변화 때 다시 본다.
        public var pending: [String] = []
    }

    public static func isPartial(_ name: String) -> Bool {
        partialExtensions.contains((name as NSString).pathExtension.lowercased())
    }

    static func isRecent(_ date: Date?, now: Date) -> Bool {
        guard let date else { return false }
        return now.timeIntervalSince(date) < recentWindow
    }

    /// - Parameters:
    ///   - fresh: 처음 본 이름들.
    ///   - all: 지금 폴더에 있는 이름 전부 (임시 파일 짝 찾기용).
    ///   - size: 바이트 크기 (폴더는 아주 큰 값, 읽을 수 없으면 nil).
    public static func classify(fresh: [String], all: Set<String>, size: (String) -> Int?, isRecent: (String) -> Bool) -> Result {
        var result = Result()
        for name in fresh {
            // 숨김 파일(.DS_Store 등)과 임시 파일 자체는 알리지 않는다 (다 받으면 이름이 바뀌어 새로 생긴다).
            if name.hasPrefix(".") || isPartial(name) { continue }
            // 같은 이름의 임시 파일이 남아 있으면 아직 받는 중 (이름을 먼저 만들어 두는 브라우저).
            if partialExtensions.contains(where: { all.contains(name + "." + $0) }) {
                result.pending.append(name)
                continue
            }
            guard let bytes = size(name) else { continue }
            if bytes == 0 {
                result.pending.append(name)
                continue
            }
            guard isRecent(name) else { continue }
            result.ready.append(name)
        }
        return result
    }

    /// 날개에 보일 글: 하나면 이름, 여럿이면 "이름 외 N개".
    public static func summary(_ names: [String]) -> String {
        guard let first = names.first else { return "" }
        return names.count == 1 ? first : "\(first) 외 \(names.count - 1)개"
    }
}
