import AppKit
import CryptoKit
import Foundation
import IsletCore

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
/// - 개수·기간 제한은 고정하지 않은 항목에만 적용한다 (고정 항목은 지우기 전까지 남음).
/// - 폴더는 0700, 파일은 0600 이고 Time Machine 백업에서 뺀다.
@MainActor
public final class ClipboardHistory: ObservableObject {
    @Published public private(set) var items: [ClipItem] = []
    public var limit: Int {
        didSet { if limit != oldValue { trim(); save() } }
    }
    /// 이보다 오래된 (고정하지 않은) 항목은 지운다. nil = 기간 제한 없음.
    public var maxAge: TimeInterval? {
        didSet { if maxAge != oldValue { prune() } }
    }
    private var pruneTimer: Timer?

    public let directory: URL
    private var indexURL: URL { directory.appendingPathComponent("history.json") }
    var imagesDirectory: URL { directory.appendingPathComponent("Images", isDirectory: true) }
    private let fileManager = FileManager.default
    private var saveWork: DispatchWorkItem?

    public static var defaultDirectory: URL {
        FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
            .appendingPathComponent("Islet/Clipboard", isDirectory: true)
    }

    public init(directory: URL? = nil, limit: Int = 100, maxAge: TimeInterval? = nil) {
        self.directory = directory ?? Self.defaultDirectory
        self.limit = limit
        self.maxAge = maxAge
        load()
    }

    /// 기간 정리를 주기적으로 (기본 10분마다). 새 복사가 없어도 오래된 기록이 남지 않게.
    public func startAutoPrune(interval: TimeInterval = 600) {
        pruneTimer?.invalidate()
        pruneTimer = Timer.scheduledTimer(withTimeInterval: interval, repeats: true) { [weak self] _ in
            MainActor.assumeIsolated { self?.prune() }
        }
        prune()
    }

    public func stopAutoPrune() {
        pruneTimer?.invalidate()
        pruneTimer = nil
    }

    /// 기간이 지난 (고정하지 않은) 항목을 지운다.
    public func prune(now: Date = Date()) {
        guard let maxAge else { return }
        let expired = items.filter { !$0.pinned && now.timeIntervalSince($0.date) > maxAge }
        guard !expired.isEmpty else { return }
        let ids = Set(expired.map(\.id))
        items.removeAll { ids.contains($0.id) }
        expired.compactMap(\.imageFile).forEach(removeImage)
        save()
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
            try PrivateStorage.prepareDirectory(directory, excludeFromBackup: true, base: directory.deletingLastPathComponent())
            try PrivateStorage.prepareDirectory(imagesDirectory)
            try PrivateStorage.write(png, to: imagesDirectory.appendingPathComponent(name))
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
        // 예전 버전이 0755/0644 로 만든 기록도 본인만 읽게 고치고 백업에서 뺀다.
        try? PrivateStorage.prepareDirectory(directory, excludeFromBackup: true, base: directory.deletingLastPathComponent())
        PrivateStorage.restrictFile(indexURL)
        PrivateStorage.restrictFiles(in: imagesDirectory)
        trim()
        prune()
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
            // 기록은 본인만 읽을 수 있게 (폴더 0700 · 파일 0600, 백업 제외).
            try PrivateStorage.prepareDirectory(directory, excludeFromBackup: true, base: directory.deletingLastPathComponent())
            try PrivateStorage.write(try JSONEncoder().encode(items), to: indexURL)
        } catch {
            IsletLog.clipboard.error("저장 실패: \(error.localizedDescription, privacy: .public)")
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

    /// 비밀번호·API 키처럼 보이는 글인지 (추측 — '비밀번호처럼 보이는 글 건너뛰기' 옵션용).
    ///
    /// 맞다고 보는 것:
    /// - 개인키 블록(`-----BEGIN … PRIVATE KEY-----`)
    /// - 흔한 토큰 접두어(`sk-`, `ghp_`, `github_pat_`, `xoxb-`, `AKIA` 등)로 시작하는 한 단어
    /// - 공백 없는 8~128자 한 단어 중, 소문자·대문자·숫자·기호 가운데 세 종류 이상이 섞인 것
    /// - 공백 없는 24자 이상 한 단어 중, 글자와 숫자가 섞인 것 (키·토큰)
    /// 주소(://), 경로(/ ~), 이메일, 숫자만 있는 것(전화번호 등)은 제외한다.
    public static func looksLikeSecret(_ text: String) -> Bool {
        let t = text.trimmingCharacters(in: .whitespacesAndNewlines)
        if t.contains("-----BEGIN"), t.contains("PRIVATE KEY") { return true }
        guard (8...128).contains(t.count), !t.contains(where: { $0.isWhitespace }) else { return false }
        let lower = t.lowercased()
        if secretPrefixes.contains(where: { lower.hasPrefix($0) }) { return true }
        if t.contains("://") || t.hasPrefix("/") || t.hasPrefix("~") || t.hasPrefix("www.") { return false }
        if isEmail(t) || looksLikeFileOrDomainName(t) { return false }
        let hasLower = t.contains(where: { $0.isLowercase })
        let hasUpper = t.contains(where: { $0.isUppercase })
        let hasDigit = t.contains(where: { $0.isNumber })
        let hasSymbol = t.contains(where: { !$0.isLetter && !$0.isNumber })
        guard hasLower || hasUpper else { return false } // 숫자·기호만: 전화번호·금액 등
        // 한글 등 대소문자가 없는 글자로 된 낱말은 비밀번호로 보지 않는다.
        guard t.allSatisfy({ $0.isASCII }) else { return false }
        let kinds = [hasLower, hasUpper, hasDigit, hasSymbol].filter { $0 }.count
        // 숫자가 들어간 세 종류 이상 (README.md 처럼 숫자 없는 이름은 제외).
        if kinds >= 3, hasDigit { return true }
        if t.count >= 24, hasDigit, hasLower || hasUpper { return true }
        return false
    }

    static let secretPrefixes = ["sk-", "sk_live_", "sk_test_", "ghp_", "gho_", "ghs_", "github_pat_", "glpat-", "xoxb-", "xoxp-", "akia", "aiza"]

    /// `Report2026.pdf`, `example.com` 처럼 이름.확장자 꼴 (이름엔 글자·숫자·_- 만).
    private static func looksLikeFileOrDomainName(_ t: String) -> Bool {
        guard let dot = t.lastIndex(of: "."), dot != t.startIndex else { return false }
        let name = t[..<dot], ext = t[t.index(after: dot)...]
        return (2...5).contains(ext.count) && ext.allSatisfy(\.isLetter)
            && name.allSatisfy { $0.isLetter || $0.isNumber || $0 == "_" || $0 == "-" || $0 == "." }
    }

    private static func isEmail(_ t: String) -> Bool {
        let parts = t.split(separator: "@", omittingEmptySubsequences: false)
        return parts.count == 2 && !parts[0].isEmpty && parts[1].contains(".") && !parts[1].hasPrefix(".")
    }
}
