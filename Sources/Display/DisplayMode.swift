import Foundation

/// 디스플레이 모드 하나 (CGDisplayMode 에서 필요한 값만 옮긴 순수 값).
///
/// `width`·`height` 는 화면에 보이는 크기(포인트), `pixelWidth`·`pixelHeight` 는 실제로 그리는 픽셀 수.
/// 둘이 다르면 HiDPI(Retina) 모드다.
public struct DisplayMode: Hashable, Sendable, Identifiable {
    public var modeID: Int32
    public var width: Int
    public var height: Int
    public var pixelWidth: Int
    public var pixelHeight: Int
    /// Hz. 내장 화면 등 일부는 0 을 돌려준다.
    public var refreshRate: Double
    public var ioFlags: UInt32
    public var isUsableForDesktopGUI: Bool

    public init(modeID: Int32, width: Int, height: Int, pixelWidth: Int, pixelHeight: Int,
                refreshRate: Double, ioFlags: UInt32 = 0, isUsableForDesktopGUI: Bool = true) {
        self.modeID = modeID
        self.width = width
        self.height = height
        self.pixelWidth = pixelWidth
        self.pixelHeight = pixelHeight
        self.refreshRate = refreshRate
        self.ioFlags = ioFlags
        self.isUsableForDesktopGUI = isUsableForDesktopGUI
    }

    public var id: Int32 { modeID }

    /// IOGraphicsTypes.h 의 kDisplayModeDefaultFlag / kDisplayModeNativeFlag.
    static let defaultFlag: UInt32 = 0x0000_0004
    static let nativeFlag: UInt32 = 0x0200_0000

    public var isHiDPI: Bool { pixelWidth > width || pixelHeight > height }
    /// 시스템이 이 디스플레이에 기본으로 고르는 모드.
    public var isDefault: Bool { ioFlags & Self.defaultFlag != 0 }
    /// 패널의 원래 픽셀 수와 같은 모드.
    public var isNative: Bool { ioFlags & Self.nativeFlag != 0 }

    /// 0.01Hz 단위로 반올림한 주사율 (59.94 와 60 은 다른 모드로 본다).
    public var refreshKey: Int { Int((refreshRate * 100).rounded()) }

    /// 같은 모양으로 보이는 모드를 하나로 합칠 때 쓰는 열쇠 (색 깊이·내부 ID 차이는 무시).
    public struct Key: Hashable, Sendable {
        public let width, height, pixelWidth, pixelHeight, refresh: Int
    }

    /// 같은 해상도인지 (포인트·픽셀 크기가 같음 → HiDPI 여부도 같음). 주사율은 보지 않는다.
    public func hasSameResolution(as other: DisplayMode) -> Bool {
        width == other.width && height == other.height && pixelWidth == other.pixelWidth && pixelHeight == other.pixelHeight
    }

    public var key: Key {
        Key(width: width, height: height, pixelWidth: pixelWidth, pixelHeight: pixelHeight, refresh: refreshKey)
    }

    /// "1512 × 982"
    public var resolutionText: String { "\(width) × \(height)" }

    /// "120Hz" / "59.94Hz" (주사율을 모르면 nil).
    public var refreshText: String? { Self.refreshText(refreshKey) }

    static func refreshText(_ key: Int) -> String? {
        guard key > 0 else { return nil }
        if key % 100 == 0 { return "\(key / 100)Hz" }
        return String(format: "%.2fHz", Double(key) / 100)
            .replacingOccurrences(of: "0Hz", with: "Hz")
    }

    /// "1512 × 982 · HiDPI · 120Hz"
    public var summary: String {
        var parts = [resolutionText]
        if isHiDPI { parts.append("HiDPI") }
        if let refreshText { parts.append(refreshText) }
        return parts.joined(separator: " · ")
    }
}

/// 목록에서 보일 모드 종류.
public enum DisplayModeFilter: String, CaseIterable, Identifiable, Sendable {
    case all, hiDPI, standard

