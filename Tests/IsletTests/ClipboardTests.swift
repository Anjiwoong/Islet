import AppKit
import XCTest
@testable import Clipboard

@MainActor
final class ClipboardTests: XCTestCase {
    private var dir: URL!

    override func setUp() async throws {
        dir = FileManager.default.temporaryDirectory.appendingPathComponent("ClipboardTests-\(UUID().uuidString)")
    }

    override func tearDown() async throws {
        try? FileManager.default.removeItem(at: dir)
    }

    func testDedupesAndMovesToTop() {
        let h = ClipboardHistory(directory: dir, limit: 100)
        h.add(.text("a")); h.add(.text("b")); h.add(.text("a"))
        XCTAssertEqual(h.items.map(\.text), ["a", "b"])
    }

    func testLimitAppliesOnlyToUnpinned() {
        let h = ClipboardHistory(directory: dir, limit: 3)
        h.add(.text("keep"))
        h.togglePin(h.items[0].id)
        for i in 1...5 { h.add(.text("t\(i)")) }
        XCTAssertEqual(h.items.filter { !$0.pinned }.map(\.text), ["t5", "t4", "t3"])
        XCTAssertEqual(h.ordered.first?.text, "keep") // 고정 항목이 맨 위
        h.limit = 1
        XCTAssertEqual(h.items.count, 2)
    }

    func testSearchAndRemoveAndClearKeepsPinned() {
        let h = ClipboardHistory(directory: dir)
        h.add(.text("Hello World")); h.add(.text("안녕하세요")); h.add(.files(["/tmp/보고서.pdf"]))
        XCTAssertEqual(h.filtered("hello").map(\.text), ["Hello World"])
        XCTAssertEqual(h.filtered("보고서").count, 1)
        XCTAssertEqual(h.filtered("").count, 3)
        h.togglePin(h.items.first { $0.text == "안녕하세요" }!.id)
        h.remove(h.items.first { $0.text == "Hello World" }!.id)
        h.clear(keepPinned: true)
        XCTAssertEqual(h.items.map(\.text), ["안녕하세요"])
        h.clear(keepPinned: false)
        XCTAssertTrue(h.items.isEmpty)
    }

    func testPersistsLocallyAcrossRestartWithImages() throws {
        let h = ClipboardHistory(directory: dir)
        let rep = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: 4, pixelsHigh: 3, bitsPerSample: 8, samplesPerPixel: 4,
                                   hasAlpha: true, isPlanar: false, colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0)!
        let png = try XCTUnwrap(rep.representation(using: .png, properties: [:]))
        let image = try XCTUnwrap(h.makeImageItem(png: png, size: CGSize(width: 4, height: 3), source: nil))
        h.add(image)
        h.add(.text("memo"))
        h.save()
        let reloaded = ClipboardHistory(directory: dir)
        XCTAssertEqual(reloaded.items.map(\.kind), [.text, .image])
        XCTAssertEqual(reloaded.items[1].title, "이미지 4×3")
        let file = try XCTUnwrap(reloaded.imageURL(for: reloaded.items[1]))
        XCTAssertTrue(FileManager.default.fileExists(atPath: file.path))
        // 같은 이미지를 다시 복사하면 파일을 늘리지 않는다.
        let again = try XCTUnwrap(reloaded.makeImageItem(png: png, size: CGSize(width: 4, height: 3), source: nil))
        reloaded.add(again)
        XCTAssertEqual(reloaded.items.count, 2)
        XCTAssertEqual(try FileManager.default.contentsOfDirectory(atPath: file.deletingLastPathComponent().path).count, 1)
        // 지우면 이미지 파일도 지운다.
        reloaded.clear(keepPinned: false)
        XCTAssertFalse(FileManager.default.fileExists(atPath: file.path))
    }

    func testSkipsConcealedTypesAndExcludedApps() {
        let excluded: Set<String> = ["com.apple.keychainaccess"]
        XCTAssertFalse(ClipboardPrivacy.shouldRecord(types: ["public.utf8-plain-text", "org.nspasteboard.ConcealedType"], sourceBundleID: nil, excludedApps: excluded))
        XCTAssertFalse(ClipboardPrivacy.shouldRecord(types: ["public.utf8-plain-text", "org.nspasteboard.TransientType"], sourceBundleID: nil, excludedApps: excluded))
        XCTAssertFalse(ClipboardPrivacy.shouldRecord(types: ["public.utf8-plain-text"], sourceBundleID: "com.apple.keychainaccess", excludedApps: excluded))
        XCTAssertTrue(ClipboardPrivacy.shouldRecord(types: ["public.utf8-plain-text"], sourceBundleID: "com.apple.TextEdit", excludedApps: excluded))
        XCTAssertTrue(ClipboardSettings.Values().excludedApps.contains("com.apple.Passwords"))
    }

    func testMonitorRecordsAndSkipsConcealed() {
        let pasteboard = NSPasteboard.withUniqueName()
        defer { pasteboard.releaseGlobally() }
        let settings = ClipboardSettings(defaults: UserDefaults(suiteName: "ClipboardTests-\(UUID().uuidString)")!)
        settings.values.excludedApps = []
        let h = ClipboardHistory(directory: dir)
        let monitor = ClipboardMonitor(history: h, settings: settings, pasteboard: pasteboard)
        pasteboard.clearContents(); pasteboard.setString("공개 메모", forType: .string)
        monitor.poll()
        pasteboard.clearContents()
        pasteboard.setString("hunter2", forType: .string)
        pasteboard.setData(Data(), forType: NSPasteboard.PasteboardType("org.nspasteboard.ConcealedType"))
        monitor.poll()
        monitor.poll() // 바뀐 것 없음
        XCTAssertEqual(h.items.map(\.text), ["공개 메모"])
    }

    func testPopupKeyboardModel() {
        let h = ClipboardHistory(directory: dir)
        h.add(.text("one")); h.add(.text("two")); h.add(.text("three"))
        let model = ClipboardPopupModel(history: h)
        var pasted: [String] = []
        model.onPaste = { pasted.append($0.text ?? "") }
        model.move(1); model.move(5)
        XCTAssertEqual(model.selection, 2)
        model.move(-10)
        XCTAssertEqual(model.selection, 0)
        model.query = "tw"
        model.paste()
        XCTAssertEqual(pasted, ["two"])
        model.query = ""
        model.selection = 2
        model.togglePinSelected() // "one" 고정 → 맨 위로, 선택도 따라감
        XCTAssertEqual(model.selectedItem?.text, "one")
        XCTAssertEqual(model.selection, 0)
        model.deleteSelected()
        XCTAssertEqual(h.items.map(\.text), ["three", "two"])
    }

    func testDefaultHotKeyIsCommandShiftV() {
        XCTAssertEqual(ClipboardSettings.defaultHotKey.displayString, "⇧⌘V")
        let old = #"{"limit":50}"#.data(using: .utf8)!
        let values = try? JSONDecoder().decode(ClipboardSettings.Values.self, from: old)
        XCTAssertEqual(values?.limit, 50)
        XCTAssertEqual(values?.hotKey, ClipboardSettings.defaultHotKey)
        XCTAssertTrue(values?.enabled == true)
    }
}
