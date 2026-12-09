import Carbon.HIToolbox
import Foundation
import IsletCore

/// 검색창 설정. 변경 즉시 UserDefaults(`search.v1`)에 저장된다.
@MainActor
public final class SearchSettings: ObservableObject {
    /// "시스템 검색 대신 쓰기" 를 켰을 때 되돌리기 위해 보관하는 원래 상태.
    public struct Takeover: Codable, Equatable, Sendable {
        /// 원래 시스템 검색 항목 (plist). nil 이면 항목이 없던 것 — 기본값(⌘Space 켜짐).
        public var originalEntry: Data?
        /// 바꾸기 전 Islet 검색창 단축키.
        public var previousHotKey: KeyCombo?
        /// 시스템 검색에서 검색창으로 넘겨받은 키.
        public var movedHotKey: KeyCombo?

        public init(originalEntry: Data?, previousHotKey: KeyCombo?, movedHotKey: KeyCombo? = nil) {
            self.originalEntry = originalEntry
            self.previousHotKey = previousHotKey
            self.movedHotKey = movedHotKey
        }
    }

    public struct Values: Codable, Equatable, Sendable {
        public var enabled = true
        public var hotKey: KeyCombo? = SearchSettings.defaultHotKey
        /// 파일·폴더 (시스템 색인).
        public var searchFiles = true
        /// 열린 창 제목.
        public var searchWindows = true
        /// Islet·시스템 명령.
        public var searchCommands = true
        /// 계산·단위 변환.
        public var calculator = true
        /// 고른 결과를 기억해 위로.
        public var learning = true
        public var webKeywords: [WebKeyword] = WebKeyword.defaults
        /// 결과가 없을 때 보여 줄 웹 검색 (키워드 ID, nil 이면 첫 키워드).
        public var fallbackKeyword: UUID?
        public var takeover: Takeover?

        public init() {}

        enum CodingKeys: String, CodingKey {
            case enabled, hotKey, searchFiles, searchWindows, searchCommands, calculator, learning, webKeywords, fallbackKeyword, takeover
        }

        // 새 항목이 생겨도 예전 저장값이 초기화되지 않도록 없는 키는 기본값으로 읽는다.
        public init(from decoder: Decoder) throws {
            let c = try decoder.container(keyedBy: CodingKeys.self)
            let d = Values()
            enabled = (try? c.decodeIfPresent(Bool.self, forKey: .enabled)) ?? d.enabled
            hotKey = c.contains(.hotKey) ? try c.decodeIfPresent(KeyCombo.self, forKey: .hotKey) : d.hotKey
            searchFiles = (try? c.decodeIfPresent(Bool.self, forKey: .searchFiles)) ?? d.searchFiles
            searchWindows = (try? c.decodeIfPresent(Bool.self, forKey: .searchWindows)) ?? d.searchWindows
            searchCommands = (try? c.decodeIfPresent(Bool.self, forKey: .searchCommands)) ?? d.searchCommands
            calculator = (try? c.decodeIfPresent(Bool.self, forKey: .calculator)) ?? d.calculator
            learning = (try? c.decodeIfPresent(Bool.self, forKey: .learning)) ?? d.learning
            webKeywords = (try? c.decodeIfPresent([WebKeyword].self, forKey: .webKeywords)) ?? d.webKeywords
            fallbackKeyword = try? c.decodeIfPresent(UUID.self, forKey: .fallbackKeyword)
            takeover = try? c.decodeIfPresent(Takeover.self, forKey: .takeover)
        }

        /// 단축키를 지운 상태(nil)도 저장해 다시 읽을 때 기본값으로 되살아나지 않게 한다.
        public func encode(to encoder: Encoder) throws {
            var c = encoder.container(keyedBy: CodingKeys.self)
            try c.encode(enabled, forKey: .enabled)
            try c.encode(hotKey, forKey: .hotKey)
            try c.encode(searchFiles, forKey: .searchFiles)
            try c.encode(searchWindows, forKey: .searchWindows)
            try c.encode(searchCommands, forKey: .searchCommands)
            try c.encode(calculator, forKey: .calculator)
            try c.encode(learning, forKey: .learning)
            try c.encode(webKeywords, forKey: .webKeywords)
            try c.encodeIfPresent(fallbackKeyword, forKey: .fallbackKeyword)
            try c.encodeIfPresent(takeover, forKey: .takeover)
        }
    }

    /// 기본 단축키 ⌥Space.
    public nonisolated static let defaultHotKey = KeyCombo(keyCode: UInt32(kVK_Space), carbonModifiers: UInt32(optionKey))

    @Published public var values: Values {
        didSet {
            guard values != oldValue else { return }
            storage.save(values)
            onChange?(values, oldValue)
        }
    }

    /// 단축키 등록 실패 사유 (저장하지 않음).
    @Published public var registrationError: String?

    /// 바뀔 때마다 (새 값, 이전 값).
    public var onChange: ((Values, Values) -> Void)?

    private let storage: CodableDefaults<Values>

    public init(defaults: UserDefaults = .standard, key: String = "search.v1") {
        storage = CodableDefaults(key: key, defaults: defaults)
        values = storage.load() ?? Values()
    }

    /// 결과가 없을 때 쓸 웹 검색 키워드.
    public var fallbackKeyword: WebKeyword? {
        values.webKeywords.first { $0.id == values.fallbackKeyword } ?? values.webKeywords.first
    }
}
