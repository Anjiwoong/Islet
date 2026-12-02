import SwiftUI

public extension Color {
    /// "#RRGGBB" 또는 "RRGGBB" → 색 (sRGB). 형식이 틀리면 nil.
    init?(hex: String) {
        guard let rgb = RGBHex.parse(hex) else { return nil }
        self.init(.sRGB, red: rgb.r, green: rgb.g, blue: rgb.b, opacity: 1)
    }
}

/// HEX 문자열 해석 (순수 — 테스트 대상).
public enum RGBHex {
    public static func parse(_ hex: String) -> (r: Double, g: Double, b: Double)? {
        var s = hex.trimmingCharacters(in: .whitespaces)
        if s.hasPrefix("#") { s.removeFirst() }
        guard s.count == 6, let v = UInt32(s, radix: 16) else { return nil }
        return (Double((v >> 16) & 0xFF) / 255, Double((v >> 8) & 0xFF) / 255, Double(v & 0xFF) / 255)
    }
}
