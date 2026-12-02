import Foundation
import IsletCore

/// 동작별 단축키. 저장된 값이 없는 동작은 기본 단축키를 쓴다.
@MainActor
public final class WindowShortcutStore: ObservableObject {
    private struct Entry: Codable {
        var action: WindowAction
        var combo: KeyCombo?
    }

    @Published public private(set) var combos: [WindowAction: KeyCombo?]
    @Published public var registrationErrors: [WindowAction: String] = [:]
    public var onChange: (() -> Void)?
    /// 창을 화면 가장자리·모서리로 끌면 스냅.
    @Published public var snapEnabled: Bool {
        didSet {
            defaults.set(snapEnabled, forKey: snapKey)
            onSnapChange?()
        }
    }
    public var onSnapChange: (() -> Void)?

    private let storage: CodableDefaults<[Entry]>
    private let defaults: UserDefaults
    private let snapKey: String

    public init(defaults: UserDefaults = .standard, key: String = "window.shortcuts", snapKey: String = "window.snapEnabled") {
        storage = CodableDefaults(key: key, defaults: defaults)
        self.defaults = defaults
        self.snapKey = snapKey
        snapEnabled = defaults.object(forKey: snapKey) as? Bool ?? true
        var combos = Dictionary(uniqueKeysWithValues: WindowAction.allCases.map { ($0, $0.defaultCombo) })
        for entry in storage.load() ?? [] { combos[entry.action] = .some(entry.combo) }
        self.combos = combos
    }

    /// nil = 단축키 없음.
    public func combo(for action: WindowAction) -> KeyCombo? {
        combos[action] ?? nil
    }

    /// 다른 동작이 같은 단축키를 쓰고 있으면 그쪽은 해제된다.
    public func setCombo(_ combo: KeyCombo?, for action: WindowAction) {
        if let combo {
            for other in WindowAction.allCases where other != action && self.combo(for: other) == combo {
                combos[other] = .some(nil)
            }
        }
        combos[action] = .some(combo)
        commit()
    }

    public func resetToDefaults() {
        for action in WindowAction.allCases { combos[action] = .some(action.defaultCombo) }
        commit()
    }

    private func commit() {
        storage.save(WindowAction.allCases.map { Entry(action: $0, combo: combo(for: $0)) })
        onChange?()
    }
}
