import Carbon.HIToolbox
import CoreGraphics
import IsletCore

/// 윈도우 정렬 동작: 절반·사분면·3분할·4분할·6분할·최대화·가운데·다른 화면으로.
/// rawValue 는 설정 저장 키이므로 바꾸지 않는다.
public enum WindowAction: String, CaseIterable, Codable, Identifiable, Sendable {
    // 절반
    case leftHalf, rightHalf, topHalf, bottomHalf
    // 사분면
    case topLeftQuarter, topRightQuarter, bottomLeftQuarter, bottomRightQuarter
    // 3분할 (가로)
    case leftThird, centerThird, rightThird, leftTwoThirds, centerTwoThirds, rightTwoThirds
    // 3분할 (세로 — 세로 모니터용)
    case topThird, middleThird, bottomThird, topTwoThirds, bottomTwoThirds
    // 4분할 (가로)
    case firstFourth, secondFourth, thirdFourth, lastFourth, leftThreeFourths, rightThreeFourths
    // 6분할
    case topLeftSixth, topCenterSixth, topRightSixth, bottomLeftSixth, bottomCenterSixth, bottomRightSixth
    // 기타
    case maximize, center, restore
    // 디스플레이
    case nextDisplay, previousDisplay

    public var id: String { rawValue }

    public enum Section: String, CaseIterable, Sendable {
        case halves = "절반", quarters = "사분면", thirds = "3분할", verticalThirds = "세로 3분할"
        case fourths = "4분할", sixths = "6분할", other = "최대화 · 가운데 · 복원", displays = "디스플레이"

        public var actions: [WindowAction] { WindowAction.allCases.filter { $0.section == self } }
    }

    public var section: Section {
        switch self {
        case .leftHalf, .rightHalf, .topHalf, .bottomHalf: .halves
        case .topLeftQuarter, .topRightQuarter, .bottomLeftQuarter, .bottomRightQuarter: .quarters
        case .leftThird, .centerThird, .rightThird, .leftTwoThirds, .centerTwoThirds, .rightTwoThirds: .thirds
        case .topThird, .middleThird, .bottomThird, .topTwoThirds, .bottomTwoThirds: .verticalThirds
        case .firstFourth, .secondFourth, .thirdFourth, .lastFourth, .leftThreeFourths, .rightThreeFourths: .fourths
        case .topLeftSixth, .topCenterSixth, .topRightSixth, .bottomLeftSixth, .bottomCenterSixth, .bottomRightSixth: .sixths
        case .maximize, .center, .restore: .other
        case .nextDisplay, .previousDisplay: .displays
        }
    }

    public var title: String {
        switch self {
        case .leftHalf: "왼쪽 절반"
        case .rightHalf: "오른쪽 절반"
        case .topHalf: "위쪽 절반"
        case .bottomHalf: "아래쪽 절반"
        case .topLeftQuarter: "왼쪽 위"
        case .topRightQuarter: "오른쪽 위"
        case .bottomLeftQuarter: "왼쪽 아래"
        case .bottomRightQuarter: "오른쪽 아래"
        case .leftThird: "왼쪽 1/3"
        case .centerThird: "가운데 1/3"
        case .rightThird: "오른쪽 1/3"
        case .leftTwoThirds: "왼쪽 2/3"
        case .centerTwoThirds: "가운데 2/3"
        case .rightTwoThirds: "오른쪽 2/3"
        case .topThird: "위쪽 1/3"
        case .middleThird: "가운데(세로) 1/3"
        case .bottomThird: "아래쪽 1/3"
        case .topTwoThirds: "위쪽 2/3"
        case .bottomTwoThirds: "아래쪽 2/3"
        case .firstFourth: "첫 번째 1/4"
        case .secondFourth: "두 번째 1/4"
        case .thirdFourth: "세 번째 1/4"
        case .lastFourth: "마지막 1/4"
        case .leftThreeFourths: "왼쪽 3/4"
        case .rightThreeFourths: "오른쪽 3/4"
        case .topLeftSixth: "왼쪽 위 1/6"
        case .topCenterSixth: "가운데 위 1/6"
        case .topRightSixth: "오른쪽 위 1/6"
        case .bottomLeftSixth: "왼쪽 아래 1/6"
        case .bottomCenterSixth: "가운데 아래 1/6"
        case .bottomRightSixth: "오른쪽 아래 1/6"
        case .maximize: "최대화"
        case .center: "가운데"
        case .restore: "복원"
        case .nextDisplay: "다음 디스플레이"
        case .previousDisplay: "이전 디스플레이"
        }
    }

    public var systemImage: String {
        switch section {
        case .halves:
            switch self {
            case .leftHalf: "rectangle.lefthalf.filled"
            case .rightHalf: "rectangle.righthalf.filled"
            case .topHalf: "rectangle.tophalf.filled"
            default: "rectangle.bottomhalf.filled"
            }
        case .quarters: "rectangle.split.2x2"
        case .thirds, .verticalThirds: "rectangle.split.3x1"
        case .fourths: "rectangle.split.3x1"
        case .sixths: "rectangle.split.3x3"
        case .other:
            switch self {
            case .maximize: "rectangle.fill"
            case .center: "rectangle.center.inset.filled"
            default: "arrow.uturn.backward"
            }
        case .displays: self == .nextDisplay ? "arrow.right.to.line" : "arrow.left.to.line"
        }
    }

