import XCTest
@testable import ColorPicker
@testable import IsletCore

final class ColorPickerTests: XCTestCase {
    let orange = PickedColor(red: 1, green: 128.0 / 255, blue: 0)

    func testFormats() {
        XCTAssertEqual(ColorCodeFormat.hex.format(orange), "#FF8000")
        XCTAssertEqual(ColorCodeFormat.rgb.format(orange), "255, 128, 0")
        XCTAssertEqual(ColorCodeFormat.hsl.format(orange), "hsl(30, 100%, 50%)")
        XCTAssertEqual(ColorCodeFormat.swiftUI.format(orange), "Color(red: 1.000, green: 0.502, blue: 0.000)")
        XCTAssertEqual(ColorCodeFormat.css.format(orange), "rgb(255 128 0)")
    }

    func testHSLEdgeCases() {
        XCTAssertEqual(PickedColor(red: 0.5, green: 0.5, blue: 0.5).hsl.1, 0)   // 회색은 채도 0
        XCTAssertEqual(PickedColor(red: 0, green: 0, blue: 1).hsl.0, 240)
        XCTAssertEqual(PickedColor(red: 1, green: 0, blue: 0.5).hsl.0, 330)
        XCTAssertEqual(PickedColor(red: 2, green: -1, blue: 0).hex, "#FF0000") // 범위 밖은 자름
    }

    func testNSColorConversion() {
        let c = PickedColor(NSColor(srgbRed: 0.2, green: 0.4, blue: 0.6, alpha: 1))
        XCTAssertEqual(c?.hex, "#336699")
    }

    @MainActor
    func testRecentColorsDedupAndLimit() {
        let settings = ColorPickerSettings(defaults: UserDefaults(suiteName: "islet.test.color.\(UUID().uuidString)")!)
        XCTAssertEqual(settings.values.hotKey, ColorPickerSettings.defaultHotKey)
        for i in 0..<15 { settings.remember(PickedColor(red: Double(i) / 20, green: 0, blue: 0)) }
        XCTAssertEqual(settings.values.recent.count, ColorPickerSettings.recentLimit)
        settings.remember(PickedColor(red: 5.0 / 20, green: 0, blue: 0))
        XCTAssertEqual(settings.values.recent.first?.hex, PickedColor(red: 0.25, green: 0, blue: 0).hex)
        XCTAssertEqual(Set(settings.values.recent.map(\.hex)).count, settings.values.recent.count)
    }

    @MainActor
    func testTileOffByDefaultAndDistinctShortcut() {
        let store = QuickLayoutStore(defaults: UserDefaults(suiteName: "islet.test.cl.\(UUID().uuidString)")!)
        XCTAssertFalse(store.values.notchTiles.isEnabled(.colorPicker))
        XCTAssertFalse(store.values.panelTiles.isEnabled(.colorPicker))
        XCTAssertNotEqual(ColorPickerSettings.defaultHotKey.displayString, "⇧⌘V")
        XCTAssertEqual(ColorPickerSettings.defaultHotKey.displayString, "⌃⌥⌘C")
    }
}
