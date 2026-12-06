import XCTest
import CoreServices
@testable import IsletCore

final class AppCatalogMonitorTests: XCTestCase {
    private let t0 = Date(timeIntervalSinceReferenceDate: 1000)

    // MARK: 디바운스

    func testDebounceWaitsForQuietPeriod() {
        var d = AppCatalogDebounce(delay: 1, maxDelay: 5)
        XCTAssertNil(d.fireDate)
        XCTAssertFalse(d.shouldFire(at: t0), "변화가 없으면 훑지 않음")
        d.record(at: t0)
        XCTAssertEqual(d.fireDate, t0 + 1)
        XCTAssertFalse(d.shouldFire(at: t0 + 0.5))
        d.record(at: t0 + 0.8)  // 그사이 또 바뀌면 다시 기다림
        XCTAssertEqual(d.fireDate, t0 + 1.8)
        XCTAssertFalse(d.shouldFire(at: t0 + 1.2))
        XCTAssertTrue(d.shouldFire(at: t0 + 1.8))
        XCTAssertNil(d.fireDate, "훑고 나면 비움")
        XCTAssertFalse(d.shouldFire(at: t0 + 10))
    }

    func testDebounceFiresWithinMaxDelayDuringLongCopy() {
        // 큰 앱을 복사하는 동안 변화가 계속 이어져도 maxDelay 안에는 한 번 훑는다.
        var d = AppCatalogDebounce(delay: 1, maxDelay: 5)
        var fired: [TimeInterval] = []
        for step in stride(from: 0.0, through: 12.0, by: 0.5) {
            d.record(at: t0 + step)
            if d.shouldFire(at: t0 + step) { fired.append(step) }
        }
        XCTAssertEqual(fired, [5, 10.5])
        // 복사가 끝난 뒤 조용해지면 마지막으로 한 번 더 (완성된 번들을 읽음).
        XCTAssertEqual(d.fireDate, t0 + 13)
        XCTAssertTrue(d.shouldFire(at: t0 + 13))
    }

    func testDebounceMaxDelayNeverShorterThanDelay() {
        let d = AppCatalogDebounce(delay: 3, maxDelay: 1)
        XCTAssertEqual(d.maxDelay, 3)
    }

    // MARK: 어떤 변화를 볼지

    func testRelevantPaths() {
        let roots = ["/Applications", "/Users/me/Applications"]
        func rel(_ p: String) -> Bool { AppFolderChange.isRelevant(path: p, roots: roots) }
        XCTAssertTrue(rel("/Applications"))
        XCTAssertTrue(rel("/Applications/"))
        XCTAssertTrue(rel("/Applications/Spotify.app"))
        XCTAssertTrue(rel("/Applications/Spotify.app/Contents"))
        XCTAssertTrue(rel("/Applications/Spotify.app/Contents/Info.plist"), "복사가 끝나 번들 정보가 생김")
        XCTAssertTrue(rel("/Applications/Utilities/Tool.app"), "하위 폴더 안의 앱")
        XCTAssertTrue(rel("/Applications/Utilities"))
        XCTAssertTrue(rel("/Users/me/Applications/Web.app"))
        XCTAssertTrue(rel("/Users/me/Applications"), "폴더가 새로 생김")

        XCTAssertFalse(rel("/Applications/Spotify.app/Contents/MacOS/Spotify"), "번들 안 깊은 파일")
        XCTAssertFalse(rel("/Applications/Spotify.app/Contents/Resources/x.png"))
        XCTAssertFalse(rel("/Applications/A/B/C.app"), "훑는 깊이(2단계)보다 깊음")
        XCTAssertFalse(rel("/Applications/A/B/C"))
        XCTAssertFalse(rel("/Applications/.DS_Store"), "숨김 항목")
        XCTAssertFalse(rel("/Applications/.Spotify.app.partial"))
        XCTAssertFalse(rel("/ApplicationsOld/X.app"), "이름만 비슷한 다른 폴더")
        XCTAssertFalse(rel("/Library/X.app"))
    }

    func testDroppedEventsForceRescan() {
        let flags = FSEventStreamEventFlags(kFSEventStreamEventFlagMustScanSubDirs)
        XCTAssertTrue(AppFolderChange.isRelevant(path: "/Applications/A/B/C/D", flags: flags, roots: ["/Applications"]))
    }

    // MARK: 실제 감시 (임시 폴더)

    func testMonitorNotifiesOnlyWhenListChanges() throws {
        let fm = FileManager.default
        let root = fm.temporaryDirectory.appendingPathComponent("AppCatalogMonitorTests-\(UUID().uuidString)")
        try fm.createDirectory(at: root, withIntermediateDirectories: true)
        defer { try? fm.removeItem(at: root) }
        let folders = [AppCatalog.Folder(url: root, isSystem: false)]
        let scans = ScanCounter()
        let monitor = AppCatalogMonitor(folders: [root], debounce: AppCatalogDebounce(delay: 0.2, maxDelay: 1), latency: 0.05) {
            scans.increment()
            return AppCatalog.scan(folders: folders, extraSystemApps: [])
        }

        var received: [[String]] = []
        let first = expectation(description: "처음 목록")
        let added = expectation(description: "앱 추가")
        let removed = expectation(description: "앱 삭제")
        let observation = monitor.observe { apps in
            received.append(apps.map(\.name))
            switch received.count {
            case 1: first.fulfill()
            case 2: added.fulfill()
            case 3: removed.fulfill()
            default: break
            }
        }
        wait(for: [first], timeout: 5)
        XCTAssertEqual(received, [[]])

        // 설치: 번들 폴더가 먼저 생기고 내용이 뒤따라 들어온다.
        let app = root.appendingPathComponent("Utilities/New.app")
        try fm.createDirectory(at: app.appendingPathComponent("Contents"), withIntermediateDirectories: true)
        try PropertyListSerialization.data(fromPropertyList: ["CFBundleIdentifier": "test.new"], format: .xml, options: 0)
            .write(to: app.appendingPathComponent("Contents/Info.plist"))
        wait(for: [added], timeout: 5)
        XCTAssertEqual(received.last, ["New"])
        XCTAssertEqual(monitor.apps.first?.bundleIdentifier, "test.new")

        // 목록이 그대로면 다시 훑어도 알리지 않는다.
        let before = scans.value
        monitor.refresh()
        let settle = expectation(description: "다시 훑기")
        DispatchQueue.main.asyncAfter(deadline: .now() + 1) { settle.fulfill() }
        wait(for: [settle], timeout: 3)
        XCTAssertGreaterThan(scans.value, before)
        XCTAssertEqual(received.count, 2)

        try fm.removeItem(at: app)
        wait(for: [removed], timeout: 5)
        XCTAssertEqual(received.last, [])
        observation.cancel()
    }
}

private final class ScanCounter: @unchecked Sendable {
    private let lock = NSLock()
    private var count = 0
    var value: Int { lock.lock(); defer { lock.unlock() }; return count }
    func increment() { lock.lock(); count += 1; lock.unlock() }
}
