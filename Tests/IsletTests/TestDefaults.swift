import Foundation
import XCTest

/// 테스트용 임시 UserDefaults suite.
///
/// 일반 이름(`UserDefaults(suiteName: "x")`)으로 만들면 ~/Library/Preferences/x.plist 가 생기고,
/// removePersistentDomain 뒤 파일을 지워도 cfprefsd 가 비동기로 빈 plist 를 다시 써서 테스트마다 쌓인다.
/// 그래서 suite 이름을 이번 실행 전용 임시 디렉터리 안의 절대 경로로 준다. cfprefsd 는 그 경로에 plist 를
/// 쓰므로 ~/Library/Preferences 에는 아무것도 남지 않고, 테스트 번들이 끝나면 디렉터리째 지운다
/// (디렉터리가 없으면 늦게 오는 쓰기도 실패한다).
///
/// 테스트에서 임시 suite 는 반드시 여기서 만든다: XCTestCase 안에서는 `makeTestDefaults()`,
/// 그 밖(예: swift-testing 의 @Test)에서는 `TestDefaults.make` + `defer { TestDefaults.remove(suite) }`.
enum TestDefaults {
    /// 이번 테스트 실행의 suite 들이 들어가는 디렉터리. 처음 쓸 때 만들고 번들 종료 때 지운다.
    static let directory: URL = {
        let dir = FileManager.default.temporaryDirectory
            .appendingPathComponent("IsletTests.defaults.\(UUID().uuidString)", isDirectory: true)
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        XCTestObservationCenter.shared.addTestObserver(DirectoryCleaner())
        return dir
    }()

    /// 새 suite (절대 경로) 와 UserDefaults. 지우는 일은 호출한 쪽 책임.
    static func make(_ label: String) -> (defaults: UserDefaults, suite: String) {
        let suite = directory.appendingPathComponent("\(label).\(UUID().uuidString)").path
        guard let defaults = UserDefaults(suiteName: suite) else { fatalError("UserDefaults(suiteName: \(suite)) 실패") }
        return (defaults, suite)
    }

    /// suite 의 값을 비우고 plist 파일을 지운다.
    /// 경로가 아닌 이름이 들어와도 ~/Library/Preferences/<suite>.plist 까지 지운다.
    static func remove(_ suite: String) {
        UserDefaults(suiteName: suite)?.removePersistentDomain(forName: suite)
        CFPreferencesAppSynchronize(suite as CFString)
        let file = suite.hasPrefix("/")
            ? URL(fileURLWithPath: suite + ".plist")
            : FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent("Library/Preferences/\(suite).plist")
        try? FileManager.default.removeItem(at: file)
    }

    /// 테스트 번들이 끝나면 임시 디렉터리를 통째로 지운다.
    private final class DirectoryCleaner: NSObject, XCTestObservation {
        func testBundleDidFinish(_ testBundle: Bundle) {
            try? FileManager.default.removeItem(at: TestDefaults.directory)
        }
    }
}

extension XCTestCase {
    /// 이 테스트가 끝날 때(tearDown 뒤) 값과 plist 파일까지 자동으로 지워지는 임시 UserDefaults.
    /// setUp 에서 불러도 되고, 테스트 본문에서 불러도 된다.
    func makeTestDefaults(_ label: String? = nil) -> UserDefaults {
        let made = TestDefaults.make(label ?? String(describing: type(of: self)))
        let suite = made.suite
        addTeardownBlock { TestDefaults.remove(suite) }
        return made.defaults
    }
}
