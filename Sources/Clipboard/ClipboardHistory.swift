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
    /// 서식 있는 글: 붙여넣기 보드 형식(public.rtf 등) → 기록 폴더 안 파일 이름. 없으면 일반 글만.
    public var richFiles: [String: String]?
    /// 같은 내용인지 가리는 키 (종류 + 내용 해시).
    public let contentKey: String
    public var sourceBundleID: String?
    public var date: Date
    public var pinned: Bool

    public init(id: UUID = UUID(), kind: Kind, text: String? = nil, paths: [String]? = nil, imageFile: String? = nil,
                imageSize: CGSize? = nil, richFiles: [String: String]? = nil, contentKey: String, sourceBundleID: String? = nil,
                date: Date = Date(), pinned: Bool = false) {
        self.id = id
        self.kind = kind
        self.text = text
        self.paths = paths
        self.imageFile = imageFile
        self.imageSize = imageSize
        self.richFiles = richFiles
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

    /// 서식째 기록한 글인지.
    public var hasRichText: Bool { !(richFiles ?? [:]).isEmpty }

    /// 이 항목이 기록 폴더에 둔 파일 이름들 (이미지·서식).
    var storedFiles: [String] { [imageFile].compactMap { $0 } + (richFiles.map { Array($0.values) } ?? []) }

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
    /// 서식 있는 글 데이터 (RTF·HTML 등).
    var richDirectory: URL { directory.appendingPathComponent("Rich", isDirectory: true) }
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
        expired.forEach(removeFiles)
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
            // 같은 글을 다시 복사하면 서식은 마지막 복사를 따른다.
            let oldRich = existing.richFiles
            if existing.kind == .text { existing.richFiles = item.richFiles }
            items.insert(existing, at: 0)
            for file in (oldRich ?? [:]).values where !(existing.richFiles ?? [:]).values.contains(file) { removeRichFile(file) }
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

    /// 글 항목을 만든다. 서식 데이터(`rich`: 형식 → 데이터)는 기록 폴더의 별도 파일로 둔다.
    public func makeTextItem(_ text: String, rich: [String: Data] = [:], source: String?, date: Date = Date()) -> ClipItem {
        var item = ClipItem.text(text, source: source, date: date)
        guard !rich.isEmpty else { return item }
        var files: [String: String] = [:]
        do {
            try PrivateStorage.prepareDirectory(directory, excludeFromBackup: true, base: directory.deletingLastPathComponent())
            try PrivateStorage.prepareDirectory(richDirectory)
            for (type, data) in rich {
                let name = UUID().uuidString + "." + ClipboardLimits.fileExtension(for: type)
                try PrivateStorage.write(data, to: richDirectory.appendingPathComponent(name))
                files[type] = name
            }
        } catch {
            files.values.forEach { try? fileManager.removeItem(at: richDirectory.appendingPathComponent($0)) }
            return item
        }
        item.richFiles = files
        return item
    }

    /// 서식 데이터 (형식 → 데이터). 파일이 없어진 형식은 뺀다.
    public func richData(for item: ClipItem) -> [String: Data] {
        var result: [String: Data] = [:]
        for (type, file) in item.richFiles ?? [:] {
            if let data = try? Data(contentsOf: richDirectory.appendingPathComponent(file)) { result[type] = data }
        }
        return result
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
        removeFiles(item)
        scheduleSave()
    }

    /// 기록 지우기. `keepPinned` 면 고정 항목은 남긴다.
    public func clear(keepPinned: Bool = true) {
        let removed = items.filter { !keepPinned || !$0.pinned }
        items.removeAll { !keepPinned || !$0.pinned }
        removed.forEach(removeFiles)
        scheduleSave()
    }

    // MARK: 내부

    private func trim() {
        var unpinned = 0
        var kept: [ClipItem] = []
        var dropped: [ClipItem] = []
        for item in items {
            if item.pinned { kept.append(item); continue }
            unpinned += 1
            if unpinned <= max(limit, 1) {
                kept.append(item)
            } else {
                dropped.append(item)
            }
        }
        if kept.count != items.count { items = kept }
        dropped.forEach(removeFiles)
    }

    /// 항목이 쓰던 파일(이미지·서식)을 지운다. 다른 항목이 같은 파일을 쓰면 남긴다.
    private func removeFiles(_ item: ClipItem) {
        if let file = item.imageFile { removeImage(file) }
        (item.richFiles ?? [:]).values.forEach(removeRichFile)
    }

    private func removeRichFile(_ file: String) {
        guard !items.contains(where: { ($0.richFiles ?? [:]).values.contains(file) }) else { return }
        try? fileManager.removeItem(at: richDirectory.appendingPathComponent(file))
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
        }.map { item in
            // 서식 파일이 없어졌으면 일반 글로 둔다.
            guard let rich = item.richFiles else { return item }
            var item = item
            let present = rich.filter { fileManager.fileExists(atPath: richDirectory.appendingPathComponent($0.value).path) }
            item.richFiles = present.isEmpty ? nil : present
            return item
        }
        // 예전 버전이 0755/0644 로 만든 기록도 본인만 읽게 고치고 백업에서 뺀다.
        try? PrivateStorage.prepareDirectory(directory, excludeFromBackup: true, base: directory.deletingLastPathComponent())
        PrivateStorage.restrictFile(indexURL)
        PrivateStorage.restrictFiles(in: imagesDirectory)
        PrivateStorage.restrictFiles(in: richDirectory)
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

/// 기록 크기 상한과 서식 형식 고르기 (순수 로직 — 테스트 대상).
public enum ClipboardLimits {
    /// 글이 이보다 크면(UTF-8 바이트) 기록하지 않는다. 기록 파일 전체를 복사할 때마다 다시 쓰므로.
    public static let maximumTextBytes = 1_000_000
    /// 한 항목의 서식 데이터 합계 상한. 넘는 형식은 버리고 일반 글만 남긴다.
    public static let maximumRichBytes = 5 * 1024 * 1024

    /// 서식째 기록할 형식 (앞이 우선: 그림이 든 서식 → 일반 서식 → 웹 문서).
    public static let richTypes = ["com.apple.flat-rtfd", "public.rtf", "public.html"]

    public static func acceptsText(_ text: String) -> Bool { text.utf8.count <= maximumTextBytes }

    /// 붙여넣기 보드에 있는 형식 가운데 상한 안에 드는 서식 데이터를 고른다.
    public static func richPayload(available types: [String], read: (String) -> Data?) -> [String: Data] {
        var result: [String: Data] = [:]
        var total = 0
        for type in richTypes where types.contains(type) {
            guard let data = read(type), !data.isEmpty, total + data.count <= maximumRichBytes else { continue }
            result[type] = data
            total += data.count
        }
        return result
    }

    static func fileExtension(for type: String) -> String {
        switch type {
        case "com.apple.flat-rtfd": "rtfd"
        case "public.rtf": "rtf"
        case "public.html": "html"
        default: "data"
        }
    }
}

/// 여러 항목을 골라 순서대로 이어 붙이는 방법 (순수 로직 — 테스트 대상).
public enum ClipMerge {
    public enum Plan: Equatable, Sendable {
        /// 모두 글: 줄바꿈으로 이어 한 번에 붙인다.
        case joinedText
        /// 모두 파일: 파일 목록 하나로.
        case joinedFiles
        /// 섞였거나 이미지가 있음: 하나씩 차례로 붙인다.
        case sequence
    }

    public static let separator = "\n"

    public static func plan(_ kinds: [ClipItem.Kind]) -> Plan {
        if !kinds.isEmpty, kinds.allSatisfy({ $0 == .text }) { return .joinedText }
        if !kinds.isEmpty, kinds.allSatisfy({ $0 == .files }) { return .joinedFiles }
        return .sequence
    }

    public static func joinedText(_ texts: [String]) -> String { texts.joined(separator: separator) }

    /// 겹치는 파일은 한 번만, 고른 순서대로.
    public static func joinedPaths(_ lists: [[String]]) -> [String] {
        var seen = Set<String>()
        return lists.flatMap { $0 }.filter { seen.insert($0).inserted }
    }

    /// 고른 순서 목록에서 하나를 넣거나 뺀다.
    public static func toggle(_ id: UUID, in marked: [UUID]) -> [UUID] {
        marked.contains(id) ? marked.filter { $0 != id } : marked + [id]
    }
}
