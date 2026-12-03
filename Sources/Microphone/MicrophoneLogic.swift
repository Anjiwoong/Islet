import Foundation

/// 입력 장치를 끄는 방법 (순수 로직 — 테스트 대상).
public enum MicMuteMethod: Equatable, Sendable {
    /// 장치의 음소거 속성.
    case muteProperty
    /// 음소거를 지원하지 않는 장치: 입력 음량을 0 으로 (켜면 이전 음량으로).
    case volumeZero
    /// 둘 다 바꿀 수 없는 장치.
    case unsupported
}

public enum MicMute {
    public static func method(muteSettable: Bool, volumeSettable: Bool) -> MicMuteMethod {
        if muteSettable { return .muteProperty }
        return volumeSettable ? .volumeZero : .unsupported
    }

    /// 지금 꺼져 있는지: 음소거 속성이 켜졌거나 입력 음량이 0.
    public static func isMuted(muteValue: Bool, volume: Float?) -> Bool {
        if muteValue { return true }
        guard let volume else { return false }
        return volume <= 0.001
    }

    /// 음량 0 으로 껐다가 다시 켤 때 돌려놓을 값 (기억한 값이 너무 작거나 없으면 75%).
    public static func restoreVolume(saved: Float?) -> Float {
        guard let saved, saved > 0.05 else { return 0.75 }
        return min(saved, 1)
    }
}

/// 마이크·카메라를 쓰기 시작한 앱 가려내기 (순수 로직 — 테스트 대상).
public struct UsageTracker: Equatable, Sendable {
    /// 같은 앱이 잠깐 끊었다 다시 쓰는 것(통화 중 장치 전환 등)은 이 시간 안이면 다시 알리지 않는다.
    public static let cooldown: TimeInterval = 30

    private(set) var current: Set<Int32> = []
    private(set) var lastNotified: [Int32: Date] = [:]
    private var primed = false

    public init() {}

    /// 지금 쓰는 프로세스들로 바꾸고, 새로 쓰기 시작해 알릴 것만 돌려준다. 처음 한 번은 기준만 잡는다 (켜기 전부터 쓰던 앱은 알리지 않음).
    public mutating func update(_ pids: Set<Int32>, now: Date) -> [Int32] {
        defer { current = pids }
        guard primed else {
            primed = true
            return []
        }
        let started = pids.subtracting(current).sorted()
        let fresh = started.filter { pid in
            guard let last = lastNotified[pid] else { return true }
            return now.timeIntervalSince(last) >= Self.cooldown
        }
        for pid in fresh { lastNotified[pid] = now }
        // 끝난 프로세스의 기록은 오래되면 지운다.
        lastNotified = lastNotified.filter { pids.contains($0.key) || now.timeIntervalSince($0.value) < Self.cooldown }
        return fresh
    }
}

public enum MicUsage {
    /// 도우미 프로세스 번들 ID 에서 앱 번들 ID 후보 ("com.google.Chrome.helper" → 그 자신, "com.google.Chrome").
    public static func candidateBundleIDs(_ bundleID: String) -> [String] {
        var parts = bundleID.split(separator: ".").map(String.init)
        var result = [bundleID]
        while parts.count > 2 {
            parts.removeLast()
            result.append(parts.joined(separator: "."))
        }
        return result
    }

    /// 카메라 장치들의 '사용 중' 상태 변화 → 새로 켜졌는지 (하나도 안 쓰다가 하나라도 쓰기 시작).
    public static func cameraStarted(previous: Bool, current: Bool) -> Bool { !previous && current }
}
