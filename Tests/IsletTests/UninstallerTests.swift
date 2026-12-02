import XCTest
@testable import Uninstaller

final class LeftoverMatchTests: XCTestCase {
    let app = AppIdentity(url: URL(fileURLWithPath: "/Applications/Foo Bar.app"),
                          bundleIdentifier: "com.foo.FooBar", names: ["Foo Bar", "FooBar", "Foo Bar"])

    func testBundleIDMatches() {
        for name in ["com.foo.FooBar", "com.foo.foobar", "com.foo.FooBar.plist", "com.foo.FooBar.savedState",
                     "com.foo.FooBar.binarycookies", "com.foo.FooBar.3A1B2C.plist", "com.foo.FooBar.ABC-123.plist",
                     "ABCDE12345.com.foo.FooBar", "group.com.foo.FooBar"] {
            XCTAssertEqual(LeftoverScanner.match(entry: name, app: app, allowNameMatch: false), .bundleID, name)
        }
    }

    func testPrefixMatchesAreFlaggedAndNotSelectedByDefault() {
        // 같은 회사의 미리보기판·도우미처럼 번들 ID 로 시작하는 다른 이름.
        for name in ["com.foo.FooBar.helper", "com.foo.FooBar.canary", "com.foo.FooBar.canary.plist",
                     "com.foo.FooBar.canary.savedState", "ABCDE12345.com.foo.FooBar.shared", "com.foo.FooBar.updater.plist"] {
            let reason = LeftoverScanner.match(entry: name, app: app, allowNameMatch: true)
            XCTAssertEqual(reason, .bundleIDPrefix, name)
            XCTAssertEqual(reason?.mayBelongToOtherApp, true, name)
        }
        XCTAssertFalse(Leftover(url: URL(fileURLWithPath: "/x/com.foo.FooBar.canary"), reason: .bundleIDPrefix).selectedByDefault)
        XCTAssertTrue(Leftover(url: URL(fileURLWithPath: "/x/com.foo.FooBar"), reason: .bundleID).selectedByDefault)
        XCTAssertTrue(Leftover(url: URL(fileURLWithPath: "/x/Foo Bar"), reason: .name).selectedByDefault)
    }

    func testExecutableNameMatchIsFlagged() {
        // 실행 파일 이름이 여러 앱이 함께 쓰는 런타임 이름인 경우.
        let shared = AppIdentity(url: URL(fileURLWithPath: "/Applications/Editor.app"), bundleIdentifier: "com.example.editor",
                                 names: ["Editor"], executableName: "Runtime")
        XCTAssertEqual(LeftoverScanner.match(entry: "Runtime", app: shared, allowNameMatch: true), .executableName)
        XCTAssertEqual(LeftoverScanner.match(entry: "Editor", app: shared, allowNameMatch: true), .name)
        XCTAssertTrue(Leftover.Reason.executableName.mayBelongToOtherApp)
        // 실행 파일 이름이 앱 이름과 같으면 그냥 이름 일치.
        let same = AppIdentity(url: URL(fileURLWithPath: "/Applications/Foo Bar.app"), bundleIdentifier: "com.foo.FooBar",
                               names: ["FooBar"], executableName: "FooBar")
        XCTAssertNil(same.executableName)
        XCTAssertEqual(LeftoverScanner.match(entry: "FooBar", app: same, allowNameMatch: true), .name)
    }

    func testSimilarButDifferentAppsDoNotMatch() {
        for name in ["com.foo.FooBarPro", "com.foo.FooBarPro.plist", "com.foo", "com.foo.Other.plist",
                     "ABCDE12345.com.foo.FooBarPro", "xcom.foo.FooBar"] {
            XCTAssertNil(LeftoverScanner.match(entry: name, app: app, allowNameMatch: true), name)
        }
    }

