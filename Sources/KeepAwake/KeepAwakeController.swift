import Foundation
import IOKit.pwr_mgt

/// IOPMAssertion(PreventUserIdleDisplaySleep) 으로 디스플레이·시스템 유휴 잠자기를 막는다.
@MainActor
public final class KeepAwakeController: ObservableObject {
    /// 메뉴·설정에 제공하는 시간 선택지 (nil = 무기한).
    public static let durations: [(title: String, seconds: TimeInterval?)] = [
        ("무기한", nil), ("30분", 30 * 60), ("1시간", 60 * 60), ("2시간", 2 * 60 * 60),
    ]

    @Published public private(set) var isActive = false
    /// 자동으로 꺼지는 시각 (무기한이면 nil).
    @Published public private(set) var endDate: Date?

    public var onChange: (() -> Void)?

    private var assertionID: IOPMAssertionID = 0
    private var timer: Timer?
    private let now: () -> Date

    public init(now: @escaping () -> Date = Date.init) {
        self.now = now
    }

    /// 켜기. 이미 켜져 있으면 시간만 다시 설정한다.
    @discardableResult
    public func activate(for duration: TimeInterval?) -> Bool {
        if assertionID == 0 {
            let status = IOPMAssertionCreateWithName(
                kIOPMAssertionTypePreventUserIdleDisplaySleep as CFString,
                IOPMAssertionLevel(kIOPMAssertionLevelOn),
                "Islet 잠자기 방지" as CFString,
                &assertionID)
            guard status == kIOReturnSuccess else {
                NSLog("[Islet.KeepAwake] IOPMAssertion 생성 실패: \(status)")
                assertionID = 0
                return false
            }
        }
        timer?.invalidate()
        timer = nil
        if let duration {
            endDate = now().addingTimeInterval(duration)
            timer = Timer.scheduledTimer(withTimeInterval: duration, repeats: false) { [weak self] _ in
                MainActor.assumeIsolated { self?.deactivate() }
            }
        } else {
            endDate = nil
        }
        isActive = true
        onChange?()
        return true
    }

    public func deactivate() {
        timer?.invalidate()
        timer = nil
        if assertionID != 0 {
            IOPMAssertionRelease(assertionID)
            assertionID = 0
        }
        guard isActive else { return }
        isActive = false
        endDate = nil
        onChange?()
    }

    /// 테스트·디버그용: 현재 잡고 있는 assertion ID (0 = 없음).
    var currentAssertionID: IOPMAssertionID { assertionID }

    /// 남은 시간 "1:24:10" / "4:05" (끝났으면 "0:00").
    public static func formatRemaining(_ seconds: TimeInterval) -> String {
        let total = max(0, Int(seconds.rounded(.up)))
        let h = total / 3600, m = (total % 3600) / 60, s = total % 60
        return h > 0 ? String(format: "%d:%02d:%02d", h, m, s) : String(format: "%d:%02d", m, s)
    }

    /// 남은 시간 (켜져 있고 끝 시각이 있을 때만).
    public func remaining(at date: Date) -> TimeInterval? {
        guard isActive, let endDate else { return nil }
        return max(0, endDate.timeIntervalSince(date))
    }

    /// 설정·패널 제목줄: "켜짐 · 1:24:10 남음" / "켜짐 · 무기한" / "꺼짐".
    public static func headline(isActive: Bool, endDate: Date?, now: Date) -> String {
        guard isActive else { return "꺼짐" }
        guard let endDate else { return "켜짐 · 무기한" }
        return "켜짐 · \(formatRemaining(endDate.timeIntervalSince(now))) 남음"
    }

    /// "14:30 까지" 같은 상태 문구.
    public var statusText: String {
        guard isActive else { return "꺼짐" }
        guard let endDate else { return "켜짐 (무기한)" }
        return "켜짐 (\(endDate.formatted(date: .omitted, time: .shortened)) 까지)"
    }
}
