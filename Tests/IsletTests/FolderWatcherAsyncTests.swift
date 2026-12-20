import XCTest
@testable import Island

final class FolderWatcherAsyncTests: XCTestCase {
    @MainActor func testInitialSnapshotAndNewFileDelivery() async throws {
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: folder) }
        try Data().write(to: folder.appendingPathComponent("existing"))
        let watcher = FolderWatcher(debounce: 0.01, label: "시험")
        defer { watcher.stop() }
        let ready = expectation(description: "감시 준비")
        watcher.onStateChange = { ready.fulfill() }
        watcher.watch(folder)
        await fulfillment(of: [ready], timeout: 3)
        let changed = expectation(description: "새 파일")
        watcher.onNewNames = { names in
            XCTAssertEqual(names, ["new"])
            changed.fulfill()
        }
        try Data().write(to: folder.appendingPathComponent("new"))
        await fulfillment(of: [changed], timeout: 3)
    }
    @MainActor func testStopInvalidatesPendingInitialization() async throws {
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: folder) }
        let watcher = FolderWatcher(debounce: 0.01, label: "시험")
        let state = expectation(description: "취소 뒤 콜백 없음")
        state.isInverted = true
        watcher.onStateChange = { state.fulfill() }
        watcher.watch(folder)
        watcher.stop()
        await fulfillment(of: [state], timeout: 0.1)
        XCTAssertFalse(watcher.isWatching)
        XCTAssertNil(watcher.folder)
    }
}