    func testNameMatchOnlyWhereAllowedAndExact() {
        XCTAssertEqual(LeftoverScanner.match(entry: "Foo Bar", app: app, allowNameMatch: true), .name)
        XCTAssertEqual(LeftoverScanner.match(entry: "foobar", app: app, allowNameMatch: true), .name)
        XCTAssertEqual(LeftoverScanner.match(entry: "FooBar.log", app: app, allowNameMatch: true), .name)
        XCTAssertNil(LeftoverScanner.match(entry: "Foo Bar", app: app, allowNameMatch: false))
        XCTAssertNil(LeftoverScanner.match(entry: "Foo Bar Helper", app: app, allowNameMatch: true))
        // 너무 짧은 이름은 이름 매칭하지 않는다.
        let short = AppIdentity(url: URL(fileURLWithPath: "/Applications/Go.app"), bundleIdentifier: "io.go.app", names: ["Go"])
        XCTAssertNil(LeftoverScanner.match(entry: "Go", app: short, allowNameMatch: true))
    }

    func testScanFindsLeftoversInFakeLibrary() throws {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent("IsletUninstall-\(UUID().uuidString)")
        defer { try? FileManager.default.removeItem(at: root) }
        let lib = root.appendingPathComponent("Library")
        let expected = [
            "Application Support/Foo Bar/data.db",
            "Application Support/com.foo.FooBar/x",
            "Caches/com.foo.FooBar/cache.bin",
            "Containers/com.foo.FooBar/Data/a",
            "Group Containers/TEAM123.com.foo.FooBar/b",
            "Preferences/com.foo.FooBar.plist",
            "Preferences/ByHost/com.foo.FooBar.ABC-123.plist",
            "Saved Application State/com.foo.FooBar.savedState/windows.plist",
            "LaunchAgents/com.foo.FooBar.updater.plist",
            "HTTPStorages/com.foo.FooBar/c",
            "Logs/FooBar/log.txt",
        ]
        let unrelated = [
            "Application Support/Other/x",
            "Preferences/com.foo.FooBarPro.plist",
            "Containers/com.foo.Other/x",
            "Preferences/Foo Bar.plist", // Preferences 는 이름 매칭 안 함
        ]
        for path in expected + unrelated {
            let url = lib.appendingPathComponent(path)
            try FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
            try Data("x".utf8).write(to: url)
        }

        let found = LeftoverScanner(libraryURL: lib).scan(app)
        XCTAssertEqual(found.first?.reason, .appBundle)
        let relative = Set(found.dropFirst().map { $0.url.path.replacingOccurrences(of: lib.path + "/", with: "") })
        let expectedTop = Set(expected.map { path -> String in
            // 각 위치 바로 아래 항목(폴더/파일)이 결과 단위다.
            let parts = path.split(separator: "/").map(String.init)
            let depth = path.hasPrefix("Preferences/ByHost") ? 3 : 2
            return parts.prefix(depth).joined(separator: "/")
        })
        XCTAssertEqual(relative, expectedTop)

        let size = LeftoverScanner.diskSize(of: lib.appendingPathComponent("Application Support/Foo Bar"))
        XCTAssertGreaterThan(size, 0)
    }
}

final class UninstallPolicyTests: XCTestCase {
    let isletURL = URL(fileURLWithPath: "/Applications/Islet.app")

    func testRefusals() {
        func refusal(_ path: String, _ bid: String?) -> UninstallPolicy.Refusal? {
            UninstallPolicy.refusal(for: AppIdentity(url: URL(fileURLWithPath: path), bundleIdentifier: bid, names: []),
                                    isletBundleURL: isletURL)
        }
        XCTAssertEqual(refusal("/System/Applications/Calculator.app", "com.apple.calculator"), .systemApp)
        XCTAssertEqual(refusal("/Applications/Safari.app", "com.apple.Safari"), .systemApp)
        XCTAssertEqual(refusal("/Applications/Islet.app", "com.islet.app"), .islet)
        XCTAssertEqual(refusal("/Users/me/Islet copy.app", "com.islet.app"), .islet)
        XCTAssertEqual(refusal("/Applications/Foo", "com.foo"), .notAnApp)
        XCTAssertNil(refusal("/Applications/Slack.app", "com.tinyspeck.slackmacgap"))
    }
}
