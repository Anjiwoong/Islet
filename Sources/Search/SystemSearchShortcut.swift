import Carbon.HIToolbox
import Foundation
import IsletCore

/// 시스템 검색 단축키 읽기·끄기·되돌리기 (어떤 키에 걸려 있든 그 키를 검색창에 넘긴다).
///
/// 시스템 단축키는 `com.apple.symbolichotkeys` 의 `AppleSymbolicHotKeys` 사전에 번호별로 저장되고, 64번이 '시스템 검색 보기' 다.
/// 항목 꼴: `{ enabled = 1; value = { parameters = (32, 49, 1048576); type = standard; }; }`
/// (문자 코드, 가상 키 코드, 수정키 — 1048576 은 ⌘).
/// 설정 파일만 바꾸면 다시 로그인해야 반영되므로, 윈도 서버의 지금 상태도 같이 바꿔 바로 적용한다.
public enum SystemSearchShortcut {
    public static let domain = "com.apple.symbolichotkeys"
    public static let key = "AppleSymbolicHotKeys"
    /// '시스템 검색 보기' 단축키 번호.
    public static let spotlightID = 64

    /// 항목이 없을 때 시스템이 쓰는 기본값 (⌘Space, 켜짐).
    public static let defaultParameters: [Int] = [32, kVK_Space, 1_048_576]

    /// ⌘Space (시스템 기본값).
    public static let commandSpace = KeyCombo(keyCode: UInt32(kVK_Space), carbonModifiers: UInt32(cmdKey))

    // MARK: - 순수 로직 (테스트 대상)

    /// 시스템 검색 항목 (없으면 nil — 기본값 ⌘Space 로 켜진 상태).
    public static func entry(in hotkeys: [String: Any]) -> [String: Any]? {
        hotkeys[String(spotlightID)] as? [String: Any]
    }

    /// 항목이 켜져 있는지 (항목이 없으면 기본값으로 켜짐).
    public static func isEnabled(_ entry: [String: Any]?) -> Bool {
        guard let entry else { return true }
        return (entry["enabled"] as? NSNumber)?.boolValue ?? (entry["enabled"] as? Bool) ?? false
    }

    /// 항목의 (문자, 키 코드, 수정키). 없거나 읽을 수 없으면 기본값.
    public static func parameters(_ entry: [String: Any]?) -> [Int] {
        guard let value = entry?["value"] as? [String: Any], let params = value["parameters"] as? [Any], params.count == 3 else {
            return defaultParameters
        }
        let ints = params.compactMap { ($0 as? NSNumber)?.intValue ?? ($0 as? Int) }
        return ints.count == 3 ? ints : defaultParameters
    }

    /// 항목의 키 조합 (Carbon 수정키로 바꿔서).
    public static func combo(_ entry: [String: Any]?) -> KeyCombo {
        let params = parameters(entry)
        return KeyCombo(keyCode: UInt32(params[1]), carbonModifiers: carbonModifiers(fromCocoa: params[2]))
    }

    /// 시스템 검색이 지금 ⌘Space 로 켜져 있는지.
    public static func usesCommandSpace(_ entry: [String: Any]?) -> Bool {
        isEnabled(entry) && combo(entry) == commandSpace
    }

    /// 켜진 시스템 검색이 이 조합을 먼저 가져가는지 (검색창 단축키와 겹침 경고용).
    public static func systemSearchTakes(_ combo: KeyCombo?, in hotkeys: [String: Any]) -> Bool {
        guard let combo else { return false }
        let entry = entry(in: hotkeys)
        return isEnabled(entry) && self.combo(entry) == combo
    }

    /// '시스템 검색 대신 쓰기' 로 바뀔 내용.
    public struct TakeoverPlan: Equatable {
        /// 시스템 검색에 걸려 있던 키 — 검색창이 그대로 받는다.
        public let combo: KeyCombo
        /// 시스템 검색이 켜져 있었는지.
        public let wasEnabled: Bool
        /// 64번(시스템 검색)만 끈 사전. 다른 번호(입력 소스 전환 등)는 그대로다.
        public let hotkeys: [String: Any]

        public static func == (a: TakeoverPlan, b: TakeoverPlan) -> Bool { a.combo == b.combo && a.wasEnabled == b.wasEnabled }
    }

    /// 지금 시스템 검색에 걸린 키를 그대로 검색창에 넘기는 계획.
    public static func takeover(_ hotkeys: [String: Any]) -> TakeoverPlan {
        let entry = entry(in: hotkeys)
        return TakeoverPlan(combo: combo(entry), wasEnabled: isEnabled(entry), hotkeys: disabling(hotkeys))
    }

    /// 시스템 검색 단축키를 끈 사전 (키 조합은 그대로 둔다).
    public static func disabling(_ hotkeys: [String: Any]) -> [String: Any] {
        var result = hotkeys
        var entry = self.entry(in: hotkeys) ?? [
            "value": ["parameters": defaultParameters, "type": "standard"] as [String: Any],
        ]
        entry["enabled"] = false
        result[String(spotlightID)] = entry
        return result
    }

    /// 되돌린 사전: 저장해 둔 원래 항목으로, 원래 항목이 없었으면 항목을 지워 시스템 기본값(⌘Space 켜짐)으로.
    public static func restoring(_ hotkeys: [String: Any], original: [String: Any]?) -> [String: Any] {
        var result = hotkeys
        result[String(spotlightID)] = original
        return result
    }

