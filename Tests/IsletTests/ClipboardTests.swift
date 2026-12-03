import AppKit
import Carbon.HIToolbox
import XCTest
import IsletCore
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
        model.onPaste = { item, _ in pasted.append(item.text ?? "") }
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

    func testDefaultHotKeyAvoidsPasteAsPlainText() {
        XCTAssertEqual(ClipboardSettings.defaultHotKey.displayString, "⌃⌘V")
        // 새 기본값은 흔한 앱 단축키·예전 기본값과 겹치지 않는다
        XCTAssertNil(ShortcutConflicts.warning(for: ClipboardSettings.defaultHotKey, isletOwners: [], systemShortcuts: []))
        XCTAssertNotNil(ShortcutConflicts.warning(for: ClipboardSettings.legacyHotKey, isletOwners: [], systemShortcuts: []))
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

@MainActor
final class ClipboardRichTests: XCTestCase {

    private func tempHistory() -> (ClipboardHistory, URL) {
        let dir = FileManager.default.temporaryDirectory.appendingPathComponent("clip-rich-\(UUID().uuidString)")
        return (ClipboardHistory(directory: dir), dir)
    }

    func testRichPayloadPrefersRichFormatsWithinLimit() {
        let small = Data(repeating: 1, count: 10)
        let huge = Data(repeating: 1, count: ClipboardLimits.maximumRichBytes + 1)
        let payload = ClipboardLimits.richPayload(available: ["public.utf8-plain-text", "public.rtf", "public.html", "com.apple.flat-rtfd"]) { type in
            type == "com.apple.flat-rtfd" ? huge : small
        }
        // 너무 큰 RTFD 는 버리고 RTF·HTML 은 남긴다
        XCTAssertEqual(Set(payload.keys), ["public.rtf", "public.html"])
        XCTAssertTrue(ClipboardLimits.richPayload(available: ["public.utf8-plain-text"]) { _ in small }.isEmpty)
        // 합계 상한
        let half = Data(repeating: 1, count: ClipboardLimits.maximumRichBytes / 2 + 1)
        XCTAssertEqual(ClipboardLimits.richPayload(available: ClipboardLimits.richTypes) { _ in half }.count, 1)
    }

    func testTextSizeLimit() {
        XCTAssertTrue(ClipboardLimits.acceptsText(String(repeating: "a", count: ClipboardLimits.maximumTextBytes)))
        XCTAssertFalse(ClipboardLimits.acceptsText(String(repeating: "a", count: ClipboardLimits.maximumTextBytes + 1)))
        // 한글은 바이트로 센다 (글자당 3바이트)
        XCTAssertFalse(ClipboardLimits.acceptsText(String(repeating: "가", count: ClipboardLimits.maximumTextBytes / 3 + 1)))
    }

    func testRichTextStoredAsFilesAndCleanedUp() throws {
        let (h, dir) = tempHistory()
        defer { try? FileManager.default.removeItem(at: dir) }
        let rtf = Data("{\\rtf1 hello}".utf8)
        let item = h.makeTextItem("hello", rich: ["public.rtf": rtf], source: nil)
        XCTAssertTrue(item.hasRichText)
        h.add(item)
        XCTAssertEqual(h.richData(for: h.items[0])["public.rtf"], rtf)
        let file = try XCTUnwrap(item.richFiles?["public.rtf"])
        let url = h.richDirectory.appendingPathComponent(file)
        XCTAssertTrue(FileManager.default.fileExists(atPath: url.path))
        // 같은 글을 서식 없이 다시 복사하면 마지막 복사를 따르고 예전 서식 파일은 지운다
        h.add(h.makeTextItem("hello", source: nil))
        XCTAssertEqual(h.items.count, 1)
        XCTAssertFalse(h.items[0].hasRichText)
        XCTAssertFalse(FileManager.default.fileExists(atPath: url.path))
        // 지우면 파일도 지운다
        let again = h.makeTextItem("hello", rich: ["public.html": Data("<b>hello</b>".utf8)], source: nil)
        h.add(again)
        let htmlURL = h.richDirectory.appendingPathComponent(try XCTUnwrap(again.richFiles?["public.html"]))
        h.remove(h.items[0].id)
        XCTAssertFalse(FileManager.default.fileExists(atPath: htmlURL.path))
        // 예전 기록(서식 필드 없음)도 읽힌다
        let old = #"[{"id":"\#(UUID().uuidString)","kind":"text","text":"x","contentKey":"text:1","date":0,"pinned":false}]"#
        let decoded = try JSONDecoder().decode([ClipItem].self, from: Data(old.utf8))
        XCTAssertFalse(decoded[0].hasRichText)
    }

    func testMergePlan() {
        XCTAssertEqual(ClipMerge.plan([.text, .text]), .joinedText)
        XCTAssertEqual(ClipMerge.plan([.files, .files]), .joinedFiles)
        XCTAssertEqual(ClipMerge.plan([.text, .image]), .sequence)
        XCTAssertEqual(ClipMerge.plan([.text, .files]), .sequence)
        XCTAssertEqual(ClipMerge.plan([]), .sequence)
        XCTAssertEqual(ClipMerge.joinedText(["a", "b", "c"]), "a\nb\nc")
        XCTAssertEqual(ClipMerge.joinedPaths([["/a", "/b"], ["/b", "/c"]]), ["/a", "/b", "/c"])
        let a = UUID(), b = UUID()
        XCTAssertEqual(ClipMerge.toggle(b, in: ClipMerge.toggle(a, in: [])), [a, b])
        XCTAssertEqual(ClipMerge.toggle(a, in: [a, b]), [b])
    }

    func testPopupMarksPasteInOrder() {
        let (h, dir) = tempHistory()
        defer { try? FileManager.default.removeItem(at: dir) }
        h.add(.text("one")); h.add(.text("two")); h.add(.text("three"))  // 목록: three, two, one
        let model = ClipboardPopupModel(history: h)
        var many: [[String]] = []
        var plainFlags: [Bool] = []
        model.onPasteMany = { items, plain in many.append(items.map { $0.text ?? "" }); plainFlags.append(plain) }
        model.toggleMark(at: 2)   // one
        model.toggleMark(at: 0)   // three
        XCTAssertEqual(model.markOrder(of: h.items[2].id), 1)
        model.paste(plain: true)
        XCTAssertEqual(many, [["one", "three"]])
        XCTAssertEqual(plainFlags, [true])
        // 번호를 눌러 바로 붙이면 고른 것과 상관없이 그 항목만
        var single: [String] = []
        model.onPaste = { item, _ in single.append(item.text ?? "") }
        model.paste(at: 1)
        XCTAssertEqual(single, ["two"])
    }
}

@MainActor
final class ShortcutConflictTests: XCTestCase {
    func testWarnings() {
        let cmdShiftV = KeyCombo(keyCode: UInt32(kVK_ANSI_V), carbonModifiers: UInt32(cmdKey | shiftKey))
        XCTAssertNotNil(ShortcutConflicts.warning(for: cmdShiftV, isletOwners: [], systemShortcuts: []))
        // Islet 안의 다른 기능이 먼저: 그 이름을 보여 준다
        XCTAssertTrue(ShortcutConflicts.warning(for: cmdShiftV, isletOwners: ["색상 추출"], systemShortcuts: [])?.contains("색상 추출") == true)
        let custom = KeyCombo(keyCode: UInt32(kVK_ANSI_K), carbonModifiers: UInt32(controlKey | optionKey | cmdKey))
        XCTAssertNil(ShortcutConflicts.warning(for: custom, isletOwners: [], systemShortcuts: []))
        XCTAssertNotNil(ShortcutConflicts.warning(for: custom, isletOwners: [], systemShortcuts: [custom]))
        XCTAssertNotNil(ShortcutConflicts.warning(for: KeyCombo(keyCode: UInt32(kVK_ANSI_C), carbonModifiers: UInt32(cmdKey)),
                                                  isletOwners: [], systemShortcuts: []))
    }

    func testSymbolicHotKeyParsing() {
        let entries: [[String: Any]] = [
            [kHISymbolicHotKeyCode as String: NSNumber(value: kVK_Space), kHISymbolicHotKeyModifiers as String: NSNumber(value: cmdKey),
             kHISymbolicHotKeyEnabled as String: true],
            // 꺼진 단축키는 뺀다
            [kHISymbolicHotKeyCode as String: NSNumber(value: kVK_ANSI_4), kHISymbolicHotKeyModifiers as String: NSNumber(value: cmdKey | shiftKey),
             kHISymbolicHotKeyEnabled as String: false],
            // ⌘⌥⌃⇧ 밖의 비트(기능 키 등)는 무시
            [kHISymbolicHotKeyCode as String: NSNumber(value: kVK_LeftArrow), kHISymbolicHotKeyModifiers as String: NSNumber(value: controlKey | 0x800000),
             kHISymbolicHotKeyEnabled as String: true],
        ]
        XCTAssertEqual(ShortcutConflicts.combos(fromSymbolicHotKeys: entries), [
            KeyCombo(keyCode: UInt32(kVK_Space), carbonModifiers: UInt32(cmdKey)),
            KeyCombo(keyCode: UInt32(kVK_LeftArrow), carbonModifiers: UInt32(controlKey)),
        ])
    }

    func testHotKeyCenterOwners() {
        let combo = KeyCombo(keyCode: UInt32(kVK_F19), carbonModifiers: UInt32(controlKey | optionKey | shiftKey | cmdKey))
        guard case .success(let token) = HotKeyCenter.shared.register(combo, owner: "테스트 기능", handler: {}) else {
            return XCTFail("등록 실패")
        }
        defer { HotKeyCenter.shared.unregister(token) }
        XCTAssertEqual(HotKeyCenter.shared.owners(of: combo), ["테스트 기능"])
        XCTAssertNil(ShortcutConflicts.currentWarning(for: combo, owner: "테스트 기능"))
        XCTAssertNotNil(ShortcutConflicts.currentWarning(for: combo, owner: "다른 기능"))
    }
}
