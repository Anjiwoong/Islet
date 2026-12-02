import Foundation

/// 첫 실행 안내의 단계와 진행 (순수 로직 — 테스트 대상).
///
/// 환영 → 기능 소개 몇 장 → 기록 선택(클립보드 기록 켜기, 기본 꺼짐) → 권한 하나씩(손쉬운 사용 · 입력 모니터링 · 화면 기록 · 블루투스) → 완료.
public struct OnboardingFlow: Equatable, Sendable {
    public enum Step: Hashable, Sendable {
        case welcome
        /// 기능 소개 (0부터).
        case feature(Int)
        /// 기록을 남기는 기능(클립보드 기록)을 켤지 직접 고른다.
        case recordingChoice
        case permission(Permission)
        case done
    }

    /// 안내하는 권한 순서.
    public static let permissions: [Permission] = [.accessibility, .inputMonitoring, .screenRecording, .bluetooth]

    public let steps: [Step]
    public private(set) var index = 0

    public init(featureCount: Int, permissions: [Permission] = OnboardingFlow.permissions) {
        steps = [.welcome] + (0..<featureCount).map(Step.feature) + [.recordingChoice] + permissions.map(Step.permission) + [.done]
    }

    public var step: Step { steps[index] }
    public var isFirst: Bool { index == 0 }
    public var isLast: Bool { index == steps.count - 1 }
    /// 진행 점 표시용 (0...1).
    public var progress: Double { steps.count > 1 ? Double(index) / Double(steps.count - 1) : 1 }

    public mutating func next() { index = min(index + 1, steps.count - 1) }
    public mutating func back() { index = max(index - 1, 0) }

    /// 남은 권한 단계를 건너뛰고 완료로.
    public mutating func skipToEnd() { index = steps.count - 1 }

    /// 권한 단계에서 n번째 권한인지 ("2 / 4" 표시용).
    public func permissionPosition(of permission: Permission) -> (index: Int, count: Int)? {
        let list = steps.compactMap { if case .permission(let p) = $0 { p } else { nil } }
        return list.firstIndex(of: permission).map { ($0 + 1, list.count) }
    }
}

/// 첫 실행 안내를 봤는지 기억한다.
@MainActor
public final class OnboardingState {
    public static let completedKey = "onboarding.completed.v1"
    private let defaults: UserDefaults

    public init(defaults: UserDefaults = .standard) {
        self.defaults = defaults
    }

    /// 처음 실행이면 true (완료하거나 닫으면 다시 뜨지 않는다).
    public var shouldShowOnLaunch: Bool { !defaults.bool(forKey: Self.completedKey) }

    public func markCompleted() { defaults.set(true, forKey: Self.completedKey) }
}
