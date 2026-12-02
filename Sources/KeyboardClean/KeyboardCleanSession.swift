import Foundation

/// 청소 모드 남은 시간 계산 (순수 로직 — 테스트 대상).
public struct KeyboardCleanCountdown: Equatable, Sendable {
    public let startDate: Date
    public let duration: TimeInterval

    public init(startDate: Date, duration: TimeInterval) {
        self.startDate = startDate
        self.duration = duration
    }

    public var endDate: Date { startDate.addingTimeInterval(duration) }

    /// 남은 초 (올림, 0 이상).
    public func remainingSeconds(at now: Date) -> Int {
        max(0, Int(ceil(endDate.timeIntervalSince(now) - 0.0001)))
    }

    public func isFinished(at now: Date) -> Bool { now >= endDate }

    /// "1:05" 형식.
    public static func format(_ seconds: Int) -> String {
        String(format: "%d:%02d", seconds / 60, seconds % 60)
    }
}

/// 청소 모드 설정.
@MainActor
public final class KeyboardCleanSettings: ObservableObject {
    public static let durationRange: ClosedRange<Int> = 10...600
    public static let defaultDuration = 60

    @Published public var durationSeconds: Int {
        didSet {
            let clamped = min(max(durationSeconds, Self.durationRange.lowerBound), Self.durationRange.upperBound)
            if clamped != durationSeconds { durationSeconds = clamped; return }
            defaults.set(durationSeconds, forKey: key)
        }
    }

    private let defaults: UserDefaults
    private let key: String

    public init(defaults: UserDefaults = .standard, key: String = "keyboardClean.durationSeconds") {
        self.defaults = defaults
        self.key = key
        let stored = defaults.object(forKey: key) as? Int ?? Self.defaultDuration
        durationSeconds = min(max(stored, Self.durationRange.lowerBound), Self.durationRange.upperBound)
    }
}
