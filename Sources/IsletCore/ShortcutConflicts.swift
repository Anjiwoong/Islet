import Carbon.HIToolbox
import Foundation

/// 단축키를 정할 때 다른 단축키와 겹치는지 알려 준다.
///
/// 전역 단축키는 누른 키를 앞의 앱에 넘기지 않으므로, 시스템 단축키나 앱들이 흔히 쓰는 조합과 겹치면 그 동작이 사라진다.
/// 등록 함수는 다른 앱이 쓰는 조합에도 대개 오류를 주지 않으므로, 녹화할 때 아래 세 가지를 대조해 경고한다.
/// - Islet 안의 다른 기능 (기능 이름을 보여 줌)
/// - 켜져 있는 시스템 단축키 (키보드 설정의 단축키 목록)
/// - 여러 앱이 흔히 쓰는 조합 (복사·붙여넣기·서식 없이 붙여넣기 등)
public enum ShortcutConflicts {
    /// 수정키 비교에 쓰는 비트 (⌘⌥⌃⇧ 만).
    static let modifierMask = UInt32(cmdKey | optionKey | controlKey | shiftKey)

    /// 여러 앱이 흔히 쓰는 조합 → 무엇과 겹치는지.
    public static let commonAppShortcuts: [KeyCombo: String] = {
        let cmd = UInt32(cmdKey), shift = UInt32(shiftKey), option = UInt32(optionKey)
        var table: [KeyCombo: String] = [
            KeyCombo(keyCode: UInt32(kVK_ANSI_V), carbonModifiers: cmd | shift): "여러 앱의 '서식 없이 붙여넣기'",
            KeyCombo(keyCode: UInt32(kVK_ANSI_V), carbonModifiers: cmd | option | shift): "여러 앱의 '스타일 맞춰 붙여넣기'",
            KeyCombo(keyCode: UInt32(kVK_ANSI_V), carbonModifiers: cmd | option): "Finder 의 '여기로 옮기기'",
            KeyCombo(keyCode: UInt32(kVK_ANSI_Z), carbonModifiers: cmd | shift): "앱들의 '다시 실행'",
            KeyCombo(keyCode: UInt32(kVK_ANSI_T), carbonModifiers: cmd | shift): "브라우저의 '닫은 탭 다시 열기'",
            KeyCombo(keyCode: UInt32(kVK_ANSI_N), carbonModifiers: cmd | shift): "앱들의 '새 폴더·새 창'",
            KeyCombo(keyCode: UInt32(kVK_ANSI_S), carbonModifiers: cmd | shift): "앱들의 '다른 이름으로 저장'",
            KeyCombo(keyCode: UInt32(kVK_ANSI_F), carbonModifiers: cmd | UInt32(controlKey)): "앱들의 '전체 화면'",
        ]
        // ⌘ 하나만 쓰는 기본 편집·창 단축키.
        let basics: [Int: String] = [
            kVK_ANSI_C: "복사", kVK_ANSI_V: "붙여넣기", kVK_ANSI_X: "잘라내기", kVK_ANSI_Z: "실행 취소", kVK_ANSI_A: "전체 선택",
            kVK_ANSI_S: "저장", kVK_ANSI_Q: "앱 종료", kVK_ANSI_W: "창 닫기", kVK_ANSI_T: "새 탭", kVK_ANSI_N: "새 창",
            kVK_ANSI_O: "열기", kVK_ANSI_P: "인쇄", kVK_ANSI_F: "찾기", kVK_ANSI_H: "숨기기", kVK_ANSI_M: "최소화",
            kVK_ANSI_Comma: "설정", kVK_Tab: "앱 전환", kVK_ANSI_Grave: "같은 앱 창 전환",
        ]
        // ⌘Space 는 시스템 검색 단축키라 시스템 단축키 목록에서 켜짐·꺼짐을 그대로 본다
        // (검색창 '시스템 검색 대신 쓰기' 로 끈 뒤에는 경고하지 않도록 여기 두지 않는다).
        for (key, name) in basics {
            table[KeyCombo(keyCode: UInt32(key), carbonModifiers: cmd)] = "기본 단축키 ⌘\(KeyCombo.keyName(for: UInt32(key))) (\(name))"
        }
        return table
    }()

    /// 겹치면 경고 문구, 아니면 nil (순수 함수 — 테스트 대상).
    /// - Parameters:
    ///   - isletOwners: 이 조합을 쓰는 Islet 기능 이름 (자기 자신은 빼고 넘긴다).
    ///   - systemShortcuts: 켜져 있는 시스템 단축키.
    public static func warning(for combo: KeyCombo, isletOwners: [String], systemShortcuts: Set<KeyCombo>) -> String? {
        let normalized = KeyCombo(keyCode: combo.keyCode, carbonModifiers: combo.carbonModifiers & modifierMask)
        if let owner = isletOwners.first {
            return "\(normalized.displayString) 는 Islet 의 '\(owner)' 기능이 쓰고 있습니다."
        }
        if systemShortcuts.contains(normalized) {
            return "\(normalized.displayString) 는 시스템 단축키(키보드 설정 › 키보드 단축키)와 겹칩니다. 그 동작이 막힐 수 있습니다."
        }
        if let what = commonAppShortcuts[normalized] {
            return "\(normalized.displayString) 는 \(what)와 겹쳐, 이 단축키를 쓰는 동안 그 동작이 막힙니다."
        }
        return nil
    }

    /// 시스템 단축키 목록 → 조합 (꺼진 것은 뺀다, 순수 — 테스트 대상).
    public static func combos(fromSymbolicHotKeys entries: [[String: Any]]) -> Set<KeyCombo> {
        var result = Set<KeyCombo>()
        for entry in entries {
            guard (entry[kHISymbolicHotKeyEnabled as String] as? Bool) ?? false,
                  let code = (entry[kHISymbolicHotKeyCode as String] as? NSNumber)?.uint32Value,
                  let modifiers = (entry[kHISymbolicHotKeyModifiers as String] as? NSNumber)?.uint32Value else { continue }
            result.insert(KeyCombo(keyCode: code, carbonModifiers: modifiers & modifierMask))
        }
        return result
    }

    private nonisolated(unsafe) static var cachedSystem: (date: Date, combos: Set<KeyCombo>)?
    private static let cacheLock = NSLock()

    /// 켜져 있는 시스템 단축키 (몇 초 동안 캐시).
    public static func systemShortcuts() -> Set<KeyCombo> {
        cacheLock.lock()
        defer { cacheLock.unlock() }
        if let cached = cachedSystem, Date().timeIntervalSince(cached.date) < 5 { return cached.combos }
        var array: Unmanaged<CFArray>?
        guard CopySymbolicHotKeys(&array) == noErr, let list = array?.takeRetainedValue() as? [[String: Any]] else { return [] }
        let combos = combos(fromSymbolicHotKeys: list)
        cachedSystem = (Date(), combos)
        return combos
    }

    /// 지금 등록된 Islet 단축키와 시스템 단축키에 대조한 경고. `owner` 는 이 단축키를 쓰는 기능(자기 자신은 빼고 본다).
    @MainActor
    public static func currentWarning(for combo: KeyCombo, owner: String?) -> String? {
        var owners = HotKeyCenter.shared.owners(of: combo)
        if let owner, let index = owners.firstIndex(of: owner) { owners.remove(at: index) }
        return warning(for: combo, isletOwners: owners, systemShortcuts: systemShortcuts())
    }
}
