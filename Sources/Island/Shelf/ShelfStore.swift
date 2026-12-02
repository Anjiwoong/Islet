import AppKit
import Foundation
import IsletCore

/// 보관할 때 원본을 어떻게 다룰지. 어느 쪽이든 원본을 옮기지 않는다.
public enum ShelfStorageMode: String, Codable, CaseIterable, Sendable {
    /// 원본 위치만 기억 (원본을 지우거나 옮기면 보관함에서도 사라짐).
    case reference
    /// Islet 보관 폴더로 복사 (원본을 지워도 남음, 비우면 복사본 삭제).
    case copy

    public var title: String {
        switch self {
        case .reference: "참조 (원본 위치만 기억)"
        case .copy: "복사본 보관"
        }
    }
}

/// 노치로 끌어 온 파일 보관함. 앱을 다시 시작해도 유지된다 (Application Support/Islet/Shelf).
@MainActor
public final class ShelfStore: ObservableObject {
    public struct Item: Codable, Identifiable, Equatable, Sendable {
        public let id: UUID
        /// 지금 가리키는 파일 (참조면 원본, 복사면 보관 폴더 안).
        public var path: String
        public let isCopy: Bool
        public let addedAt: Date
        /// 참조: 원본이 옮겨져도 따라가기 위한 북마크.
        public var bookmark: Data?

        public var url: URL { URL(fileURLWithPath: path) }
        public var name: String { url.lastPathComponent }
    }

    public static let maximumItems = 50

    @Published public private(set) var items: [Item] = []

    private let directory: URL
    private let fileManager = FileManager.default
    private var indexURL: URL { directory.appendingPathComponent("shelf.json") }
    private var filesDirectory: URL { directory.appendingPathComponent("Files", isDirectory: true) }

    public static var defaultDirectory: URL {
        let base = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
        return base.appendingPathComponent("Islet/Shelf", isDirectory: true)
    }

    public init(directory: URL? = nil) {
        self.directory = directory ?? Self.defaultDirectory
        load()
    }

    public var urls: [URL] { items.map(\.url) }

    /// 파일들을 보관한다. 이미 보관 중인 원본(참조)은 건너뛴다. 추가한 개수를 돌려준다.
    @discardableResult
    public func add(_ urls: [URL], mode: ShelfStorageMode) -> Int {
        var added = 0
        for url in urls where url.isFileURL {
            let source = url.standardizedFileURL
            guard fileManager.fileExists(atPath: source.path) else { continue }
            if items.contains(where: { !$0.isCopy && $0.path == source.path }) && mode == .reference { continue }
            let id = UUID()
            switch mode {
            case .reference:
                let bookmark = try? source.bookmarkData(options: [], includingResourceValuesForKeys: nil, relativeTo: nil)
                items.insert(Item(id: id, path: source.path, isCopy: false, addedAt: Date(), bookmark: bookmark), at: 0)
            case .copy:
                let folder = filesDirectory.appendingPathComponent(id.uuidString, isDirectory: true)
                let destination = folder.appendingPathComponent(source.lastPathComponent)
                do {
                    try PrivateStorage.prepareDirectory(directory, base: directory.deletingLastPathComponent())
                    try PrivateStorage.prepareDirectory(filesDirectory)
                    try PrivateStorage.prepareDirectory(folder)
                    try fileManager.copyItem(at: source, to: destination)
                } catch {
                    IsletLog.shelf.error("복사 실패: \(error.localizedDescription, privacy: .public)")
                    try? fileManager.removeItem(at: folder)
                    continue
                }
                items.insert(Item(id: id, path: destination.path, isCopy: true, addedAt: Date(), bookmark: nil), at: 0)
            }
            added += 1
        }
        if items.count > Self.maximumItems {
            items.suffix(from: Self.maximumItems).forEach(deleteCopy)
            items.removeLast(items.count - Self.maximumItems)
        }
        if added > 0 { save() }
        return added
    }

    public func remove(_ id: UUID) {
        guard let index = items.firstIndex(where: { $0.id == id }) else { return }
        deleteCopy(items[index])
        items.remove(at: index)
        save()
    }

    public func removeAll() {
        items.forEach(deleteCopy)
        items.removeAll()
        save()
    }

    /// 사라진 파일 정리 + 옮겨진 원본 따라가기 (펼칠 때·시작할 때).
    public func refresh() {
        var changed = false
        items = items.compactMap { item in
            if fileManager.fileExists(atPath: item.path) { return item }
            guard !item.isCopy, let bookmark = item.bookmark else { changed = true; return nil }
            var stale = false
            guard let resolved = try? URL(resolvingBookmarkData: bookmark, options: [.withoutUI, .withoutMounting], relativeTo: nil, bookmarkDataIsStale: &stale),
                  fileManager.fileExists(atPath: resolved.path) else { changed = true; return nil }
            var moved = item
            moved.path = resolved.standardizedFileURL.path
            if stale { moved.bookmark = try? resolved.bookmarkData(options: [], includingResourceValuesForKeys: nil, relativeTo: nil) }
            changed = true
            return moved
        }
        if changed { save() }
    }

    // MARK: 저장

    private func deleteCopy(_ item: Item) {
        guard item.isCopy else { return }
        // 보관 폴더 안의 것만 지운다 (원본은 절대 건드리지 않음).
        let folder = item.url.deletingLastPathComponent()
        guard folder.deletingLastPathComponent().standardizedFileURL.path == filesDirectory.standardizedFileURL.path else { return }
        try? fileManager.removeItem(at: folder)
    }

    private func load() {
        // 예전 버전이 0755 로 만든 보관함 폴더도 본인만 읽게 (보관한 것이 없어도).
        if fileManager.fileExists(atPath: directory.path) {
            try? PrivateStorage.prepareDirectory(directory, base: directory.deletingLastPathComponent())
        }
        guard let data = try? Data(contentsOf: indexURL),
              let stored = try? JSONDecoder().decode([Item].self, from: data) else { return }
        items = stored
        // 예전 버전이 0755/0644 로 만든 보관함도 본인만 읽게 (복사본 파일 자체의 권한은 원본 그대로 둔다).
        try? PrivateStorage.prepareDirectory(directory, base: directory.deletingLastPathComponent())
        try? PrivateStorage.prepareDirectory(filesDirectory)
        PrivateStorage.restrictFile(indexURL)
        refresh()
    }

    private func save() {
        do {
            // 보관함 목록·복사본 폴더는 본인만 읽게 (0700 · 0600). 사용자 파일의 복사본이라 백업에서는 빼지 않는다.
            try PrivateStorage.prepareDirectory(directory, base: directory.deletingLastPathComponent())
            try PrivateStorage.write(try JSONEncoder().encode(items), to: indexURL)
        } catch {
            IsletLog.shelf.error("저장 실패: \(error.localizedDescription, privacy: .public)")
        }
    }
}
