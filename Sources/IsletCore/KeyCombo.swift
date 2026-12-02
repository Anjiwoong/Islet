import AppKit
import Carbon.HIToolbox

/// 전역 단축키 하나 (가상 키 코드 + Carbon 수정키 마스크).
public struct KeyCombo: Codable, Hashable, Sendable {
    public var keyCode: UInt32
    /// Carbon 수정키 마스크 (cmdKey | optionKey | controlKey | shiftKey).
    public var carbonModifiers: UInt32

    public init(keyCode: UInt32, carbonModifiers: UInt32) {
        self.keyCode = keyCode
        self.carbonModifiers = carbonModifiers
    }

    /// NSEvent(keyDown) 로부터 생성. ⌘/⌥/⌃ 중 하나도 없으면 nil
    /// (Shift 단독이나 수정키 없는 단축키는 일반 타이핑과 충돌하므로 허용하지 않는다).
    /// 단, F1~F20 같은 기능키는 수정키 없이도 허용한다.
    public init?(event: NSEvent) {
        let carbon = Self.carbonModifiers(from: event.modifierFlags)
        let required = UInt32(cmdKey | optionKey | controlKey)
        let keyCode = UInt32(event.keyCode)
        guard carbon & required != 0 || Self.functionKeyCodes.contains(keyCode) else { return nil }
        self.init(keyCode: keyCode, carbonModifiers: carbon)
    }

    public static func carbonModifiers(from flags: NSEvent.ModifierFlags) -> UInt32 {
        var result: UInt32 = 0
        if flags.contains(.command) { result |= UInt32(cmdKey) }
        if flags.contains(.option) { result |= UInt32(optionKey) }
        if flags.contains(.control) { result |= UInt32(controlKey) }
        if flags.contains(.shift) { result |= UInt32(shiftKey) }
        return result
    }

    /// 예: "⌃⌥⌘T"
    public var displayString: String {
        var s = ""
        if carbonModifiers & UInt32(controlKey) != 0 { s += "⌃" }
        if carbonModifiers & UInt32(optionKey) != 0 { s += "⌥" }
        if carbonModifiers & UInt32(shiftKey) != 0 { s += "⇧" }
        if carbonModifiers & UInt32(cmdKey) != 0 { s += "⌘" }
        return s + Self.keyName(for: keyCode)
    }

    // MARK: - 키 이름

    static let functionKeyCodes: Set<UInt32> = [
        kVK_F1, kVK_F2, kVK_F3, kVK_F4, kVK_F5, kVK_F6, kVK_F7, kVK_F8, kVK_F9, kVK_F10,
        kVK_F11, kVK_F12, kVK_F13, kVK_F14, kVK_F15, kVK_F16, kVK_F17, kVK_F18, kVK_F19, kVK_F20,
    ].reduce(into: Set<UInt32>()) { $0.insert(UInt32($1)) }

    static let specialKeyNames: [Int: String] = [
        kVK_Return: "↩", kVK_Tab: "⇥", kVK_Space: "Space", kVK_Delete: "⌫", kVK_Escape: "⎋",
        kVK_ForwardDelete: "⌦", kVK_LeftArrow: "←", kVK_RightArrow: "→", kVK_UpArrow: "↑",
        kVK_DownArrow: "↓", kVK_Home: "↖", kVK_End: "↘", kVK_PageUp: "⇞", kVK_PageDown: "⇟",
        kVK_F1: "F1", kVK_F2: "F2", kVK_F3: "F3", kVK_F4: "F4", kVK_F5: "F5", kVK_F6: "F6",
        kVK_F7: "F7", kVK_F8: "F8", kVK_F9: "F9", kVK_F10: "F10", kVK_F11: "F11", kVK_F12: "F12",
        kVK_F13: "F13", kVK_F14: "F14", kVK_F15: "F15", kVK_F16: "F16", kVK_F17: "F17",
        kVK_F18: "F18", kVK_F19: "F19", kVK_F20: "F20",
    ]

