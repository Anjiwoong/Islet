import Carbon.HIToolbox
import IsletCore

/// 윈도우 정렬 동작.
public enum WindowAction: String, CaseIterable, Codable, Identifiable, Sendable {
    case leftHalf, rightHalf, topHalf, bottomHalf, maximize, center, nextDisplay

    public var id: String { rawValue }

    public var title: String {
        switch self {
        case .leftHalf: "왼쪽 절반"
        case .rightHalf: "오른쪽 절반"
        case .topHalf: "위쪽 절반"
        case .bottomHalf: "아래쪽 절반"
        case .maximize: "최대화"
        case .center: "가운데"
        case .nextDisplay: "다음 디스플레이"
        }
    }

    public var systemImage: String {
        switch self {
        case .leftHalf: "rectangle.lefthalf.filled"
        case .rightHalf: "rectangle.righthalf.filled"
        case .topHalf: "rectangle.tophalf.filled"
        case .bottomHalf: "rectangle.bottomhalf.filled"
        case .maximize: "rectangle.fill"
        case .center: "rectangle.center.inset.filled"
        case .nextDisplay: "display.2"
        }
    }

    /// 기본 단축키: ⌃⌥ + 방향키 / ↩ / C, 다음 디스플레이는 ⌃⌥⌘→.
    public var defaultCombo: KeyCombo {
        let ctrlOpt = UInt32(controlKey | optionKey)
        let key: Int
        var mods = ctrlOpt
        switch self {
        case .leftHalf: key = kVK_LeftArrow
        case .rightHalf: key = kVK_RightArrow
        case .topHalf: key = kVK_UpArrow
        case .bottomHalf: key = kVK_DownArrow
        case .maximize: key = kVK_Return
        case .center: key = kVK_ANSI_C
        case .nextDisplay: key = kVK_RightArrow; mods |= UInt32(cmdKey)
        }
        return KeyCombo(keyCode: UInt32(key), carbonModifiers: mods)
    }
}