    /// 시스템 검색 말고 같은 키 조합을 쓰는 켜진 시스템 단축키 이름 (예: 넘길 키를 입력 소스 전환에도 쓰는 경우).
    /// 이런 단축키가 있으면 시스템이 먼저 받아 검색창이 열리지 않는다.
    public static func otherShortcuts(using combo: KeyCombo, in hotkeys: [String: Any]) -> [String] {
        hotkeys.compactMap { key, value -> (Int, String)? in
            guard let id = Int(key), id != spotlightID, let entry = value as? [String: Any],
                  (entry["value"] as? [String: Any])?["parameters"] != nil,
                  isEnabled(entry), self.combo(entry) == combo else { return nil }
            return (id, name(of: id))
        }
        .sorted { $0.0 < $1.0 }.map(\.1)
    }

    static func name(of id: Int) -> String {
        switch id {
        case 60: "이전 입력 소스 선택"
        case 61: "입력 메뉴에서 다음 소스 선택"
        case 65: "Finder 검색 윈도우 보기"
        default: "시스템 단축키 \(id)번"
        }
    }

    /// Cocoa 수정키 마스크(NSEvent.ModifierFlags) → Carbon 마스크.
    static func carbonModifiers(fromCocoa flags: Int) -> UInt32 {
        var result: UInt32 = 0
        if flags & 1 << 20 != 0 { result |= UInt32(cmdKey) }
        if flags & 1 << 19 != 0 { result |= UInt32(optionKey) }
        if flags & 1 << 18 != 0 { result |= UInt32(controlKey) }
        if flags & 1 << 17 != 0 { result |= UInt32(shiftKey) }
        return result
    }

    /// 항목을 저장용 데이터로 (원래 값 보관).
    public static func archive(_ entry: [String: Any]?) -> Data? {
        guard let entry else { return nil }
        return try? PropertyListSerialization.data(fromPropertyList: entry, format: .binary, options: 0)
    }

    public static func unarchive(_ data: Data?) -> [String: Any]? {
        guard let data else { return nil }
        return (try? PropertyListSerialization.propertyList(from: data, format: nil)) as? [String: Any]
    }

    // MARK: - 시스템 설정 읽기·쓰기

    /// 지금 저장된 시스템 단축키 사전.
    public static func readHotKeys() -> [String: Any] {
        CFPreferencesAppSynchronize(domain as CFString)
        return CFPreferencesCopyAppValue(key as CFString, domain as CFString) as? [String: Any] ?? [:]
    }

    /// 사전을 저장하고, 시스템 검색 항목을 윈도 서버에도 바로 적용한다.
    @discardableResult
    public static func write(_ hotkeys: [String: Any]) -> Bool {
        CFPreferencesSetValue(key as CFString, hotkeys as CFDictionary, domain as CFString,
                              kCFPreferencesCurrentUser, kCFPreferencesAnyHost)
        let saved = CFPreferencesSynchronize(domain as CFString, kCFPreferencesCurrentUser, kCFPreferencesAnyHost)
        applyLive(entry(in: hotkeys))
        return saved
    }

    /// 다시 로그인하지 않아도 되도록 지금 세션의 시스템 단축키 상태를 바꾼다 (윈도 서버 함수, 없으면 건너뜀).
    static func applyLive(_ entry: [String: Any]?) {
        let params = parameters(entry)
        _ = WindowServerHotKeys.setValue(spotlightID, character: params[0], keyCode: params[1], modifiers: params[2])
        _ = WindowServerHotKeys.setEnabled(spotlightID, isEnabled(entry))
    }

    /// 윈도 서버에 지금 걸려 있는 상태 (확인용).
    public static func liveIsEnabled() -> Bool? {
        WindowServerHotKeys.isEnabled(spotlightID)
    }
}

/// 윈도 서버의 시스템 단축키 함수 (CoreGraphics 에 들어 있는 함수를 이름으로 찾는다. 없으면 nil).
enum WindowServerHotKeys {
    private typealias SetEnabledFn = @convention(c) (Int32, Bool) -> Int32
    private typealias IsEnabledFn = @convention(c) (Int32) -> Bool
    private typealias SetValueFn = @convention(c) (Int32, UInt16, UInt16, UInt32) -> Int32

    private static let handle = dlopen(nil, RTLD_NOW)

    private static func symbol<T>(_ name: String, as: T.Type) -> T? {
        guard let pointer = dlsym(handle, name) else { return nil }
        return unsafeBitCast(pointer, to: T.self)
    }

    static func setEnabled(_ id: Int, _ enabled: Bool) -> Bool {
        guard let fn = symbol("CGSSetSymbolicHotKeyEnabled", as: SetEnabledFn.self) else { return false }
        return fn(Int32(id), enabled) == 0
    }

    static func isEnabled(_ id: Int) -> Bool? {
        guard let fn = symbol("CGSIsSymbolicHotKeyEnabled", as: IsEnabledFn.self) else { return nil }
        return fn(Int32(id))
    }

    static func setValue(_ id: Int, character: Int, keyCode: Int, modifiers: Int) -> Bool {
        guard let fn = symbol("CGSSetSymbolicHotKeyValue", as: SetValueFn.self) else { return false }
        return fn(Int32(id), UInt16(truncatingIfNeeded: character), UInt16(truncatingIfNeeded: keyCode), UInt32(truncatingIfNeeded: modifiers)) == 0
    }
}