    /// ANSI 배열 기준 키 이름. 한글 입력기 상태와 무관하게 항상 영문으로 표시하기 위해
    /// 현재 키보드 레이아웃 대신 고정 표를 쓴다.
    static let ansiKeyNames: [Int: String] = [
        kVK_ANSI_A: "A", kVK_ANSI_B: "B", kVK_ANSI_C: "C", kVK_ANSI_D: "D", kVK_ANSI_E: "E",
        kVK_ANSI_F: "F", kVK_ANSI_G: "G", kVK_ANSI_H: "H", kVK_ANSI_I: "I", kVK_ANSI_J: "J",
        kVK_ANSI_K: "K", kVK_ANSI_L: "L", kVK_ANSI_M: "M", kVK_ANSI_N: "N", kVK_ANSI_O: "O",
        kVK_ANSI_P: "P", kVK_ANSI_Q: "Q", kVK_ANSI_R: "R", kVK_ANSI_S: "S", kVK_ANSI_T: "T",
        kVK_ANSI_U: "U", kVK_ANSI_V: "V", kVK_ANSI_W: "W", kVK_ANSI_X: "X", kVK_ANSI_Y: "Y",
        kVK_ANSI_Z: "Z",
        kVK_ANSI_0: "0", kVK_ANSI_1: "1", kVK_ANSI_2: "2", kVK_ANSI_3: "3", kVK_ANSI_4: "4",
        kVK_ANSI_5: "5", kVK_ANSI_6: "6", kVK_ANSI_7: "7", kVK_ANSI_8: "8", kVK_ANSI_9: "9",
        kVK_ANSI_Minus: "-", kVK_ANSI_Equal: "=", kVK_ANSI_LeftBracket: "[",
        kVK_ANSI_RightBracket: "]", kVK_ANSI_Backslash: "\\", kVK_ANSI_Semicolon: ";",
        kVK_ANSI_Quote: "'", kVK_ANSI_Comma: ",", kVK_ANSI_Period: ".", kVK_ANSI_Slash: "/",
        kVK_ANSI_Grave: "`",
    ]

    static func keyName(for keyCode: UInt32) -> String {
        let code = Int(keyCode)
        if let name = specialKeyNames[code] ?? ansiKeyNames[code] { return name }
        return "Key\(keyCode)"
    }
}

// MARK: - 메뉴 표시용

public extension KeyCombo {
    /// NSMenuItem 의 keyEquivalent / modifierMask 로 쓸 값 (메뉴 오른쪽에 단축키를 표시하기 위함).
    var menuKeyEquivalent: (key: String, modifiers: NSEvent.ModifierFlags)? {
        let code = Int(keyCode)
        let key: String
        if let name = Self.ansiKeyNames[code] {
            key = name.lowercased()
        } else {
            let special: [Int: Int] = [
                kVK_LeftArrow: NSLeftArrowFunctionKey, kVK_RightArrow: NSRightArrowFunctionKey,
                kVK_UpArrow: NSUpArrowFunctionKey, kVK_DownArrow: NSDownArrowFunctionKey,
                kVK_Home: NSHomeFunctionKey, kVK_End: NSEndFunctionKey,
                kVK_PageUp: NSPageUpFunctionKey, kVK_PageDown: NSPageDownFunctionKey,
                kVK_ForwardDelete: NSDeleteFunctionKey,
                kVK_F1: NSF1FunctionKey, kVK_F2: NSF2FunctionKey, kVK_F3: NSF3FunctionKey, kVK_F4: NSF4FunctionKey,
                kVK_F5: NSF5FunctionKey, kVK_F6: NSF6FunctionKey, kVK_F7: NSF7FunctionKey, kVK_F8: NSF8FunctionKey,
                kVK_F9: NSF9FunctionKey, kVK_F10: NSF10FunctionKey, kVK_F11: NSF11FunctionKey, kVK_F12: NSF12FunctionKey,
            ]
            switch code {
            case kVK_Return: key = "\r"
            case kVK_Tab: key = "\t"
            case kVK_Space: key = " "
            case kVK_Delete: key = "\u{8}"
            case kVK_Escape: key = "\u{1b}"
            default:
                guard let fn = special[code], let scalar = UnicodeScalar(fn) else { return nil }
                key = String(Character(scalar))
            }
        }
        var flags: NSEvent.ModifierFlags = []
        if carbonModifiers & UInt32(cmdKey) != 0 { flags.insert(.command) }
        if carbonModifiers & UInt32(optionKey) != 0 { flags.insert(.option) }
        if carbonModifiers & UInt32(controlKey) != 0 { flags.insert(.control) }
        if carbonModifiers & UInt32(shiftKey) != 0 { flags.insert(.shift) }
        return (key, flags)
    }
}
