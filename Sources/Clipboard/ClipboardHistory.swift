import AppKit
import CryptoKit
import Foundation

/// 클립보드 기록 한 항목.
public struct ClipItem: Codable, Identifiable, Equatable, Sendable {
    public enum Kind: String, Codable, Sendable {
        case text, image, files
    }

    public let id: UUID
    public let kind: Kind
    public var text: String?
    /// 파일 복사: 파일 경로들.
    public var paths: [String]?
    /// 이미지: 기록 폴더 안 PNG 파일 이름.
    public var imageFile: String?
    public var imageSize: CGSize?
    /// 같은 내용인지 가리는 키 (종류 + 내용 해시).
    public let contentKey: String
    public var sourceBundleID: String?
    public var date: Date
    public var pinned: Bool

    public init(id: UUID = UUID(), kind: Kind, text: String? = nil, paths: [String]? = nil, imageFile: String? = nil,
                imageSize: CGSize? = nil, contentKey: String, sourceBundleID: String? = nil, date: Date = Date(), pinned: Bool = false) {
        self.id = id
        self.kind = kind
        self.text = text
        self.paths = paths
        self.imageFile = imageFile
        self.imageSize = imageSize
        self.contentKey = contentKey
        self.sourceBundleID = sourceBundleID
        self.date = date
        self.pinned = pinned
    }

    public static func text(_ string: String, source: String? = nil, date: Date = Date()) -> ClipItem {
        ClipItem(kind: .text, text: string, contentKey: "text:" + hash(Data(string.utf8)), sourceBundleID: source, date: date)
    }

    public static func files(_ paths: [String], source: String? = nil, date: Date = Date()) -> ClipItem {
        ClipItem(kind: .files, paths: paths, contentKey: "files:" + hash(Data(paths.joined(separator: "\n").utf8)), sourceBundleID: source, date: date)
    }

    static func hash(_ data: Data) -> String {
        SHA256.hash(data: data).prefix(16).map { String(format: "%02x", $0) }.joined()
    }

    /// 목록·검색에 쓰는 한 줄 설명.
    public var title: String {
        switch kind {
        case .text:
            let trimmed = (text ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
            return trimmed.replacingOccurrences(of: "\n", with: " ⏎ ")
        case .files:
            let names = (paths ?? []).map { URL(fileURLWithPath: $0).lastPathComponent }
            return names.count <= 1 ? (names.first ?? "") : "\(names[0]) 외 \(names.count - 1)개"
        case .image:
            if let size = imageSize { return "이미지 \(Int(size.width))×\(Int(size.height))" }
            return "이미지"
        }
    }

    public func matches(_ query: String) -> Bool {
        let q = query.trimmingCharacters(in: .whitespaces)
        guard !q.isEmpty else { return true }
        switch kind {
        case .text: return (text ?? "").localizedCaseInsensitiveContains(q)
        case .files: return (paths ?? []).contains { $0.localizedCaseInsensitiveContains(q) }
        case .image: return title.localizedCaseInsensitiveContains(q) || "이미지 image".localizedCaseInsensitiveContains(q)
        }
    }
}

/// 클립보드 기록 저장소. 이 Mac 에만 저장한다 (Application Support/Islet/Clipboard).
///
/// - 같은 내용을 다시 복사하면 새로 쌓지 않고 맨 위로 올린다.
/// - 개수 제한은 고정하지 않은 항목에만 적용한다 (고정 항목은 지우기 전까지 남음).
@MainActor
public final class ClipboardHistory: ObservableObject {
    @Published public private(set) var items: [ClipItem] = []
    public var limit: Int {
        didSet { if limit != oldValue { trim(); save() } }
    }

    public let directory: URL
    private var indexURL: URL { directory.appendingPathComponent("history.json") }
    var imagesDirectory: URL { directory.appendingPathComponent("Images", isDirectory: true) }
    private let fileManager = FileManager.default
    private var saveWork: DispatchWorkItem?

    public static var defaultDirectory: URL {
        FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
            .appendingPathComponent("Islet/Clipboard", isDirectory: true)
    }

    public init(directory: URL? = nil, limit: Int = 100) {
        self.directory = directory ?? Self.defaultDirectory
        self.limit = limit
        load()
    }

    /// 고정 항목이 먼저, 그다음 최근 순.
    public var ordered: [ClipItem] {
        items.filter(\.pinned) + items.filter { !$0.pinned }
    }

    public func filtered(_ query: String) -> [ClipItem] {
        ordered.filter { $0.matches(query) }
    }

    public func add(_ item: ClipItem) {
        if let index = items.firstIndex(where: { $0.contentKey == item.contentKey }) {
            var existing = items.remove(at: index)
            existing.date = item.date
            existing.sourceBundleID = item.sourceBundleID ?? existing.sourceBundleID
            // 같은 이미지를 다시 넣으면 새로 만든 파일은 지운다.
            if let newFile = item.imageFile, newFile != existing.imageFile { removeImage(newFile) }
            items.insert(existing, at: 0)
        } else {
            items.insert(item, at: 0)
        }
        trim()
        scheduleSave()
    }

