import CoreGraphics
import Foundation

/// CGWindowList 에서 읽은 창 하나 (테스트에서 직접 만들 수 있도록 순수 값).
public struct CGWindowRecord: Equatable, Sendable {
    public var id: CGWindowID
    public var pid: pid_t
    public var layer: Int
    public var bounds: CGRect
    public var isOnScreen: Bool
    /// 화면 기록 권한이 없으면 nil.
    public var title: String?
    public var alpha: Double

    public init(id: CGWindowID, pid: pid_t, layer: Int = 0, bounds: CGRect, isOnScreen: Bool, title: String? = nil, alpha: Double = 1) {
        self.id = id; self.pid = pid; self.layer = layer; self.bounds = bounds
        self.isOnScreen = isOnScreen; self.title = title; self.alpha = alpha
    }
}

/// Accessibility 로 읽은 창 정보 (현재 Space 의 창 + 최소화된 창).
public struct AXWindowRecord: Equatable, Sendable {
    public var title: String
    public var isMinimized: Bool
    /// AXStandardWindow / AXDialog 이면 true. 팔레트·툴팁 등은 false.
    public var isStandard: Bool

    public init(title: String, isMinimized: Bool, isStandard: Bool = true) {
        self.title = title; self.isMinimized = isMinimized; self.isStandard = isStandard
    }
}

/// 스위처에 보여 줄 항목 후보.
public struct SwitcherCandidate: Equatable, Sendable {
    public enum Kind: Equatable, Sendable {
        /// 현재 Space 에 보이는 창.
        case visible
        case minimized
        /// 다른 Space(또는 숨긴 앱)의 창 — AX 요소가 없어서 앱을 활성화해 이동한다.
        case otherSpace
        /// 열린 창이 없는 앱.
        case appOnly
    }

    public var pid: pid_t
    public var windowID: CGWindowID?
    public var title: String
    public var kind: Kind
}

public enum SwitcherItemBuilder {
    /// 너무 작은 창(툴바·숨은 보조 창)은 제외.
    static let minimumSize: CGFloat = 50

    /// CG 창 목록(앞→뒤 순서)과 AX 정보를 합쳐 스위처 항목을 만든다.
    /// - Parameters:
    ///   - regularApps: Dock 에 보이는 일반 앱의 pid (실행 순서와 무관), Islet 자신은 빼고 넘긴다.
    ///   - axWindows: AX 로 얻은 창 (CGWindowID 기준). AX 권한이 없으면 빈 딕셔너리.
    ///   - axTrusted: AX 권한 여부. 권한이 있으면 화면에 보이지만 AX 에 없는 창(팔레트 등)은 버린다.
    ///   - isInUserSpace: 화면 밖 창이 실제 사용자 Space 에 속하는지 (다른 Space 창 vs 숨은 보조 창 구분).
    public static func build(cgWindows: [CGWindowRecord],
                             axWindows: [CGWindowID: AXWindowRecord],
                             regularApps: [pid_t],
                             appNames: [pid_t: String],
                             axTrusted: Bool,
                             isInUserSpace: (CGWindowID) -> Bool) -> [SwitcherCandidate] {
        let regular = Set(regularApps)
        var result: [SwitcherCandidate] = []
        var seen = Set<CGWindowID>()

        for w in cgWindows where regular.contains(w.pid) && w.layer == 0 && w.alpha > 0 {
            guard w.bounds.width >= minimumSize, w.bounds.height >= minimumSize, !seen.contains(w.id) else { continue }
            let appName = appNames[w.pid] ?? ""
            if let ax = axWindows[w.id] {
                guard ax.isStandard else { continue }
                let title = ax.title.isEmpty ? (w.title ?? "") : ax.title
                result.append(.init(pid: w.pid, windowID: w.id, title: title.isEmpty ? appName : title,
                                    kind: ax.isMinimized ? .minimized : .visible))
            } else if w.isOnScreen {
                // AX 권한이 없을 때만 CG 정보로 대신한다.
                guard !axTrusted else { continue }
                let title = w.title ?? ""
                result.append(.init(pid: w.pid, windowID: w.id, title: title.isEmpty ? appName : title, kind: .visible))
            } else {
                guard isInUserSpace(w.id) else { continue }
                let title = w.title ?? ""
                result.append(.init(pid: w.pid, windowID: w.id, title: title.isEmpty ? appName : title, kind: .otherSpace))
            }
            seen.insert(w.id)
        }

        // 창이 하나도 없는 앱도 끝에 넣어 바로 전환할 수 있게 한다.
        let withWindows = Set(result.map(\.pid))
        for pid in regularApps where !withWindows.contains(pid) {
            result.append(.init(pid: pid, windowID: nil, title: appNames[pid] ?? "", kind: .appOnly))
        }
        return result
    }
}

/// 격자 선택 이동 (순수 로직).
public struct SwitcherSelection: Equatable, Sendable {
    public var index: Int
    public let count: Int
    public let columns: Int

    public init(count: Int, columns: Int, initial: Int? = nil) {
        self.count = count
        self.columns = max(1, columns)
        // 기본: 두 번째 항목(= 직전 창). 하나뿐이면 첫 항목.
        self.index = min(initial ?? 1, max(0, count - 1))
    }

    /// 처음 선택할 항목: 맨 앞 앱(첫 항목의 앱)이 아닌 첫 항목 = 직전 앱. 없으면 두 번째 항목.
    public static func initialIndex(pids: [pid_t]) -> Int {
        guard let front = pids.first else { return 0 }
        return pids.firstIndex { $0 != front } ?? min(1, max(0, pids.count - 1))
    }

    public mutating func next() { guard count > 0 else { return }; index = (index + 1) % count }
    public mutating func previous() { guard count > 0 else { return }; index = (index - 1 + count) % count }
    public mutating func up() { if index - columns >= 0 { index -= columns } }
    public mutating func down() { if index + columns < count { index += columns } }

    /// 화면 너비에 들어가는 열 수.
    public static func columns(count: Int, tileWidth: CGFloat, spacing: CGFloat, availableWidth: CGFloat) -> Int {
        let fit = Int((availableWidth + spacing) / (tileWidth + spacing))
        return max(1, min(count, fit))
    }
}