    /// 화면 visibleFrame 안에서의 비율 영역 (x, y, 너비, 높이; y 는 위에서부터).
    /// maximize 는 전체, center·restore·디스플레이 이동은 nil.
    public var unitRect: CGRect? {
        let t = 1.0 / 3, f = 0.25
        switch self {
        case .leftHalf: return CGRect(x: 0, y: 0, width: 0.5, height: 1)
        case .rightHalf: return CGRect(x: 0.5, y: 0, width: 0.5, height: 1)
        case .topHalf: return CGRect(x: 0, y: 0, width: 1, height: 0.5)
        case .bottomHalf: return CGRect(x: 0, y: 0.5, width: 1, height: 0.5)
        case .topLeftQuarter: return CGRect(x: 0, y: 0, width: 0.5, height: 0.5)
        case .topRightQuarter: return CGRect(x: 0.5, y: 0, width: 0.5, height: 0.5)
        case .bottomLeftQuarter: return CGRect(x: 0, y: 0.5, width: 0.5, height: 0.5)
        case .bottomRightQuarter: return CGRect(x: 0.5, y: 0.5, width: 0.5, height: 0.5)
        case .leftThird: return CGRect(x: 0, y: 0, width: t, height: 1)
        case .centerThird: return CGRect(x: t, y: 0, width: t, height: 1)
        case .rightThird: return CGRect(x: 2 * t, y: 0, width: t, height: 1)
        case .leftTwoThirds: return CGRect(x: 0, y: 0, width: 2 * t, height: 1)
        case .centerTwoThirds: return CGRect(x: t / 2, y: 0, width: 2 * t, height: 1)
        case .rightTwoThirds: return CGRect(x: t, y: 0, width: 2 * t, height: 1)
        case .topThird: return CGRect(x: 0, y: 0, width: 1, height: t)
        case .middleThird: return CGRect(x: 0, y: t, width: 1, height: t)
        case .bottomThird: return CGRect(x: 0, y: 2 * t, width: 1, height: t)
        case .topTwoThirds: return CGRect(x: 0, y: 0, width: 1, height: 2 * t)
        case .bottomTwoThirds: return CGRect(x: 0, y: t, width: 1, height: 2 * t)
        case .firstFourth: return CGRect(x: 0, y: 0, width: f, height: 1)
        case .secondFourth: return CGRect(x: f, y: 0, width: f, height: 1)
        case .thirdFourth: return CGRect(x: 2 * f, y: 0, width: f, height: 1)
        case .lastFourth: return CGRect(x: 3 * f, y: 0, width: f, height: 1)
        case .leftThreeFourths: return CGRect(x: 0, y: 0, width: 3 * f, height: 1)
        case .rightThreeFourths: return CGRect(x: f, y: 0, width: 3 * f, height: 1)
        case .topLeftSixth: return CGRect(x: 0, y: 0, width: t, height: 0.5)
        case .topCenterSixth: return CGRect(x: t, y: 0, width: t, height: 0.5)
        case .topRightSixth: return CGRect(x: 2 * t, y: 0, width: t, height: 0.5)
        case .bottomLeftSixth: return CGRect(x: 0, y: 0.5, width: t, height: 0.5)
        case .bottomCenterSixth: return CGRect(x: t, y: 0.5, width: t, height: 0.5)
        case .bottomRightSixth: return CGRect(x: 2 * t, y: 0.5, width: t, height: 0.5)
        case .maximize: return CGRect(x: 0, y: 0, width: 1, height: 1)
        case .center, .restore, .nextDisplay, .previousDisplay: return nil
        }
    }

    /// 기본 단축키 (⌃⌥ + 방향키·문자). 기본값이 없는 정렬은 nil (설정에서 지정).
    public var defaultCombo: KeyCombo? {
        let co = UInt32(controlKey | optionKey)
        let coc = co | UInt32(cmdKey)
        let spec: (Int, UInt32)? = switch self {
        case .leftHalf: (kVK_LeftArrow, co)
        case .rightHalf: (kVK_RightArrow, co)
        case .topHalf: (kVK_UpArrow, co)
        case .bottomHalf: (kVK_DownArrow, co)
        case .topLeftQuarter: (kVK_ANSI_U, co)
        case .topRightQuarter: (kVK_ANSI_I, co)
        case .bottomLeftQuarter: (kVK_ANSI_J, co)
        case .bottomRightQuarter: (kVK_ANSI_K, co)
        case .leftThird: (kVK_ANSI_D, co)
        case .centerThird: (kVK_ANSI_F, co)
        case .rightThird: (kVK_ANSI_G, co)
        case .leftTwoThirds: (kVK_ANSI_E, co)
        case .rightTwoThirds: (kVK_ANSI_T, co)
        case .maximize: (kVK_Return, co)
        case .center: (kVK_ANSI_C, co)
        case .restore: (kVK_Delete, co)
        case .nextDisplay: (kVK_RightArrow, coc)
        case .previousDisplay: (kVK_LeftArrow, coc)
        default: nil
        }
        return spec.map { KeyCombo(keyCode: UInt32($0.0), carbonModifiers: $0.1) }
    }
}
