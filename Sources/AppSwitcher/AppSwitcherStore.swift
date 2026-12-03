import Carbon.HIToolbox
import Foundation
import IsletCore

/// 스위처 설정. 변경 즉시 저장된다.
@MainActor
public final class AppSwitcherStore: ObservableObject {
    public enum Trigger: String, Codable, CaseIterable, Sendable {
        /// ⌘Tab 을 가로채 macOS 기본 앱 전환기를 대체 (CGEventTap, 손쉬운 사용 권한 필요).
        case commandTab
        /// 직접 지정한 단축키 (Carbon 전역 단축키, 권한 불필요).
        case custom

        public var title: String {
            switch self {
            case .commandTab: "⌘Tab (macOS 기본 앱 전환 대체)"
            case .custom: "직접 지정"
            }
        }
    }

    public struct Settings: Codable, Equatable, Sendable {
        public static let currentVersion = 2

        public var trigger: Trigger
        /// `custom` 일 때 쓰는 단축키. nil = 스위처 끔.
        public var combo: KeyCombo?
        public var showThumbnails: Bool
        /// ⌘` 로 맨 앞 앱의 창끼리만 전환 (⌘Tab 가로채기를 쓸 때).
        public var sameAppShortcut: Bool
        /// 저장 형식 버전. v2: 기본 단축키를 ⌥Tab → ⌘Tab 으로 변경 (예전 저장값은 한 번 기본값으로).
        public var version: Int

        public init(trigger: Trigger, combo: KeyCombo?, showThumbnails: Bool, sameAppShortcut: Bool = true, version: Int) {
            self.trigger = trigger
            self.combo = combo
            self.showThumbnails = showThumbnails
            self.sameAppShortcut = sameAppShortcut
            self.version = version
        }

        // 새 항목이 생겨도 예전 저장값이 초기화되지 않도록 없는 키는 기본값으로 읽는다 (v1 은 trigger 가 없어 실패 → 기본값).
        public init(from decoder: Decoder) throws {
            let c = try decoder.container(keyedBy: CodingKeys.self)
            trigger = try c.decode(Trigger.self, forKey: .trigger)
            combo = try c.decodeIfPresent(KeyCombo.self, forKey: .combo)
            showThumbnails = try c.decodeIfPresent(Bool.self, forKey: .showThumbnails) ?? true
            sameAppShortcut = try c.decodeIfPresent(Bool.self, forKey: .sameAppShortcut) ?? true
            version = try c.decodeIfPresent(Int.self, forKey: .version) ?? 1
        }

        public static let defaultCustomCombo = KeyCombo(keyCode: UInt32(kVK_Tab), carbonModifiers: UInt32(optionKey))
        public static let `default` = Settings(trigger: .commandTab, combo: defaultCustomCombo, showThumbnails: true,
                                               sameAppShortcut: true, version: currentVersion)
    }

    @Published public var settings: Settings {
        didSet {
            guard settings != oldValue else { return }
            storage.save(settings)
            if settings.combo != oldValue.combo || settings.trigger != oldValue.trigger
                || settings.sameAppShortcut != oldValue.sameAppShortcut { onComboChange?() }
        }
    }
    @Published public var registrationError: String?
    /// ⌘Tab 가로채기가 실제로 동작 중인지 (설정 화면 표시용).
    @Published public var commandTabActive = false
    public var onComboChange: (() -> Void)?

    private let storage: CodableDefaults<Settings>

    public init(defaults: UserDefaults = .standard, key: String = "appSwitcher.settings") {
        storage = CodableDefaults(key: key, defaults: defaults)
        // v1(⌥Tab 기본, trigger 필드 없음)은 디코딩에 실패하므로 새 기본값(⌘Tab)으로 한 번 바뀐다.
        if let stored = storage.load(), stored.version >= Settings.currentVersion {
            settings = stored
        } else {
            settings = .default
            storage.save(settings)
        }
    }
}
