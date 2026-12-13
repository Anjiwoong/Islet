import XCTest
@testable import IsletCore
@testable import Island

final class NowPlayingParserTests: XCTestCase {
    func testFullThenDiffUpdatesAndNullRemoval() throws {
        var parser = MediaRemoteStreamParser()
        let art = Data([0x89, 0x50, 0x4E, 0x47]).base64EncodedString()
        let full = #"{"type":"data","diff":false,"payload":{"title":"크레용 (Crayon)","artist":"G-DRAGON","album":"One of a Kind","durationMicros":195920000,"elapsedTimeMicros":25023000,"timestampEpochMicros":1796177342992842,"playing":true,"playbackRate":1,"bundleIdentifier":"com.spotify.client","artworkData":"\#(art)"}}"#
        let info = try XCTUnwrap(parser.consume(line: full))
        XCTAssertEqual(info.title, "크레용 (Crayon)")
        XCTAssertEqual(info.artist, "G-DRAGON")
        XCTAssertEqual(info.duration!, 195.92, accuracy: 0.001)
        XCTAssertEqual(info.elapsed!, 25.023, accuracy: 0.001)
        XCTAssertEqual(info.timestamp!.timeIntervalSince1970, 1796177342.992842, accuracy: 0.001)
        XCTAssertTrue(info.isPlaying)
        XCTAssertEqual(info.bundleIdentifier, "com.spotify.client")
        XCTAssertEqual(info.artworkData, Data([0x89, 0x50, 0x4E, 0x47]))

        // diff: 일시정지 + 앨범 삭제(null)
        let diff = #"{"type":"data","diff":true,"payload":{"playing":false,"album":null}}"#
        let paused = try XCTUnwrap(parser.consume(line: diff))
        XCTAssertFalse(paused.isPlaying)
        XCTAssertNil(paused.album)
        XCTAssertEqual(paused.title, "크레용 (Crayon)")

        // 빈 payload = 재생 중인 항목 없음
        XCTAssertNil(parser.consume(line: #"{"type":"data","diff":false,"payload":{}}"#))
        // 해석할 수 없는 줄은 상태를 바꾸지 않는다
        XCTAssertNil(parser.consume(line: "garbage"))
    }

    func testElapsedAdvancesOnlyWhilePlayingAndClampsToDuration() {
        let t0 = Date(timeIntervalSince1970: 1000)
        var info = NowPlayingInfo(title: "a", duration: 100, elapsed: 10, timestamp: t0, isPlaying: true)
        XCTAssertEqual(info.elapsed(at: t0.addingTimeInterval(5))!, 15, accuracy: 0.001)
        XCTAssertEqual(info.elapsed(at: t0.addingTimeInterval(500))!, 100, accuracy: 0.001)
        info.isPlaying = false
        XCTAssertEqual(info.elapsed(at: t0.addingTimeInterval(5))!, 10, accuracy: 0.001)
        info.isPlaying = true
        info.playbackRate = 2
        XCTAssertEqual(info.elapsed(at: t0.addingTimeInterval(5))!, 20, accuracy: 0.001)
    }

    func testFormatTimeAndTrackKey() {
        XCTAssertEqual(NowPlayingInfo.formatTime(65.9), "1:05")
        XCTAssertEqual(NowPlayingInfo.formatTime(3723), "1:02:03")
        let a = NowPlayingInfo(title: "x", artist: "y", isPlaying: true)
        var b = a; b.isPlaying = false; b.elapsed = 30
        XCTAssertEqual(a.trackKey, b.trackKey)
        b.title = "z"
        XCTAssertNotEqual(a.trackKey, b.trackKey)
    }

    func testCommandIDsMatchMediaRemote() {
        XCTAssertEqual(NowPlayingCommand.togglePlayPause.rawValue, 2)
        XCTAssertEqual(NowPlayingCommand.nextTrack.rawValue, 4)
        XCTAssertEqual(NowPlayingCommand.previousTrack.rawValue, 5)
    }
}

final class IslandGeometryTests: XCTestCase {
    // 14인치 MacBook Pro: 1512x982, 노치 약 185x32
    let notched = IslandGeometry(screenFrame: CGRect(x: 0, y: 0, width: 1512, height: 982),
                                 notch: CGSize(width: 185, height: 32), menuBarHeight: 32, placement: .belowMenuBar)

    func testNotchScreenAttachesToTopAndWrapsNotch() {
        XCTAssertTrue(notched.attachedToTop)
        let idle = notched.frame(for: .collapsed(hasActivity: false))
        XCTAssertEqual(idle.size, CGSize(width: 185, height: 32))
        XCTAssertEqual(idle.maxY, 982)
        XCTAssertEqual(idle.midX, 756, accuracy: 0.5)
        let active = notched.frame(for: .collapsed(hasActivity: true))
        // 보관 중·안 읽은 알림: 왼쪽 날개만 (바깥 여백 12 + 종·보관함 14 + 간격 4 + 개수 배지 22 + 안쪽 여백 4)
        XCTAssertEqual(IslandGeometry.activityWing, 56)
        XCTAssertEqual(active.width, 185 + 56)
        XCTAssertEqual(active.maxX, idle.maxX)          // 오른쪽은 노치 그대로
        XCTAssertEqual(active.minX, idle.minX - 56)
        let expanded = notched.frame(for: .expanded)
        XCTAssertEqual(expanded.maxY, 982)
        XCTAssertEqual(expanded.height, 118 + 32) // 노치 높이 윗줄 + 얕은 본문
    }

    /// 오래 떠 있는 접힌 모양(보관 중·안 읽은 알림)은 노치(가상 노치) 오른쪽 끝을 넘지 않는다.
    /// 노치 바로 오른쪽 메뉴바 아이콘을 가리지 않기 위해서다. 잠깐 뜨는 알림 날개는 그대로 양옆으로 넓어진다.
    func testCollapsedActivityNeverExtendsRightOfNotch() {
        let screens: [(CGRect, CGSize?, CGFloat)] = [
            (CGRect(x: 0, y: 0, width: 1512, height: 982), CGSize(width: 185, height: 32), 37),   // 14인치
            (CGRect(x: 0, y: 0, width: 1470, height: 956), CGSize(width: 179, height: 32), 37),   // 15인치 Air (노치 645.5...824.5)
            (CGRect(x: 0, y: 0, width: 1728, height: 1117), CGSize(width: 185, height: 32), 37),  // 16인치
            (CGRect(x: 1512, y: 0, width: 2560, height: 1440), nil, 25),                          // 오른쪽 외장 모니터
            (CGRect(x: -1920, y: 200, width: 1920, height: 1080), nil, 24),                       // 왼쪽 외장 모니터
        ]
        for (frame, notch, menuBar) in screens {
            let g = IslandGeometry(screenFrame: frame, notch: notch, menuBarHeight: menuBar, placement: .overMenuBar)
            let width = notch?.width ?? IslandGeometry.virtualNotchWidth
            let notchMaxX = frame.midX + width / 2
            let idle = g.frame(for: .collapsed(hasActivity: false))
            let active = g.frame(for: .collapsed(hasActivity: true))
            XCTAssertLessThanOrEqual(active.maxX, notchMaxX + 0.5, "\(frame)")   // 반올림 0.5 까지
            XCTAssertEqual(active.maxX, idle.maxX, "\(frame)")
            XCTAssertEqual(idle.minX - active.minX, 56, accuracy: 1, "\(frame)")  // 왼쪽 날개에 종·보관함 + 개수
            XCTAssertEqual(g.horizontalOffset(for: .collapsed(hasActivity: true)), -IslandGeometry.activityWing / 2)
            XCTAssertEqual(g.horizontalOffset(for: .collapsed(hasActivity: false)), 0)
            // 잠깐 뜨는 알림 날개는 오른쪽으로도 넓어진다 (그대로)
            XCTAssertGreaterThan(g.frame(for: .notification(left: 60, right: 200)).maxX, notchMaxX + 100)
        }
        // 15인치 Air 실제 값: 노치 646...825, 보관 중·안 읽은 알림 590...825
        let air = IslandGeometry(screenFrame: screens[1].0, notch: screens[1].1, menuBarHeight: 37, placement: .overMenuBar)
        XCTAssertEqual(air.frame(for: .collapsed(hasActivity: true)).minX, 590)
        XCTAssertEqual(air.frame(for: .collapsed(hasActivity: true)).maxX, 825)
        // 메뉴바 아래 알약은 메뉴바를 가리지 않으므로 그대로 가운데 정렬
        let pill = IslandGeometry(screenFrame: screens[3].0, notch: nil, menuBarHeight: 25, placement: .belowMenuBar)
        XCTAssertEqual(pill.horizontalOffset(for: .collapsed(hasActivity: true)), 0)
        XCTAssertEqual(pill.frame(for: .collapsed(hasActivity: true)).midX, screens[3].0.midX, accuracy: 0.5)
    }

    /// 재생 중이라는 것만으로는 접힌 노치가 넓어지지 않는다 (재생하지 않을 때와 같은 모양).
    /// 보관 중·안 읽은 알림의 상시 표시는 그대로 남는다.
    @MainActor
    func testPlayingAloneKeepsCollapsedNotchUnchanged() {
        let dir = FileManager.default.temporaryDirectory.appendingPathComponent("IslandPlaying.\(UUID().uuidString)")
        addTeardownBlock { try? FileManager.default.removeItem(at: dir) }
        let nowPlaying = NowPlayingCenter()
        let model = IslandViewModel(geometry: notched, nowPlaying: nowPlaying, shelf: ShelfStore(directory: dir))
        model.quiet = QuietMode(defaults: makeTestDefaults())
        XCTAssertFalse(model.hasCollapsedActivity)
        let idle = notched.frame(for: .collapsed(hasActivity: model.hasCollapsedActivity))
        nowPlaying.setPreview(NowPlayingInfo(title: "곡", artist: "가수", album: nil, duration: 200, elapsed: 10,
                                             timestamp: Date(), playbackRate: 1, isPlaying: true))
        XCTAssertEqual(model.music?.isPlaying, true)
        XCTAssertFalse(model.hasCollapsedActivity)
        XCTAssertEqual(notched.frame(for: .collapsed(hasActivity: model.hasCollapsedActivity)), idle)
        // 안 읽은 알림이 있으면 그 표시는 그대로 (왼쪽으로만)
        model.inbox.add(NotificationInbox.Item(appName: "메일", appBundleIdentifier: "com.example.mail",
                                               title: "제목", subtitle: nil, body: nil, bannerID: nil))
        XCTAssertTrue(model.hasCollapsedActivity)
        XCTAssertEqual(notched.frame(for: .collapsed(hasActivity: model.hasCollapsedActivity)).maxX, idle.maxX)
    }

    /// 곡이 바뀔 때 잠깐 뜨는 날개는 그대로 뜬다 (재생 중임을 알 수 있는 곳).
    @MainActor
    func testTrackChangeWingStillShows() {
        let event = IsletEvent(kind: .music, symbol: "music.note", title: "Midnight Harbor", detail: "Low Tide Club")
        let settings = IslandSettings(defaults: makeTestDefaults())
        XCTAssertTrue(IslandManager.accepts(event, settings: settings, quiet: false))
        guard case .notification(let left, let right) = IslandNotice.mode(for: event, geometry: notched) else {
            return XCTFail("곡 변경은 노치 양옆 날개로 떠야 한다")
        }
        let idle = notched.frame(for: .collapsed(hasActivity: false))
        let wing = notched.frame(for: .notification(left: left, right: right))
        XCTAssertLessThan(wing.minX, idle.minX)
        XCTAssertGreaterThan(wing.maxX, idle.maxX)
        XCTAssertEqual(event.duration ?? 2.2, 2.2)   // 따로 정하지 않으면 약 2.2초
    }

    func testExternalScreenBelowMenuBar() {
        // 오른쪽에 놓인 노치 없는 2560x1440 외장 모니터
        let g = IslandGeometry(screenFrame: CGRect(x: 1512, y: 0, width: 2560, height: 1440),
                               notch: nil, menuBarHeight: 25, placement: .belowMenuBar)
        XCTAssertFalse(g.attachedToTop)
        let f = g.frame(for: .collapsed(hasActivity: true))
        XCTAssertEqual(f.midX, 1512 + 1280, accuracy: 0.5)
        XCTAssertEqual(f.maxY, 1440 - 25 - 6)
        XCTAssertEqual(f.height, 28)
        XCTAssertEqual(g.frame(for: .expanded).maxY, f.maxY) // 펼쳐도 위쪽 가장자리는 그대로
        XCTAssertEqual(g.frame(for: .expanded).height, 118 + 28)
    }

    func testExternalScreenOverMenuBarLooksLikeNotch() {
        let g = IslandGeometry(screenFrame: CGRect(x: 0, y: 1080, width: 1920, height: 1080),
                               notch: nil, menuBarHeight: 30, placement: .overMenuBar)
        XCTAssertTrue(g.attachedToTop)
        let f = g.frame(for: .collapsed(hasActivity: false))
        XCTAssertEqual(f.maxY, 2160)                 // 화면 맨 위에 붙음
        XCTAssertEqual(f.height, 30)                 // 메뉴바 높이와 같음
        XCTAssertEqual(f.width, IslandGeometry.virtualNotchWidth)
        XCTAssertEqual(f.midX, 960, accuracy: 0.5)
        // 보관 중·안 읽은 알림: 왼쪽으로만 56 (메뉴바 높이와 상관없음)
        let active = g.frame(for: .collapsed(hasActivity: true))
        XCTAssertEqual(active.width, 190 + 56)
        XCTAssertEqual(active.maxX, f.maxX)
        // 펼쳐도 위에 붙은 채 아래로 자란다
        let e = g.frame(for: .expanded)
        XCTAssertEqual(e.maxY, 2160)
        XCTAssertEqual(e.height, 118 + 30)
        XCTAssertEqual(e.midX, 960, accuracy: 0.5)
        // 메뉴바 자동 숨김(0)이어도 최소 높이
        let hidden = IslandGeometry(screenFrame: g.screenFrame, notch: nil, menuBarHeight: 0, placement: .overMenuBar)
        XCTAssertEqual(hidden.collapsedHeight, 24)
    }

    func testNotchScreenIgnoresPlacementOption() {
        var g = notched
        g.placement = .overMenuBar
        XCTAssertEqual(g.frame(for: .expanded), notched.frame(for: .expanded))
    }
}

final class PowerEventTests: XCTestCase {
    func testChargerConnectAndDisconnect() {
        let battery = PowerState(onACPower: false, batteryPercent: 76, isCharging: false)
        let ac = PowerState(onACPower: true, batteryPercent: 76, isCharging: true)
        XCTAssertEqual(PowerEventDetector.events(from: battery, to: ac).map(\.title), ["충전 연결됨"])
        XCTAssertEqual(PowerEventDetector.events(from: ac, to: battery).map(\.title), ["전원 분리됨 — 배터리 사용 중"])
        XCTAssertTrue(PowerEventDetector.events(from: ac, to: ac).isEmpty)
    }

    func testLowBatteryFiresOncePerThreshold() {
        func s(_ p: Int, ac: Bool = false) -> PowerState { PowerState(onACPower: ac, batteryPercent: p, isCharging: ac) }
        XCTAssertEqual(PowerEventDetector.events(from: s(21), to: s(20)).map(\.title), ["배터리 부족"])
        XCTAssertTrue(PowerEventDetector.events(from: s(20), to: s(19)).isEmpty)
        XCTAssertEqual(PowerEventDetector.events(from: s(11), to: s(10)).first?.detail, "10% 남음 (10% 이하)")
        XCTAssertTrue(PowerEventDetector.events(from: s(21, ac: true), to: s(20, ac: true)).isEmpty) // 충전 중엔 경고 안 함
        let desktop = PowerState(onACPower: true, batteryPercent: nil, isCharging: false)
        XCTAssertTrue(PowerEventDetector.events(from: desktop, to: desktop).isEmpty)
    }
}

@MainActor
final class IslandSettingsTests: XCTestCase {
    func testPersistence() {
        let defaults = makeTestDefaults()
        let s = IslandSettings(defaults: defaults)
        XCTAssertFalse(s.isEnabled(screen: "A", hasNotch: false)) // 외장 모니터는 기본 끔
        XCTAssertTrue(s.isEnabled(screen: "N", hasNotch: true))   // 노치 화면은 기본 켬
        XCTAssertFalse(s.values.eventsOnMainScreenWithoutNotch)
        XCTAssertEqual(s.values.placement, .overMenuBar) // 기본: 노치처럼 맨 위
        XCTAssertTrue(s.values.hideInFullscreen)
        s.setEnabled(true, screen: "A", hasNotch: false)
        s.setEnabled(false, screen: "N", hasNotch: true)
        s.values.placement = .belowMenuBar
        s.setShows(false, .volume)
        let r = IslandSettings(defaults: defaults)
        XCTAssertTrue(r.isEnabled(screen: "A", hasNotch: false))
        XCTAssertFalse(r.isEnabled(screen: "N", hasNotch: true))
        XCTAssertFalse(r.isEnabled(screen: "B", hasNotch: false))
        // 기본값으로 되돌리면 기록이 지워진다
        r.setEnabled(false, screen: "A", hasNotch: false)
        XCTAssertNil(r.values.screenOverrides["A"])
        XCTAssertEqual(r.values.placement, .belowMenuBar)
        XCTAssertFalse(r.shows(.volume))
        XCTAssertTrue(r.shows(.bluetooth))
    }
}

final class IsletEventBusTests: XCTestCase {
    @MainActor
    func testPostDeliversEvent() {
        let expected = IsletEvent(kind: .inputSource, symbol: "keyboard", title: "2-Set Korean", detail: "Safari")
        let exp = expectation(forNotification: IsletEvents.notification, object: nil) { note in
            IsletEvents.event(from: note) == expected
        }
        IsletEvents.post(expected)
        wait(for: [exp], timeout: 1)
    }
}

/// 빌드된 어댑터가 있으면 실제로 perl 로 실행해 본다 (scripts/build-mediaremote-adapter.sh 이후).
final class MediaRemoteAdapterIntegrationTests: XCTestCase {
    func testAdapterGetRunsWithSystemPerl() throws {
        let root = URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
        let dir = root.appendingPathComponent("build.noindex/MediaRemoteAdapter")
        let script = dir.appendingPathComponent("mediaremote-adapter.pl")
        let framework = dir.appendingPathComponent("MediaRemoteAdapter.framework")
        try XCTSkipUnless(FileManager.default.fileExists(atPath: script.path), "어댑터가 빌드되지 않음")
        let p = Process()
        p.executableURL = URL(fileURLWithPath: "/usr/bin/perl")
        p.arguments = [script.path, framework.path, "get", "--micros", "--no-artwork"]
        let out = Pipe()
        p.standardOutput = out
        p.standardError = FileHandle.nullDevice
        try p.run()
        p.waitUntilExit()
        XCTAssertEqual(p.terminationStatus, 0)
        let text = String(data: out.fileHandleForReading.readDataToEndOfFile(), encoding: .utf8)!
            .trimmingCharacters(in: .whitespacesAndNewlines)
        // 재생 중인 항목이 없으면 "null", 있으면 title 이 있는 JSON
        if text != "null" {
            let dict = try XCTUnwrap(try JSONSerialization.jsonObject(with: Data(text.utf8)) as? [String: Any])
            XCTAssertNotNil(MediaRemoteStreamParser.info(from: dict))
        }
    }
}

final class IslandSettingsMigrationTests: XCTestCase {
    @MainActor
    func testOldSettingsWithoutVersionFallBackToNotchDefault() throws {
        let defaults = makeTestDefaults()
        // v1 형식(layoutVersion 없음, 메뉴바 아래)
        let old = #"{"disabledScreens":[],"placement":"belowMenuBar","hideInFullscreen":true,"expandOnHover":true,"showMusic":true,"mutedEvents":[]}"#
        defaults.set(Data(old.utf8), forKey: "island.settings")
        XCTAssertEqual(IslandSettings(defaults: defaults).values.placement, .overMenuBar)
    }
}

final class NotchShapeTests: XCTestCase {
    func testShapeTouchesTopEdgeFullWidthAndBottomIsInset() {
        let rect = CGRect(x: 0, y: 0, width: 200, height: 32)
        let path = NotchShape(flare: 6, bottomRadius: 10).path(in: rect)
        XCTAssertEqual(path.boundingRect.minY, 0, accuracy: 0.01)
        XCTAssertEqual(path.boundingRect.width, 200, accuracy: 0.01)
        XCTAssertTrue(path.contains(CGPoint(x: 100, y: 1)))     // 윗변 가운데
        XCTAssertTrue(path.contains(CGPoint(x: 100, y: 31)))    // 아랫변 가운데
        XCTAssertFalse(path.contains(CGPoint(x: 7, y: 31.5)))   // 아래 모서리는 둥글게 깎임
        XCTAssertFalse(path.contains(CGPoint(x: 2, y: 20)))     // 옆면은 flare 만큼 안쪽
    }
}

final class IslandScreenSelectionTests: XCTestCase {
    func testV2SettingsWithExternalScreensEnabledAreResetOnce() throws {
        let defaults = makeTestDefaults()
        // v2: 꺼 둔 화면 목록 방식 → 외장 모니터가 켜져 있던 상태
        let v2 = #"{"disabledScreens":[],"placement":"overMenuBar","layoutVersion":2,"hideInFullscreen":false,"expandOnHover":true,"showMusic":true,"mutedEvents":[]}"#
        defaults.set(Data(v2.utf8), forKey: "island.settings")
        let s = MainActor.assumeIsolated { IslandSettings(defaults: defaults) }
        MainActor.assumeIsolated {
            XCTAssertFalse(s.isEnabled(screen: "EXT", hasNotch: false))
            XCTAssertTrue(s.values.hideInFullscreen) // 기본값으로 초기화됨
            XCTAssertEqual(s.values.layoutVersion, 3)
        }
    }

    func testPlanShowsOnlyNotchScreenByDefault() {
        let screens: [IslandScreenPlan.Screen] = [.init(id: "QHD", hasNotch: false), .init(id: "BUILTIN", hasNotch: true), .init(id: "4K", hasNotch: false)]
        let plan = IslandScreenPlan.make(screens: screens, isEnabled: { $0.hasNotch }, eventsFallback: true)
        XCTAssertEqual(plan, IslandScreenPlan(screenIDs: ["BUILTIN"], eventsOnlyID: nil))
    }

    func testClamshellWithoutNotchShowsNothingUnlessFallbackOn() {
        let screens: [IslandScreenPlan.Screen] = [.init(id: "QHD", hasNotch: false), .init(id: "4K", hasNotch: false)]
        XCTAssertEqual(IslandScreenPlan.make(screens: screens, isEnabled: { $0.hasNotch }, eventsFallback: false),
                       IslandScreenPlan(screenIDs: [], eventsOnlyID: nil))
        // 옵션을 켜면 주 모니터(첫 화면)에 이벤트 전용
        XCTAssertEqual(IslandScreenPlan.make(screens: screens, isEnabled: { $0.hasNotch }, eventsFallback: true),
                       IslandScreenPlan(screenIDs: ["QHD"], eventsOnlyID: "QHD"))
        // 사용자가 외장 모니터를 직접 켰으면 그대로 표시 (이벤트 전용 아님)
        XCTAssertEqual(IslandScreenPlan.make(screens: screens, isEnabled: { $0.id == "4K" }, eventsFallback: true),
                       IslandScreenPlan(screenIDs: ["4K"], eventsOnlyID: nil))
    }
}

final class IslandTabTests: XCTestCase {
    func testPreferredTabFollowsPlayback() {
        XCTAssertEqual(IslandTab.preferred(isPlaying: true), .music)
        XCTAssertEqual(IslandTab.preferred(isPlaying: false), .tools)
    }
}

@MainActor
final class IslandNotificationTests: XCTestCase {
    func testNotificationUsesAsymmetricWingsAtNotchHeight() {
        let g = IslandGeometry(screenFrame: CGRect(x: 0, y: 0, width: 1512, height: 982),
                               notch: CGSize(width: 185, height: 32), menuBarHeight: 32, placement: .overMenuBar)
        let f = g.frame(for: .notification(left: 60, right: 200))
        XCTAssertEqual(f.height, 32, "높이는 노치 높이 그대로")
        XCTAssertEqual(f.width, 185 + 60 + 200, "좌우 각자 내용대로")
        // 노치(화면 가운데)는 제자리: 노치 왼쪽 끝 = 가운데 - 92.5, 그 왼쪽으로 60
        XCTAssertEqual(f.minX, 756 - 92.5 - 60, accuracy: 0.6)
        XCTAssertEqual(f.maxX, 756 + 92.5 + 200, accuracy: 0.6)
        XCTAssertEqual(g.horizontalOffset(for: .notification(left: 60, right: 200)), 70)
        // 최대 폭을 넘으면 범위 안으로 (오른쪽 본문은 말줄임)
        XCTAssertEqual(g.frame(for: .notification(left: 999, right: 999)).width,
                       185 + IslandGeometry.leftWingRange.upperBound + IslandGeometry.rightWingRange.upperBound)
    }

    func testNoticePartsSplitLeftLabelAndRightValue() {
        let volume = IslandNotice.parts(for: IsletEvent(kind: .volume, symbol: "speaker", title: "볼륨 62%", progress: 0.62))
        XCTAssertEqual(volume, .init(left: "볼륨", right: nil, progress: 0.62))
        let power = IslandNotice.parts(for: IsletEvent(kind: .power, symbol: "bolt", title: "전원 분리됨 — 배터리 사용 중", detail: "80%", progress: 0.8))
        XCTAssertEqual(power.left, "전원 분리됨")
        let message = IslandNotice.parts(for: IsletEvent(kind: .appNotification, symbol: "app", title: "김민지", detail: "오늘 저녁 7시"))
        XCTAssertEqual(message, .init(left: "김민지", right: "오늘 저녁 7시", progress: nil))
        let plain = IslandNotice.parts(for: IsletEvent(kind: .general, symbol: "x", title: "테스트"))
        XCTAssertEqual(plain, .init(left: nil, right: "테스트", progress: nil))
    }

    func testBannerParsing() {
        // macOS 27 카카오톡 배너 (미리보기 숨김): title·body 식별자, 설명에 앱 이름
        let kakao = NotificationMirror.makeBanner(identifier: "B999", summary: "카카오톡 새로운 메시지가 있습니다.",
                                                  texts: [("title", "카카오톡"), ("body", "1개의 알림")])
        XCTAssertEqual(kakao?.id, "B999")
        XCTAssertEqual(kakao?.title, "카카오톡")
        XCTAssertEqual(kakao?.body, "1개의 알림")
        // 머리글(header)·부제목이 있는 형식
        let slack = NotificationMirror.makeBanner(identifier: nil, summary: nil,
                                                  texts: [("header", "Slack"), ("title", "김철수"), ("subtitle", "#general"), ("body", "회의 5분 뒤")])
        XCTAssertEqual(slack?.appName, "Slack")
        XCTAssertEqual(slack?.subtitle, "#general")
        XCTAssertFalse(slack?.id.isEmpty ?? true, "식별자가 없으면 내용으로 키를 만든다")
        XCTAssertNil(NotificationMirror.makeBanner(identifier: "x", summary: nil, texts: []))
    }

    func testSourceResolver() {
        let apps = [NotificationSourceResolver.App(name: "카카오톡", bundleIdentifier: "com.kakao.KakaoTalkMac"),
                    NotificationSourceResolver.App(name: "Slack", bundleIdentifier: "com.tinyspeck.slackmacgap"),
                    NotificationSourceResolver.App(name: "메시지", bundleIdentifier: "com.apple.MobileSMS")]
        XCTAssertEqual(NotificationSourceResolver.resolve(header: nil, summary: "카카오톡 새로운 메시지가 있습니다.", title: "카카오톡", among: apps)?.bundleIdentifier,
                       "com.kakao.KakaoTalkMac")
        XCTAssertEqual(NotificationSourceResolver.resolve(header: "slack", summary: nil, title: "김철수", among: apps)?.bundleIdentifier,
                       "com.tinyspeck.slackmacgap")
        XCTAssertNil(NotificationSourceResolver.resolve(header: nil, summary: "알 수 없음", title: "홍길동", among: apps))
    }

    func testOldIslandSettingsKeepValuesWhenNewFieldsAdded() throws {
        // 새 필드(다른 앱 알림)가 없던 예전 저장값: 화면별 설정이 초기화되면 안 된다.
        let old = #"{"screenOverrides":{"ABC":true},"placement":"belowMenuBar","eventsOnMainScreenWithoutNotch":true,"layoutVersion":3,"hideInFullscreen":false,"expandOnHover":true,"showMusic":true,"mutedEvents":["volume"]}"#
        let defaults = makeTestDefaults()
        defaults.set(Data(old.utf8), forKey: "island.settings")
        let settings = IslandSettings(defaults: defaults)
        XCTAssertEqual(settings.values.screenOverrides, ["ABC": true])
        XCTAssertEqual(settings.values.placement, .belowMenuBar)
        XCTAssertFalse(settings.values.hideInFullscreen)
        XCTAssertEqual(settings.values.mutedEvents, [.volume])
        XCTAssertTrue(settings.values.showAppNotifications)
        XCTAssertFalse(settings.values.hideSystemBanners)
    }

    func testInboxKeepsNewestFirstAndCaps() {
        let inbox = NotificationInbox(retention: .init(maxCount: 30, maxAge: 86_400))
        for i in 0..<35 {
            inbox.add(.init(appName: "A", appBundleIdentifier: nil, title: "\(i)", subtitle: nil, body: nil))
        }
        XCTAssertEqual(inbox.items.count, 30)
        XCTAssertEqual(inbox.items.first?.title, "34")
        XCTAssertTrue(inbox.hasRecentArrival())
        XCTAssertEqual(IslandTab.preferred(isPlaying: true, recentAlert: true), .alerts)
    }
}

final class BannerPlacementTests: XCTestCase {
    private let screens = [CGRect(x: 0, y: 0, width: 1512, height: 982), CGRect(x: 1512, y: -200, width: 2560, height: 1440)]
    private let size = CGSize(width: 380, height: 120)

    func testOnScreenOriginIsKept() {
        let read = CGPoint(x: 1120, y: 38)
        XCTAssertTrue(BannerPlacement.isOnScreen(origin: read, size: size, screens: screens))
        XCTAssertEqual(BannerPlacement.originalOrigin(read: read, size: size, saved: CGPoint(x: 5, y: 5), screens: screens), read)
    }

    func testHiddenOriginUsesSavedPosition() {
        // 지난번에 숨긴 채 죽어서 y = -30000 에 남아 있으면, 저장해 둔 원래 위치를 쓴다.
        let read = CGPoint(x: 1120, y: BannerPlacement.hiddenY)
        XCTAssertFalse(BannerPlacement.isOnScreen(origin: read, size: size, screens: screens))
        let saved = CGPoint(x: 1100, y: 30)
        XCTAssertEqual(BannerPlacement.originalOrigin(read: read, size: size, saved: saved, screens: screens), saved)
    }

    func testHiddenOriginWithoutSavedFallsBackToPrimaryTopRight() {
        let read = CGPoint(x: 1120, y: BannerPlacement.hiddenY)
        XCTAssertEqual(BannerPlacement.originalOrigin(read: read, size: size, saved: nil, screens: screens), CGPoint(x: 1512 - 380, y: 0))
        // 저장된 위치도 화면 밖(예: 그 모니터를 뺐음)이면 기본 위치.
        let gone = CGPoint(x: 9000, y: 40)
        XCTAssertEqual(BannerPlacement.originalOrigin(read: read, size: size, saved: gone, screens: screens), CGPoint(x: 1132, y: 0))
    }

    func testOnlyIsletHiddenPositionIsRecovered() {
        XCTAssertTrue(BannerPlacement.isHiddenByIslet(CGPoint(x: 1132, y: -30_000)))
        XCTAssertFalse(BannerPlacement.isHiddenByIslet(CGPoint(x: 1132, y: -12_000)))
        XCTAssertFalse(BannerPlacement.isHiddenByIslet(CGPoint(x: 1132, y: 24)))
    }

    func testSecondScreenCountsAsOnScreen() {
        XCTAssertTrue(BannerPlacement.isOnScreen(origin: CGPoint(x: 3000, y: -150), size: size, screens: screens))
    }

    func testOriginStoreRoundTrip() {
        let defaults = makeTestDefaults()
        let store = HiddenBannerOriginStore(defaults: defaults)
        XCTAssertNil(store.load())
        store.save(CGPoint(x: 1132.5, y: 24))
        XCTAssertEqual(HiddenBannerOriginStore(defaults: defaults).load(), CGPoint(x: 1132.5, y: 24))
        store.clear()
        XCTAssertNil(store.load())
    }
}

final class SystemBannerPolicyTests: XCTestCase {
    typealias S = SystemBannerPolicy.IslandState
    private let collapsed = S(isExpanded: false, hiddenForFullscreen: false)
    private let expanded = S(isExpanded: true, hiddenForFullscreen: false)
    private let fullscreen = S(isExpanded: false, hiddenForFullscreen: true)

    func testIslandCanShowOnlyWhenSomeWindowIsCollapsedAndVisible() {
        XCTAssertTrue(SystemBannerPolicy.islandCanShow(kindEnabled: true, islands: [collapsed]))
        XCTAssertTrue(SystemBannerPolicy.islandCanShow(kindEnabled: true, islands: [fullscreen, collapsed]))
        // 전체 화면이라 숨김
        XCTAssertFalse(SystemBannerPolicy.islandCanShow(kindEnabled: true, islands: [fullscreen]))
        // 펼쳐 둔 상태
        XCTAssertFalse(SystemBannerPolicy.islandCanShow(kindEnabled: true, islands: [expanded]))
        XCTAssertFalse(SystemBannerPolicy.islandCanShow(kindEnabled: true, islands: [expanded, fullscreen]))
        // 아일랜드 창이 하나도 없음 (외장 모니터만, 이벤트 대체 표시 꺼짐)
        XCTAssertFalse(SystemBannerPolicy.islandCanShow(kindEnabled: true, islands: []))
        // 알림 이벤트 표시를 꺼 둠
        XCTAssertFalse(SystemBannerPolicy.islandCanShow(kindEnabled: false, islands: [collapsed]))
    }

    func testHideOnlyWhenIslandShowedIt() {
        XCTAssertTrue(SystemBannerPolicy.shouldHide(showAppNotifications: true, hideSystemBanners: true, shownByIsland: true))
        XCTAssertFalse(SystemBannerPolicy.shouldHide(showAppNotifications: true, hideSystemBanners: true, shownByIsland: false))
        XCTAssertFalse(SystemBannerPolicy.shouldHide(showAppNotifications: true, hideSystemBanners: false, shownByIsland: true))
        XCTAssertFalse(SystemBannerPolicy.shouldHide(showAppNotifications: false, hideSystemBanners: true, shownByIsland: true))
    }
}

final class IdlePollingTests: XCTestCase {
    typealias H = IslandHover.State

    func testHoverActions() {
        XCTAssertEqual(IslandHover.action(for: H(inside: true, isExpanded: false)), .expand)
        XCTAssertEqual(IslandHover.action(for: H(inside: true, isExpanded: false), expandOnHover: false), .none)
        XCTAssertEqual(IslandHover.action(for: H(inside: false, isExpanded: true)), .collapse)
        XCTAssertEqual(IslandHover.action(for: H(inside: false, isExpanded: false)), .none)
    }

    func testHoverTrackingStopsWhenNothingIsHappening() {
        let idle = H(inside: false, isExpanded: false)
        XCTAssertFalse(IslandHover.needsTracking([idle, idle], pendingWork: false))
        XCTAssertTrue(IslandHover.needsTracking([idle], pendingWork: true))
        XCTAssertTrue(IslandHover.needsTracking([idle, H(inside: true, isExpanded: false)], pendingWork: false))
        // 올림 펼치기를 끄면 접힌 노치에 올려 둔 것만으로는 위치를 따라가지 않는다.
        XCTAssertFalse(IslandHover.needsTracking([H(inside: true, isExpanded: false)], pendingWork: false, expandOnHover: false))
        // 펼쳐 둔 동안은 (클릭으로 펼쳤어도) 커서가 나가는지 본다.
        XCTAssertTrue(IslandHover.needsTracking([H(inside: false, isExpanded: true)], pendingWork: false, expandOnHover: false))
    }

    func testBrightnessKeyDetection() {
        let up = (BrightnessKey.brightnessUp << 16) | (0x0A << 8)
        let downKeyUp = (BrightnessKey.brightnessDown << 16) | (0x0B << 8)
        let volumeUp = (0 << 16) | (0x0A << 8)
        XCTAssertTrue(BrightnessKey.isBrightnessKey(subtype: 8, data1: up))
        XCTAssertTrue(BrightnessKey.isBrightnessKey(subtype: 8, data1: (BrightnessKey.brightnessDown << 16) | (0x0A << 8)))
        XCTAssertFalse(BrightnessKey.isBrightnessKey(subtype: 8, data1: downKeyUp)) // 뗄 때는 무시
        XCTAssertFalse(BrightnessKey.isBrightnessKey(subtype: 8, data1: volumeUp))
        XCTAssertFalse(BrightnessKey.isBrightnessKey(subtype: 7, data1: up))
        // 평소 확인은 자동 밝기의 미세 조정(예전 문턱 0.004)을 무시할 만큼 크다.
        XCTAssertGreaterThan(BrightnessKey.idleThreshold, 0.03)
        XCTAssertLessThan(BrightnessKey.idleThreshold, 1.0 / 16) // 밝기 키 한 단계는 잡는다
    }

    func testSystemActivityState() {
        var s = SystemActivityState()
        XCTAssertTrue(s.isActive)
        s.apply(.screensDidSleep); XCTAssertFalse(s.isActive)
        s.apply(.locked); s.apply(.screensDidWake); XCTAssertFalse(s.isActive) // 화면은 켰지만 아직 잠김
        s.apply(.unlocked); XCTAssertTrue(s.isActive)
        s.apply(.willSleep); s.apply(.screensDidSleep); XCTAssertFalse(s.isActive)
        s.apply(.didWake); XCTAssertTrue(s.isActive)
        s.apply(.sessionResigned); XCTAssertFalse(s.isActive)
        s.apply(.sessionBecameActive); XCTAssertTrue(s.isActive)
    }
}

final class IslandSpacesTests: XCTestCase {
    func testWindowBelongsToOneSpaceSoItSlidesAwayDuringSpaceSwitch() {
        let behavior = IslandSpaces.collectionBehavior
        // 모든 Space 에 붙으면 전환 애니메이션 동안 제자리에 남는다.
        XCTAssertFalse(behavior.contains(.canJoinAllSpaces))
        XCTAssertTrue(behavior.contains(.moveToActiveSpace))
        XCTAssertTrue(behavior.contains(.fullScreenAuxiliary))
        XCTAssertTrue(behavior.contains(.stationary))
        XCTAssertTrue(behavior.contains(.ignoresCycle))
    }

    func testShouldShow() {
        XCTAssertTrue(IslandSpaces.shouldShow(hiddenForFullscreen: false, eventsOnly: false, isNotification: false))
        XCTAssertFalse(IslandSpaces.shouldShow(hiddenForFullscreen: true, eventsOnly: false, isNotification: true))
        XCTAssertFalse(IslandSpaces.shouldShow(hiddenForFullscreen: false, eventsOnly: true, isNotification: false))
        XCTAssertTrue(IslandSpaces.shouldShow(hiddenForFullscreen: false, eventsOnly: true, isNotification: true))
    }

    func testPresentationAfterSpaceChange() {
        // 새 Space 로 넘어간 뒤 이전 Space 에 남은 창은 데려온다.
        XCTAssertEqual(IslandSpaces.presentation(shouldShow: true, isVisible: true, isOnActiveSpace: false), .bringToActiveSpace)
        // 넘기다 취소했거나 Space 가 그대로면 그대로 둔다.
        XCTAssertEqual(IslandSpaces.presentation(shouldShow: true, isVisible: true, isOnActiveSpace: true), .show)
        // 숨겨 둔 창(전체 화면에서 돌아옴·이벤트 전용)은 바로 띄운다.
        XCTAssertEqual(IslandSpaces.presentation(shouldShow: true, isVisible: false, isOnActiveSpace: false), .show)
        // 전체 화면 Space 로 넘어가면 숨긴다.
        XCTAssertEqual(IslandSpaces.presentation(shouldShow: false, isVisible: true, isOnActiveSpace: false), .hide)
        XCTAssertEqual(IslandSpaces.presentation(shouldShow: false, isVisible: true, isOnActiveSpace: true), .hide)
    }

    func testPresentationWhileSwitchingSpaces() {
        // 넘기기 시작: 보이던 창은 짧게 사라지고, 이미 숨은 창은 그대로 숨김.
        XCTAssertEqual(IslandSpaces.presentation(shouldShow: true, switchingSpaces: true, isVisible: true, isOnActiveSpace: true), .fadeOut)
        XCTAssertEqual(IslandSpaces.presentation(shouldShow: true, switchingSpaces: true, isVisible: false, isOnActiveSpace: false), .hide)
        // 넘기기 끝: 새 Space 에 페이드인, 새 Space 가 전체 화면이면 숨김.
        XCTAssertEqual(IslandSpaces.presentation(shouldShow: true, fadeIn: true, isVisible: false, isOnActiveSpace: false), .bringToActiveSpace)
        XCTAssertEqual(IslandSpaces.presentation(shouldShow: false, fadeIn: true, isVisible: false, isOnActiveSpace: false), .hide)
        XCTAssertLessThanOrEqual(IslandSpaces.fadeOutDuration, 0.1)
    }
}

final class SpaceSwitchTests: XCTestCase {
    typealias Tracker = SpaceSwitch.Tracker

    private func swipe(_ phase: SpaceSwitch.GesturePhase, horizontal: Bool = true) -> SpaceSwitch.Signal {
        .gesture(phase, horizontal: horizontal)
    }

    func testGestureEventClassification() {
        XCTAssertEqual(SpaceSwitch.gestureSignal(eventType: 30, hidType: 23, motion: 1, phase: 1), swipe(.began))
        XCTAssertEqual(SpaceSwitch.gestureSignal(eventType: 30, hidType: 23, motion: 1, phase: 2), swipe(.changed))
        XCTAssertEqual(SpaceSwitch.gestureSignal(eventType: 29, hidType: 23, motion: 1, phase: 4), swipe(.ended))
        XCTAssertEqual(SpaceSwitch.gestureSignal(eventType: 30, hidType: 23, motion: 1, phase: 8), swipe(.cancelled))
        // 위아래(Mission Control·앱 Exposé) 스와이프.
        XCTAssertEqual(SpaceSwitch.gestureSignal(eventType: 30, hidType: 23, motion: 2, phase: 1), swipe(.began, horizontal: false))
        // Space 스와이프가 아닌 제스처(확대·회전·스크롤 등)와 알 수 없는 단계.
        XCTAssertNil(SpaceSwitch.gestureSignal(eventType: 29, hidType: 0, motion: 0, phase: 0))
        XCTAssertNil(SpaceSwitch.gestureSignal(eventType: 29, hidType: 8, motion: 1, phase: 1))
        XCTAssertNil(SpaceSwitch.gestureSignal(eventType: 30, hidType: 23, motion: 1, phase: 0))
        XCTAssertNil(SpaceSwitch.gestureSignal(eventType: 10, hidType: 23, motion: 1, phase: 1))
    }

    func testSwipeHidesAtStartAndShowsWhenSpaceChanges() {
        var t = Tracker()
        t.handle(swipe(.began), now: 0)
        XCTAssertTrue(t.isHidden)
        t.handle(swipe(.changed), now: 0.2)
        XCTAssertEqual(t.deadline, 0.2 + Tracker.swipeTimeout)
        t.handle(swipe(.ended), now: 0.4)
        XCTAssertTrue(t.isHidden)
        XCTAssertEqual(t.mode, .settling)
        t.handle(.spaceChanged, now: 0.7)
        XCTAssertFalse(t.isHidden)
        XCTAssertNil(t.deadline)
    }

    func testCancelledSwipeShowsAtGestureEnd() {
        var t = Tracker()
        t.handle(swipe(.began), now: 0)
        t.handle(swipe(.cancelled), now: 0.3)
        XCTAssertFalse(t.isHidden)
    }

    func testSwipeWithoutSpaceChangeShowsAfterSettle() {
        // 끝 Space 에서 튕기는 등 Space 가 바뀌지 않음.
        var t = Tracker()
        t.handle(swipe(.began), now: 0)
        t.handle(swipe(.ended), now: 0.5)
        XCTAssertFalse(t.expire(now: 0.5 + Tracker.settleTimeout - 0.1))
        XCTAssertTrue(t.isHidden)
        XCTAssertTrue(t.expire(now: 0.5 + Tracker.settleTimeout))
        XCTAssertFalse(t.isHidden)
    }

    func testSpaceChangeDuringSwipeShowsOnLift() {
        var t = Tracker()
        t.handle(swipe(.began), now: 0)
        t.handle(.spaceChanged, now: 0.3)
        XCTAssertTrue(t.isHidden, "손가락이 아직 트랙패드 위면 계속 숨김")
        t.handle(swipe(.ended), now: 0.4)
        XCTAssertFalse(t.isHidden)
    }

    func testLostEndSignalTimesOut() {
        var t = Tracker()
        t.handle(swipe(.began), now: 0)
        t.handle(swipe(.changed), now: 1)
        XCTAssertFalse(t.expire(now: 2))
        XCTAssertTrue(t.expire(now: 1 + Tracker.swipeTimeout))
        XCTAssertFalse(t.isHidden)
        XCTAssertFalse(t.expire(now: 10), "이미 보이면 다시 바꾸지 않음")
    }

    func testVerticalSwipeAndStrayPhasesAreIgnored() {
        var t = Tracker()
        t.handle(swipe(.began, horizontal: false), now: 0)
        XCTAssertFalse(t.isHidden)
        t.handle(swipe(.ended), now: 0.1)
        t.handle(swipe(.cancelled), now: 0.2)
        t.handle(.spaceChanged, now: 0.3)
        XCTAssertFalse(t.isHidden)
        XCTAssertNil(t.deadline)
    }

    func testMissedBeganStillHides() {
        var t = Tracker()
        t.handle(swipe(.changed), now: 0)
        XCTAssertTrue(t.isHidden)
    }

    func testShortcutHidesUntilSpaceChangeOrTimeout() {
        var t = Tracker()
        t.handle(.shortcut, now: 0)
        XCTAssertTrue(t.isHidden)
        t.handle(.spaceChanged, now: 0.5)
        XCTAssertFalse(t.isHidden)

        // 끝 Space 에서 누름: Space 가 안 바뀌면 시간이 지나 다시 보인다. 반복 입력은 기한을 늘린다.
        t.handle(.shortcut, now: 1)
        t.handle(.shortcut, now: 1.5)
        XCTAssertFalse(t.expire(now: 1 + Tracker.shortcutTimeout))
        XCTAssertTrue(t.expire(now: 1.5 + Tracker.shortcutTimeout))
    }

    func testShortcutDuringSwipeKeepsSwipeState() {
        var t = Tracker()
        t.handle(swipe(.began), now: 0)
        t.handle(.shortcut, now: 0.1)
        XCTAssertEqual(t.mode, .swiping)
        t.handle(swipe(.cancelled), now: 0.2)
        XCTAssertFalse(t.isHidden)
    }

    func testShortcutsFromSystemSettings() {
        let ctrl: UInt64 = 0x40000, fn: UInt64 = 0x800000
        func entry(_ enabled: Bool, _ key: Int, _ mods: UInt64) -> [String: Any] {
            ["enabled": NSNumber(value: enabled), "value": ["parameters": [NSNumber(value: 65535), NSNumber(value: key), NSNumber(value: mods)], "type": "standard"]]
        }
        // 설정이 없으면 macOS 기본값.
        let defaults = SpaceSwitch.shortcuts(fromSymbolicHotKeys: nil)
        XCTAssertTrue(defaults.contains(.init(keyCode: 123, modifiers: ctrl)))
        XCTAssertTrue(defaults.contains(.init(keyCode: 124, modifiers: ctrl | fn)), "fn 표시는 무시")
        XCTAssertTrue(defaults.contains(.init(keyCode: 126, modifiers: ctrl)))
        XCTAssertTrue(defaults.contains(SpaceSwitch.missionControlKey))
        XCTAssertFalse(defaults.contains(.init(keyCode: 18, modifiers: ctrl)), "⌃1 은 기본 꺼짐")
        XCTAssertFalse(defaults.contains(.init(keyCode: 124, modifiers: 0)), "수식 키 없는 → 는 아님")

        // 끈 단축키는 빼고, 켠 ⌃1·바꾼 단축키는 넣는다.
        let custom = SpaceSwitch.shortcuts(fromSymbolicHotKeys: [
            "79": entry(false, 123, ctrl | fn),
            "81": entry(true, 124, 0x100000 | ctrl),
            "118": entry(true, 18, ctrl),
            "32": entry(true, 65535, 0),
        ])
        XCTAssertFalse(custom.contains(.init(keyCode: 123, modifiers: ctrl)))
        XCTAssertFalse(custom.contains(.init(keyCode: 124, modifiers: ctrl)))
        XCTAssertTrue(custom.contains(.init(keyCode: 124, modifiers: 0x100000 | ctrl)))
        XCTAssertTrue(custom.contains(.init(keyCode: 18, modifiers: ctrl | 0x10000 /* 무관한 비트 */)))
        XCTAssertFalse(custom.contains(.init(keyCode: 126, modifiers: ctrl)), "키 없는 항목은 무시")

        // 켜기만 하고 키 값이 없는 항목은 기본 키.
        let enabledOnly = SpaceSwitch.shortcuts(fromSymbolicHotKeys: ["79": ["enabled": NSNumber(value: true)], "82": ["enabled": NSNumber(value: 1)]])
        XCTAssertTrue(enabledOnly.contains(.init(keyCode: 123, modifiers: ctrl)))
        XCTAssertTrue(enabledOnly.contains(.init(keyCode: 124, modifiers: ctrl | 0x20000)))
        XCTAssertTrue(enabledOnly.contains(.init(keyCode: 124, modifiers: ctrl)), "항목이 없는 ⌃→ 는 기본으로 켜짐")
        XCTAssertFalse(enabledOnly.contains(.init(keyCode: 123, modifiers: ctrl | 0x20000)), "항목이 없는 ⇧⌃← 는 기본 꺼짐")
    }
}

final class IslandFullscreenTests: XCTestCase {
    // 실제 측정값: 내장 화면 1800×1169 (CG 좌표 y 271), 노치 38, 메뉴바 39. 전체 화면 앱 창은 y 310, 높이 1130.
    let screen = CGRect(x: -5000, y: 271, width: 1800, height: 1169)

    func testWindowBelowNotchBandOnNotchScreen() {
        let window = CGRect(x: -5000, y: 310, width: 1800, height: 1130)
        XCTAssertEqual(IslandFullscreen.match(window: window, screen: screen, notchHeight: 38, menuBarHeight: 39), .belowNotch)
        // 노치가 없는 화면에서는 같은 모양(메뉴바 아래 최대화 창)을 전체 화면으로 보지 않는다.
        XCTAssertEqual(IslandFullscreen.match(window: window, screen: screen, notchHeight: nil, menuBarHeight: 39), .none)
    }

    func testWholeScreenWindow() {
        XCTAssertEqual(IslandFullscreen.match(window: screen, screen: screen, notchHeight: 38, menuBarHeight: 39), .fullScreen)
        XCTAssertEqual(IslandFullscreen.match(window: screen, screen: screen, notchHeight: nil, menuBarHeight: 25), .fullScreen)
    }

    func testOtherWindowsDoNotMatch() {
        // 전체 화면 앱의 제목 막대 창 (높이 32).
        XCTAssertEqual(IslandFullscreen.match(window: CGRect(x: -5000, y: 310, width: 1800, height: 32), screen: screen, notchHeight: 38, menuBarHeight: 39), .none)
        // Dock 위에서 끝나는 최대화 창.
        XCTAssertEqual(IslandFullscreen.match(window: CGRect(x: -5000, y: 310, width: 1800, height: 1060), screen: screen, notchHeight: 38, menuBarHeight: 39), .none)
        // 폭이 좁은 창.
        XCTAssertEqual(IslandFullscreen.match(window: CGRect(x: -4900, y: 310, width: 1600, height: 1130), screen: screen, notchHeight: 38, menuBarHeight: 39), .none)
        // 노치 띠보다 훨씬 아래에서 시작.
        XCTAssertEqual(IslandFullscreen.match(window: CGRect(x: -5000, y: 371, width: 1800, height: 1069), screen: screen, notchHeight: 38, menuBarHeight: 39), .none)
    }

    func testDecision() {
        XCTAssertFalse(IslandFullscreen.isFullscreen(.none, axFullScreen: nil))
        XCTAssertTrue(IslandFullscreen.isFullscreen(.fullScreen, axFullScreen: nil))
        XCTAssertTrue(IslandFullscreen.isFullscreen(.belowNotch, axFullScreen: true))
        // 최대화한 일반 창 (Dock 가림): 손쉬운 사용으로 아니라고 확인되면 숨기지 않는다.
        XCTAssertFalse(IslandFullscreen.isFullscreen(.belowNotch, axFullScreen: false))
        // 권한이 없으면 전체 화면으로 본다.
        XCTAssertTrue(IslandFullscreen.isFullscreen(.belowNotch, axFullScreen: nil))
    }
}
