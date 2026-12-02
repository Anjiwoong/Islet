import XCTest
@testable import IsletCore

@MainActor
final class UpdaterTests: XCTestCase {
    private var root: URL { URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent() }

    func testCheckNowOnlyWhenAvailableAndIdle() {
        let controls = UpdateControls()
        var checks = 0
        controls.onCheckNow = { checks += 1 }
        controls.checkNow()
        XCTAssertEqual(checks, 0) // 엔진 연결 전(개발 빌드)
        controls.isAvailable = true
        controls.checkNow()
        XCTAssertEqual(checks, 1)
        controls.canCheck = false // 이미 확인·설치 중
        controls.checkNow()
        XCTAssertEqual(checks, 1)
    }

    func testAutomaticToggleForwardsToEngine() {
        let controls = UpdateControls()
        var received: [Bool] = []
        controls.onSetAutomaticallyChecks = { received.append($0) }
        controls.setAutomaticallyChecks(false)
        XCTAssertFalse(controls.automaticallyChecks)
        XCTAssertEqual(received, [false])
    }

    /// 공개키만 Info.plist 에 있고, 피드는 HTTPS GitHub 릴리스 자산이어야 한다.
    func testInfoPlistHasFeedAndPublicKeyOnly() throws {
        let data = try Data(contentsOf: root.appendingPathComponent("Resources/Info.plist"))
        let plist = try XCTUnwrap(PropertyListSerialization.propertyList(from: data, format: nil) as? [String: Any])
        let feed = try XCTUnwrap(plist["SUFeedURL"] as? String)
        XCTAssertTrue(feed.hasPrefix("https://github.com/"), feed)
        XCTAssertTrue(feed.hasSuffix("/appcast.xml"))
        let key = try XCTUnwrap(plist["SUPublicEDKey"] as? String)
        XCTAssertEqual(Data(base64Encoded: key)?.count, 32) // Ed25519 공개키
        XCTAssertNil(plist["SUPrivateEDKey"])
        // EdDSA 를 압축 풀기 전에 확인하고(코드 서명만으로 키를 바꾸는 길을 막음), 피드도 서명된 것만 받는다.
        XCTAssertEqual(plist["SUVerifyUpdateBeforeExtraction"] as? Bool, true)
        XCTAssertEqual(plist["SURequireSignedFeed"] as? Bool, true)
    }

    func testFeedOverrideOnlyAcceptsLocalhost() {
        XCTAssertEqual(UpdateFeedPolicy.allowedOverride("http://127.0.0.1:8000/appcast.xml"), "http://127.0.0.1:8000/appcast.xml")
        XCTAssertEqual(UpdateFeedPolicy.allowedOverride("http://localhost:8000/appcast.xml"), "http://localhost:8000/appcast.xml")
        XCTAssertNil(UpdateFeedPolicy.allowedOverride("https://example.com/appcast.xml"))
        XCTAssertNil(UpdateFeedPolicy.allowedOverride("http://127.0.0.1.example.com/appcast.xml"))
        XCTAssertNil(UpdateFeedPolicy.allowedOverride("file:///tmp/appcast.xml"))
        XCTAssertNil(UpdateFeedPolicy.allowedOverride(nil))
    }

    /// 저장소에 EdDSA 개인키가 들어가지 않았는지 (generate_keys -x 로 내보낸 파일 등).
    func testNoPrivateKeyFilesInRepository() throws {
        let tracked = try run("/usr/bin/git", ["-C", root.path, "ls-files"])
        for name in tracked.split(separator: "\n") {
            let lower = name.lowercased()
            XCTAssertFalse(lower.contains("private") && lower.contains("key"), String(name))
            XCTAssertFalse(lower.hasSuffix(".pem") || lower.hasSuffix(".p12"), String(name))
        }
    }

    func testAppcastScriptPrependsAndReplacesSameBuild() throws {
        let dir = FileManager.default.temporaryDirectory.appendingPathComponent("appcast-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: dir) }
        let appcast = dir.appendingPathComponent("appcast.xml").path
        let notes = dir.appendingPathComponent("notes.md")
        try "## 새 기능\n- 파일 보관함\n- 클립보드 기록\n".write(to: notes, atomically: true, encoding: .utf8)
        func add(_ version: String, _ build: String, _ sig: String) throws {
            _ = try run("/usr/bin/python3", [root.appendingPathComponent("scripts/appcast.py").path, "--appcast", appcast,
                                             "--version", version, "--build", build, "--url", "https://example.com/Islet-\(version).zip",
                                             "--length", "10", "--signature", sig, "--notes-file", notes.path])
        }
        try add("1.1.0", "2", "AAA")
        try add("1.2.0", "3", "BBB")
        try add("1.2.0", "3", "CCC") // 같은 빌드 다시 → 교체
        let xml = try String(contentsOfFile: appcast, encoding: .utf8)
        XCTAssertEqual(xml.components(separatedBy: "<item>").count - 1, 2)
        let newest = try XCTUnwrap(xml.range(of: "<sparkle:version>3</sparkle:version>"))
        let older = try XCTUnwrap(xml.range(of: "<sparkle:version>2</sparkle:version>"))
        XCTAssertLessThan(newest.lowerBound, older.lowerBound) // 최신이 위
        XCTAssertTrue(xml.contains("sparkle:edSignature=\"CCC\""))
        XCTAssertFalse(xml.contains("BBB"))
        XCTAssertTrue(xml.contains("&lt;li&gt;파일 보관함&lt;/li&gt;"))
    }

    @discardableResult
    private func run(_ tool: String, _ args: [String]) throws -> String {
        let p = Process()
        p.executableURL = URL(fileURLWithPath: tool)
        p.arguments = args
        let out = Pipe()
        p.standardOutput = out
        p.standardError = Pipe()
        try p.run()
        p.waitUntilExit()
        XCTAssertEqual(p.terminationStatus, 0, "\(tool) \(args)")
        return String(decoding: out.fileHandleForReading.readDataToEndOfFile(), as: UTF8.self)
    }
}