    /// 이미지 데이터(PNG)를 기록 폴더에 저장하고 항목을 만든다.
    public func makeImageItem(png: Data, size: CGSize, source: String?, date: Date = Date()) -> ClipItem? {
        let key = "image:" + ClipItem.hash(png)
        if let existing = items.first(where: { $0.contentKey == key }) {
            return ClipItem(kind: .image, imageFile: existing.imageFile, imageSize: existing.imageSize, contentKey: key, sourceBundleID: source, date: date)
        }
        let name = UUID().uuidString + ".png"
        do {
            try fileManager.createDirectory(at: imagesDirectory, withIntermediateDirectories: true)
            try png.write(to: imagesDirectory.appendingPathComponent(name), options: .atomic)
        } catch {
            return nil
        }
        return ClipItem(kind: .image, imageFile: name, imageSize: size, contentKey: key, sourceBundleID: source, date: date)
    }

    public func imageURL(for item: ClipItem) -> URL? {
        item.imageFile.map { imagesDirectory.appendingPathComponent($0) }
    }

    public func togglePin(_ id: UUID) {
        guard let index = items.firstIndex(where: { $0.id == id }) else { return }
        items[index].pinned.toggle()
        trim()
        scheduleSave()
    }

    public func remove(_ id: UUID) {
        guard let index = items.firstIndex(where: { $0.id == id }) else { return }
        let item = items.remove(at: index)
        if let file = item.imageFile { removeImage(file) }
        scheduleSave()
    }

    /// 기록 지우기. `keepPinned` 면 고정 항목은 남긴다.
    public func clear(keepPinned: Bool = true) {
        let removed = items.filter { !keepPinned || !$0.pinned }
        items.removeAll { !keepPinned || !$0.pinned }
        removed.compactMap(\.imageFile).forEach(removeImage)
        scheduleSave()
    }

    // MARK: 내부

    private func trim() {
        var unpinned = 0
        var kept: [ClipItem] = []
        for item in items {
            if item.pinned { kept.append(item); continue }
            unpinned += 1
            if unpinned <= max(limit, 1) {
                kept.append(item)
            } else if let file = item.imageFile {
                removeImage(file)
            }
        }
        if kept.count != items.count { items = kept }
    }

    private func removeImage(_ file: String) {
        // 같은 파일을 쓰는 다른 항목이 있으면 남긴다.
        guard !items.contains(where: { $0.imageFile == file }) else { return }
        try? fileManager.removeItem(at: imagesDirectory.appendingPathComponent(file))
    }

    private func load() {
        guard let data = try? Data(contentsOf: indexURL),
              let stored = try? JSONDecoder().decode([ClipItem].self, from: data) else { return }
        items = stored.filter { item in
            guard item.kind == .image, let file = item.imageFile else { return true }
            return fileManager.fileExists(atPath: imagesDirectory.appendingPathComponent(file).path)
        }
        trim()
    }

    private func scheduleSave() {
        saveWork?.cancel()
        let work = DispatchWorkItem { [weak self] in MainActor.assumeIsolated { self?.save() } }
        saveWork = work
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.5, execute: work)
    }

    /// 바로 저장 (종료할 때·테스트).
    public func save() {
        saveWork?.cancel()
        saveWork = nil
        do {
            try fileManager.createDirectory(at: directory, withIntermediateDirectories: true)
            try JSONEncoder().encode(items).write(to: indexURL, options: .atomic)
            // 기록은 본인만 읽을 수 있게.
            try? fileManager.setAttributes([.posixPermissions: 0o700], ofItemAtPath: directory.path)
        } catch {
            NSLog("[Islet.Clipboard] 저장 실패: \(error.localizedDescription)")
        }
    }
}

/// 기록하지 않을 복사인지 판단 (순수 로직 — 테스트 대상).
public enum ClipboardPrivacy {
    /// 비밀번호 관리자 등이 '기록하지 말라'고 표시하는 붙여넣기 보드 형식 (nspasteboard.org 규약 등).
    public static let concealedTypes: Set<String> = [
        "org.nspasteboard.ConcealedType",
        "org.nspasteboard.TransientType",
        "org.nspasteboard.AutoGeneratedType",
        "com.agilebits.onepassword",
        "com.typeit4me.clipping",
        "de.petermaurer.TransientPasteboardType",
        "Pasteboard generator type",
        "net.antelle.keeweb",
    ]

    /// 기본으로 제외하는 앱 (시스템 암호·키체인).
    public static let defaultExcludedApps = ["com.apple.keychainaccess", "com.apple.Passwords"]

    public static func shouldRecord(types: [String], sourceBundleID: String?, excludedApps: Set<String>) -> Bool {
        if types.contains(where: concealedTypes.contains) { return false }
        if let source = sourceBundleID, excludedApps.contains(source) { return false }
        return true
    }
}