    public var id: String { rawValue }
    public var title: String {
        switch self {
        case .all: "전체"
        case .hiDPI: "HiDPI"
        case .standard: "일반"
        }
    }

    func includes(_ mode: DisplayMode) -> Bool {
        switch self {
        case .all: true
        case .hiDPI: mode.isHiDPI
        case .standard: !mode.isHiDPI
        }
    }
}

/// 모드 목록 정리: 중복 합치기, 정렬, 기본 모드 찾기, 보이는 모드 고르기.
public enum DisplayModeCatalog {
    /// 같은 모양(포인트·픽셀·주사율)의 모드를 하나로 합치고 정렬한다.
    /// 데스크톱에 쓸 수 없는 모드는 빼되 지금 모드는 항상 남긴다.
    public static func merged(_ modes: [DisplayMode], current: DisplayMode? = nil) -> [DisplayMode] {
        var best: [DisplayMode.Key: DisplayMode] = [:]
        for mode in modes where mode.isUsableForDesktopGUI || mode.modeID == current?.modeID {
            if let existing = best[mode.key], !prefers(mode, over: existing, current: current) { continue }
            best[mode.key] = mode
        }
        if let current, best[current.key] == nil { best[current.key] = current }
        // 합친 모드가 기본·원본 표시를 잃지 않게 같은 묶음의 표시를 모은다.
        var flags: [DisplayMode.Key: UInt32] = [:]
        for mode in modes { flags[mode.key, default: 0] |= mode.ioFlags & (DisplayMode.defaultFlag | DisplayMode.nativeFlag) }
        let result = best.values.map { mode -> DisplayMode in
            var mode = mode
            mode.ioFlags |= flags[mode.key] ?? 0
            return mode
        }
        return sorted(result)
    }

    /// 같은 묶음에서 어느 모드를 대표로 둘지: 지금 모드 > 기본 > 원본 > 작은 ID.
    static func prefers(_ a: DisplayMode, over b: DisplayMode, current: DisplayMode?) -> Bool {
        if let current {
            if a.modeID == current.modeID { return true }
            if b.modeID == current.modeID { return false }
        }
        if a.isUsableForDesktopGUI != b.isUsableForDesktopGUI { return a.isUsableForDesktopGUI }
        if a.isDefault != b.isDefault { return a.isDefault }
        if a.isNative != b.isNative { return a.isNative }
        return a.modeID < b.modeID
    }

    /// 넓은 화면(작업 공간이 많은 것)부터, 같은 크기면 HiDPI 먼저, 주사율 높은 것 먼저.
    public static func sorted(_ modes: [DisplayMode]) -> [DisplayMode] {
        modes.sorted { a, b in
            if a.width != b.width { return a.width > b.width }
            if a.height != b.height { return a.height > b.height }
            if a.isHiDPI != b.isHiDPI { return a.isHiDPI }
            if a.refreshKey != b.refreshKey { return a.refreshKey > b.refreshKey }
            return a.modeID < b.modeID
        }
    }

    /// 시스템 기본 모드: 기본 표시가 있는 모드 → 없으면 원본 해상도 모드 → 없으면 nil.
    /// 여럿이면 HiDPI·높은 주사율을 고른다.
    public static func defaultMode(in modes: [DisplayMode]) -> DisplayMode? {
        let ranked = sorted(modes).sorted { a, b in
            if a.isHiDPI != b.isHiDPI { return a.isHiDPI }
            return a.refreshKey > b.refreshKey
        }
        return ranked.first(where: \.isDefault) ?? ranked.first(where: \.isNative)
    }

    /// 목록에 나오는 주사율 (높은 것부터, 0.01Hz 단위 열쇠).
    public static func refreshRates(in modes: [DisplayMode]) -> [Int] {
        Array(Set(modes.map(\.refreshKey))).sorted(by: >)
    }

