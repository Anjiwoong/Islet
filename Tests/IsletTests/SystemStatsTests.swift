import XCTest
@testable import IsletCore
@testable import Island

@MainActor
final class SystemStatsTests: XCTestCase {
    func testCPUUsageFromTicks() {
        var a = host_cpu_load_info(), b = host_cpu_load_info()
        a.cpu_ticks = (100, 50, 800, 50)
        b.cpu_ticks = (130, 60, 850, 60) // +30 user, +10 sys, +50 idle, +10 nice → 50/100
        XCTAssertEqual(SystemStatsMonitor.cpuUsage(from: a, to: b), 0.5, accuracy: 0.0001)
        XCTAssertEqual(SystemStatsMonitor.cpuUsage(from: a, to: a), 0)
    }

    func testRateAndFormatting() {
        XCTAssertEqual(SystemStatsMonitor.rate(from: 1000, to: 3000, seconds: 2), 1000)
        XCTAssertEqual(SystemStatsMonitor.rate(from: 3000, to: 1000, seconds: 2), 0) // 카운터 리셋
        XCTAssertEqual(SystemStatsMonitor.formatRate(512), "512 B/s")
        XCTAssertEqual(SystemStatsMonitor.formatRate(1_250_000), "1.2 MB/s")
        XCTAssertEqual(SystemStatsMonitor.formatBytes(245_000_000_000), "245 GB")
    }

    func testSamplesOnlyWhileWatched() {
        let monitor = SystemStatsMonitor()
        XCTAssertFalse(monitor.isSampling)
        monitor.retain()
        monitor.retain()
        XCTAssertTrue(monitor.isSampling)
        XCTAssertGreaterThan(monitor.current.memoryTotal, 0)
        XCTAssertGreaterThan(monitor.current.diskTotal, 0)
        monitor.release()
        XCTAssertTrue(monitor.isSampling) // 아직 하나가 보고 있음
        monitor.release()
        XCTAssertFalse(monitor.isSampling)
        monitor.release() // 넘쳐도 음수가 되지 않는다
        XCTAssertEqual(monitor.watchers, 0)
    }

    func testHistoryIsCapped() {
        var list: [Double] = []
        for i in 0..<100 { SystemStatsMonitor.push(&list, Double(i)) }
        XCTAssertEqual(list.count, SystemStatsMonitor.historyLength)
        XCTAssertEqual(list.last, 99)
    }

    func testSystemTileAndTabDefaultOff() {
        let store = QuickLayoutStore(defaults: UserDefaults(suiteName: "islet.test.sys.\(UUID().uuidString)")!)
        XCTAssertFalse(store.values.notchTiles.isEnabled(.systemStatus))
        XCTAssertFalse(store.values.panelTiles.isEnabled(.systemStatus))
        XCTAssertFalse(store.values.islandTabs.isEnabled(.system))
        XCTAssertTrue(QuickTile.notchCandidates.contains(.systemStatus))
        XCTAssertTrue(QuickTile.panelCandidates.contains(.systemStatus))
        // 도구 탭 타일로 열면 버튼을 켜 두지 않았어도 그 동안은 보인다.
        let geometry = IslandGeometry(screenFrame: CGRect(x: 0, y: 0, width: 1512, height: 982), notch: CGSize(width: 185, height: 32),
                                      menuBarHeight: 32, placement: .overMenuBar)
        let model = IslandViewModel(geometry: geometry, nowPlaying: NowPlayingCenter(),
                                    shelf: ShelfStore(directory: FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)),
                                    layout: store)
        XCTAssertFalse(model.tabs.contains(.system))
        model.tab = .system
        XCTAssertEqual(model.visibleTab, .system)
        model.tab = .tools
        XCTAssertFalse(model.tabs.contains(.system))
    }
}
