import Carbon
import Foundation

/// 선택 가능한 키보드 입력 소스 하나 (예: ABC, 2벌식).
public struct InputSourceItem: Identifiable, Hashable, Sendable {
    /// kTISPropertyInputSourceID (예: "com.apple.inputmethod.Korean.2SetKorean").
    public let id: String
    public let name: String
    /// false 이면 한·중·일·베트남어 같은 비라틴(CJKV) 입력기 — 전환 우회책 대상.
    public let isASCIICapable: Bool
}

/// Text Input Sources(TIS) API 의 얇은 래퍼.
public enum InputSourceCatalog {
    /// 사용자가 시스템 설정에서 켜 둔(enabled), 선택 가능한 키보드 입력 소스 목록.
    public static func available() -> [InputSourceItem] {
        sources().compactMap(item(for:))
    }

    public static func currentID() -> String? {
        guard let src = TISCopyCurrentKeyboardInputSource()?.takeRetainedValue() else { return nil }
        return string(src, kTISPropertyInputSourceID)
    }

    /// 현재 키보드 레이아웃으로 쓸 수 있는 ASCII 입력 소스 (보통 ABC).
    static func asciiCapableLayout() -> TISInputSource? {
        TISCopyCurrentASCIICapableKeyboardLayoutInputSource()?.takeRetainedValue()
    }

    static func source(id: String) -> TISInputSource? {
        let filter = [kTISPropertyInputSourceID: id] as CFDictionary
        let list = TISCreateInputSourceList(filter, false)?.takeRetainedValue() as? [TISInputSource]
        return list?.first
    }

    static func sources() -> [TISInputSource] {
        let filter: [CFString: Any] = [
            kTISPropertyInputSourceCategory: kTISCategoryKeyboardInputSource as Any,
            kTISPropertyInputSourceIsSelectCapable: true,
        ]
        // includeAllInstalled=false → 사용자가 켜 둔 입력 소스만.
        return TISCreateInputSourceList(filter as CFDictionary, false)?.takeRetainedValue() as? [TISInputSource] ?? []
    }

    static func item(for src: TISInputSource) -> InputSourceItem? {
        guard let id = string(src, kTISPropertyInputSourceID) else { return nil }
        return InputSourceItem(
            id: id,
            name: string(src, kTISPropertyLocalizedName) ?? id,
            isASCIICapable: bool(src, kTISPropertyInputSourceIsASCIICapable)
        )
    }

    @discardableResult
    static func select(_ src: TISInputSource) -> Bool {
        TISSelectInputSource(src) == noErr
    }

    private static func property(_ src: TISInputSource, _ key: CFString) -> AnyObject? {
        guard let raw = TISGetInputSourceProperty(src, key) else { return nil }
        return Unmanaged<AnyObject>.fromOpaque(raw).takeUnretainedValue()
    }

    private static func string(_ src: TISInputSource, _ key: CFString) -> String? {
        property(src, key) as? String
    }

    private static func bool(_ src: TISInputSource, _ key: CFString) -> Bool {
        guard let value = property(src, key) else { return false }
        return CFBooleanGetValue((value as! CFBoolean))
    }
}
