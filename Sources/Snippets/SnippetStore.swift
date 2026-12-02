import Foundation
import IsletCore

/// 스니펫 하나: 약어 → 확장 문장.
public struct Snippet: Identifiable, Codable, Equatable, Sendable {
    public var id: UUID
    public var abbreviation: String
    public var expansion: String
    /// 묶은 폴더 이름 (nil = 폴더 없음).
    public var folder: String?
    public var enabled: Bool

    public init(id: UUID = UUID(), abbreviation: String, expansion: String, folder: String? = nil, enabled: Bool = true) {
        self.id = id
        self.abbreviation = abbreviation
        self.expansion = expansion
        self.folder = folder
        self.enabled = enabled
    }
}

/// 스니펫 설정·목록. 변경 즉시 저장된다 (이 Mac 에만).
@MainActor
public final class SnippetStore: ObservableObject {
    public struct Values: Codable, Equatable, Sendable {
        public var enabled = false
        public var snippets: [Snippet] = SnippetStore.examples
        public var folders: [String] = ["예시"]
        /// 치환하지 않을 앱 (번들 ID).
        public var excludedApps: [String] = []

        public init() {}

        public init(from decoder: Decoder) throws {
            let c = try decoder.container(keyedBy: CodingKeys.self)
            let d = Values()
            enabled = try c.decodeIfPresent(Bool.self, forKey: .enabled) ?? d.enabled
            snippets = try c.decodeIfPresent([Snippet].self, forKey: .snippets) ?? d.snippets
            folders = try c.decodeIfPresent([String].self, forKey: .folders) ?? d.folders
            excludedApps = try c.decodeIfPresent([String].self, forKey: .excludedApps) ?? d.excludedApps
        }
    }

    nonisolated static let examples: [Snippet] = [
        Snippet(abbreviation: ";date", expansion: "{date}", folder: "예시"),
        Snippet(abbreviation: ";now", expansion: "{datetime}", folder: "예시"),
        Snippet(abbreviation: ";thx", expansion: "감사합니다. 좋은 하루 보내세요!", folder: "예시"),
    ]

    @Published public var values: Values {
        didSet {
            guard values != oldValue else { return }
            storage.save(values)
            onChange?()
        }
    }
    public var onChange: (() -> Void)?
    private let storage: CodableDefaults<Values>

    public init(defaults: UserDefaults = .standard, key: String = "snippets.v1") {
        storage = CodableDefaults(key: key, defaults: defaults)
        values = storage.load() ?? Values()
    }

    /// 켜 둔 스니펫의 약어 → 스니펫 (같은 약어가 여럿이면 앞의 것).
    public var active: [String: Snippet] {
        var map: [String: Snippet] = [:]
        for s in values.snippets where s.enabled && Self.isValidAbbreviation(s.abbreviation) && map[s.abbreviation] == nil { map[s.abbreviation] = s }
        return map
    }

    /// 같은 약어를 쓰는 스니펫이 둘 이상인지 (설정 화면 경고).
    public func isDuplicate(_ snippet: Snippet) -> Bool {
        values.snippets.filter { $0.abbreviation == snippet.abbreviation && !snippet.abbreviation.isEmpty }.count > 1
    }

    /// 약어로 쓸 수 있는지: 공백 없이 2~24자, 키보드로 칠 수 있는 영문·숫자·기호만 (한글 입력 중에도 키 기준으로 알아본다).
    nonisolated public static func isValidAbbreviation(_ s: String) -> Bool {
        (2...24).contains(s.count) && s.allSatisfy { $0.isASCII && !$0.isWhitespace && !$0.isNewline }
    }

    @discardableResult
    public func add(folder: String?) -> Snippet {
        let snippet = Snippet(abbreviation: ";new\(values.snippets.count + 1)", expansion: "", folder: folder)
        values.snippets.append(snippet)
        return snippet
    }

    public func update(_ snippet: Snippet) {
        guard let i = values.snippets.firstIndex(where: { $0.id == snippet.id }) else { return }
        values.snippets[i] = snippet
    }

    public func remove(_ id: UUID) { values.snippets.removeAll { $0.id == id } }

    public func addFolder(_ name: String) {
        let name = name.trimmingCharacters(in: .whitespaces)
        guard !name.isEmpty, !values.folders.contains(name) else { return }
        values.folders.append(name)
    }

    /// 폴더를 지우면 그 안의 스니펫은 '폴더 없음'으로 옮긴다.
    public func removeFolder(_ name: String) {
        values.folders.removeAll { $0 == name }
        for i in values.snippets.indices where values.snippets[i].folder == name { values.snippets[i].folder = nil }
    }
}