    /// 종류·주사율로 거른 목록. 지금 모드는 거르는 조건과 상관없이 늘 남긴다.
    public static func visible(_ modes: [DisplayMode], filter: DisplayModeFilter, refresh: Int?,
                               current: DisplayMode?) -> [DisplayMode] {
        modes.filter { mode in
            if mode.modeID == current?.modeID { return true }
            guard filter.includes(mode) else { return false }
            if let refresh, mode.refreshKey != refresh { return false }
            return true
        }
    }

    /// 다시 읽은 목록에서 같은 모드를 찾는다 (ID 가 같으면 그것, 아니면 같은 모양).
    public static func find(_ mode: DisplayMode, in modes: [DisplayMode]) -> DisplayMode? {
        modes.first { $0.modeID == mode.modeID } ?? modes.first { $0.key == mode.key }
    }

    /// 이 디스플레이에 HiDPI 모드와 일반 모드가 함께 있는지 (종류 고르기를 보일지).
    public static func hasBothKinds(_ modes: [DisplayMode]) -> Bool {
        modes.contains(where: \.isHiDPI) && modes.contains { !$0.isHiDPI }
    }

    // MARK: 주사율 바꾸기

    /// 주사율 고르기 항목 하나.
    public struct RefreshOption: Hashable, Sendable, Identifiable {
        /// 0.01Hz 단위 열쇠.
        public let rate: Int
        /// 지금 해상도에서 바로 쓸 수 있는지 (아니면 다른 해상도로 바꿔야 함).
        public let isAvailableHere: Bool
        public var id: Int { rate }
    }

    /// 주사율을 골랐을 때 할 일.
    public enum RefreshResolution: Equatable, Sendable {
        /// 이미 그 주사율이다.
        case alreadyCurrent
        /// 지금 해상도의 그 주사율 모드로 바꾸면 된다.
        case apply(DisplayMode)
        /// 지금 해상도에는 그 주사율이 없다. `maxHere` 는 지금 해상도의 가장 높은 주사율,
        /// `alternatives` 는 그 주사율을 쓸 수 있는 다른 해상도 모드 (정렬된 순서).
        case unavailable(maxHere: Int?, alternatives: [DisplayMode])
    }

    /// 지금 해상도(같은 포인트·픽셀 크기)에서 쓸 수 있는 주사율.
    public static func refreshRates(atResolutionOf current: DisplayMode, in modes: [DisplayMode]) -> [Int] {
        var rates = Set(modes.filter { $0.hasSameResolution(as: current) }.map(\.refreshKey))
        rates.insert(current.refreshKey)
        return rates.sorted(by: >)
    }

    /// 주사율 고르기 항목: 모든 주사율(높은 것부터)과 지금 해상도에서 쓸 수 있는지.
    public static func refreshOptions(in modes: [DisplayMode], current: DisplayMode?) -> [RefreshOption] {
        let here = current.map { Set(refreshRates(atResolutionOf: $0, in: modes)) }
        return refreshRates(in: modes).map { RefreshOption(rate: $0, isAvailableHere: here?.contains($0) ?? true) }
    }

    /// 주사율을 골랐을 때: 지금 해상도에 그 주사율이 있으면 그 모드, 없으면 그 주사율이 있는 해상도 목록.
    public static func resolveRefresh(_ rate: Int, in modes: [DisplayMode], current: DisplayMode?) -> RefreshResolution {
        guard let current else { return .unavailable(maxHere: nil, alternatives: Self.modes(withRefresh: rate, in: modes)) }
        if current.refreshKey == rate { return .alreadyCurrent }
        if let match = modes.first(where: { $0.hasSameResolution(as: current) && $0.refreshKey == rate }) {
            return .apply(match)
        }
        return .unavailable(maxHere: refreshRates(atResolutionOf: current, in: modes).first,
                            alternatives: Self.modes(withRefresh: rate, in: modes))
    }

    /// 그 주사율을 쓰는 모드 (정렬된 순서 유지).
    public static func modes(withRefresh rate: Int, in modes: [DisplayMode]) -> [DisplayMode] {
        modes.filter { $0.refreshKey == rate }
    }
}
