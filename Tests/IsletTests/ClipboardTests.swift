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
    // MARK: 보안 점검 M2

    func testNewInstallDefaultsOffWithSevenDayRetentionAndSecretSkip() {
        let defaults = UserDefaults(suiteName: "ClipboardTests-\(UUID().uuidString)")!
        let settings = ClipboardSettings(defaults: defaults, legacyHistoryExists: false)
        XCTAssertFalse(settings.values.enabled)
        XCTAssertEqual(settings.values.retentionDays, 7)
        XCTAssertEqual(settings.values.maxAge, 7 * 86_400)
        XCTAssertTrue(settings.values.skipSecrets)
        // 다시 읽어도 새 기본값 그대로 (예전 설정으로 오해하지 않음).
        XCTAssertFalse(ClipboardSettings(defaults: defaults, legacyHistoryExists: true).values.enabled)
    }

    func testExistingUserKeepsBehaviourAndData() throws {
        // 1.1.0 에서 설정을 바꾼 적 있는 사람: 저장된 값(켜짐)을 지키고 기간 제한은 없음.
        let old = #"{"enabled":true,"limit":200,"recordImages":true}"#.data(using: .utf8)!
        let values = try JSONDecoder().decode(ClipboardSettings.Values.self, from: old)
        XCTAssertTrue(values.enabled)
        XCTAssertEqual(values.limit, 200)
        XCTAssertEqual(values.retentionDays, 0)
        XCTAssertNil(values.maxAge)
        XCTAssertTrue(values.skipSecrets)
        // 직접 끈 사람은 꺼진 채로.
        let off = try JSONDecoder().decode(ClipboardSettings.Values.self, from: #"{"enabled":false}"#.data(using: .utf8)!)
        XCTAssertFalse(off.enabled)
        // 설정은 바꾼 적 없고 기록만 있는 사람: 예전처럼 켜짐·기간 제한 없음.
        let legacy = ClipboardSettings(defaults: UserDefaults(suiteName: "ClipboardTests-\(UUID().uuidString)")!, legacyHistoryExists: true)
        XCTAssertTrue(legacy.values.enabled)
        XCTAssertEqual(legacy.values.retentionDays, 0)
    }

    func testRetentionPrunesOldUnpinnedOnly() {
        let now = Date()
        let h = ClipboardHistory(directory: dir, limit: 100, maxAge: 7 * 86_400)
        h.add(.text("old", date: now.addingTimeInterval(-8 * 86_400)))
        h.add(.text("old-pinned", date: now.addingTimeInterval(-9 * 86_400)))
        h.togglePin(h.items.first { $0.text == "old-pinned" }!.id)
        h.add(.text("new", date: now.addingTimeInterval(-60)))
        h.prune(now: now)
        XCTAssertEqual(Set(h.items.compactMap(\.text)), ["old-pinned", "new"])
        h.maxAge = nil
        h.add(.text("ancient", date: now.addingTimeInterval(-400 * 86_400)))
        h.prune(now: now)
        XCTAssertTrue(h.items.contains { $0.text == "ancient" })
    }

    func testHistoryFilesArePrivateAndExcludedFromBackup() throws {
        let h = ClipboardHistory(directory: dir)
        h.add(.text("memo"))
        h.save()
        let fm = FileManager.default
        let dirPerm = try XCTUnwrap(fm.attributesOfItem(atPath: dir.path)[.posixPermissions] as? Int)
        let filePerm = try XCTUnwrap(fm.attributesOfItem(atPath: dir.appendingPathComponent("history.json").path)[.posixPermissions] as? Int)
        XCTAssertEqual(dirPerm, 0o700)
        XCTAssertEqual(filePerm, 0o600)
        XCTAssertEqual(try dir.resourceValues(forKeys: [.isExcludedFromBackupKey]).isExcludedFromBackup, true)
        // 예전 버전처럼 느슨한 권한이어도 다시 열면 고친다.
        try fm.setAttributes([.posixPermissions: 0o755], ofItemAtPath: dir.path)
        try fm.setAttributes([.posixPermissions: 0o644], ofItemAtPath: dir.appendingPathComponent("history.json").path)
        _ = ClipboardHistory(directory: dir)
        XCTAssertEqual(try fm.attributesOfItem(atPath: dir.path)[.posixPermissions] as? Int, 0o700)
        XCTAssertEqual(try fm.attributesOfItem(atPath: dir.appendingPathComponent("history.json").path)[.posixPermissions] as? Int, 0o600)
    }

    func testLooksLikeSecret() {
        for secret in ["Tr0ub4dor&3", "hunter2!X", "sk-abc123DEF456ghi789", "ghp_abcdefghijklmnop1234567890",
                       "AKIAIOSFODNN7EXAMPLE", "a8f5f167f44f4964e6c998dee827110c",
                       "-----BEGIN OPENSSH PRIVATE KEY-----\nabc\n-----END OPENSSH PRIVATE KEY-----"] {
            XCTAssertTrue(ClipboardPrivacy.looksLikeSecret(secret), secret)
        }
        for normal in ["hello", "회의 시간: 목요일 오후 3시", "https://example.com/Path?a=1", "/Users/me/Documents/Report2026.pdf",
                       "someone@example.com", "010-1234-5678", "swift build -c release", "README.md", "Report_2026-v2.pdf", "안녕하세요Abc123!",
                       "CamelCaseWord", "3,500,000원"] {
            XCTAssertFalse(ClipboardPrivacy.looksLikeSecret(normal), normal)
        }
    }

    func testMonitorSkipsSecretsOnlyWhenOptionOn() {
        let pasteboard = NSPasteboard.withUniqueName()
        defer { pasteboard.releaseGlobally() }
        let settings = ClipboardSettings(defaults: UserDefaults(suiteName: "ClipboardTests-\(UUID().uuidString)")!, legacyHistoryExists: false)
        settings.values.excludedApps = []
        let h = ClipboardHistory(directory: dir)
        let monitor = ClipboardMonitor(history: h, settings: settings, pasteboard: pasteboard)
        pasteboard.clearContents(); pasteboard.setString("Tr0ub4dor&3", forType: .string)
        monitor.poll()
        XCTAssertTrue(h.items.isEmpty)
        settings.values.skipSecrets = false
        pasteboard.clearContents(); pasteboard.setString("Tr0ub4dor&3", forType: .string)
        monitor.poll()
        XCTAssertEqual(h.items.map(\.text), ["Tr0ub4dor&3"])
    }
}

final class ClipboardImageConversionTests: XCTestCase {
    func testConvertsTIFFToPNGOffMain() throws {
        let image = NSImage(size: NSSize(width: 3, height: 2), flipped: false) { rect in
            NSColor.systemTeal.setFill(); rect.fill(); return true
        }
        let tiff = try XCTUnwrap(image.tiffRepresentation)
        let done = expectation(description: "변환")
        DispatchQueue.global().async {
            let converted = ClipboardMonitor.pngImage(from: tiff)
            XCTAssertNotNil(converted)
            XCTAssertEqual(converted?.png.prefix(4), Data([0x89, 0x50, 0x4E, 0x47]))
            XCTAssertNil(ClipboardMonitor.pngImage(from: Data("not an image".utf8)))
            done.fulfill()
        }
        wait(for: [done], timeout: 5)
    }
}
