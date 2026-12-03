import CoreGraphics

/// '복원'을 위해 창별로 Islet 이 옮기기 전 프레임을 기억한다 (처음 옮기기 직전 위치·크기).
///
/// Islet 이 연달아 여러 번 정렬해도 처음(사용자가 직접 둔) 프레임으로 돌아가고,
/// 정렬 후 사용자가 손으로 옮겼다면 그 위치를 새 원래 프레임으로 본다.
public struct RestoreMemory: Sendable {
    private struct Entry: Sendable {
        var original: CGRect
        var arranged: CGRect
    }

    private var entries: [CGWindowID: Entry] = [:]
    /// 프레임 비교 허용 오차 (앱이 최소 크기 등으로 몇 pt 조정하는 경우).
    public var tolerance: CGFloat = 2

    public init() {}

    /// Islet 이 창을 `current` 에서 `arranged` 로 옮겼음을 기록.
    public mutating func recordArrangement(window: CGWindowID, current: CGRect, arranged: CGRect) {
        if let entry = entries[window], isClose(entry.arranged, current) {
            entries[window]?.arranged = arranged // 연속 정렬: 원래 프레임 유지
        } else {
            entries[window] = Entry(original: current, arranged: arranged)
        }
    }

    /// 실제 적용 결과가 요청과 조금 다를 때(최소 크기 등) 갱신.
    public mutating func updateArranged(window: CGWindowID, actual: CGRect) {
        entries[window]?.arranged = actual
    }

    /// 되돌릴 프레임을 꺼낸다 (꺼내면 잊음). 기억이 없으면 nil.
    public mutating func takeRestoreFrame(window: CGWindowID) -> CGRect? {
        entries.removeValue(forKey: window)?.original
    }

    public func hasEntry(_ window: CGWindowID) -> Bool { entries[window] != nil }

    private func isClose(_ a: CGRect, _ b: CGRect) -> Bool {
        abs(a.minX - b.minX) <= tolerance && abs(a.minY - b.minY) <= tolerance
            && abs(a.width - b.width) <= tolerance && abs(a.height - b.height) <= tolerance
    }
}
