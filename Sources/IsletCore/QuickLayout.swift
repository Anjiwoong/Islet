import SwiftUI

/// 메뉴바 패널·아일랜드 도구 탭에 놓을 수 있는 타일.
public enum QuickTile: String, Codable, CaseIterable, Sendable {
    case keepAwake, clipboard, shelf, keyboardClean, inputSource, uninstaller, appSettings, settings, systemStatus, appVolume, colorPicker, microphone, display, search

    public var title: String {
        switch self {
        case .keepAwake: "잠자기 방지"
        case .clipboard: "클립보드 기록"
        case .shelf: "파일 보관함"
        case .keyboardClean: "키보드 청소"
        case .inputSource: "입력기 전환"
        case .uninstaller: "앱 삭제"
        case .appSettings: "앱별 설정"
        case .settings: "설정"
        case .systemStatus: "시스템 상태"
        case .appVolume: "앱별 볼륨"
        case .colorPicker: "색상 추출"
        case .microphone: "마이크"
        case .display: "디스플레이"
        case .search: "검색창"
        }
    }

    public var summary: String {
        switch self {
        case .keepAwake: "시간을 골라 켜고 남은 시간 보기"
        case .clipboard: "복사 기록 팝업 열기 (단축키와 같음)"
        case .shelf: "보관 중인 파일 수, 눌러서 보관함 열기"
        case .keyboardClean: "키보드를 잠시 잠그고 닦기"
        case .inputSource: "한·영 입력기 바로 바꾸기"
        case .uninstaller: "앱 삭제 화면 열기"
        case .appSettings: "앱별 단축키·입력기 설정 열기"
        case .settings: "Islet 설정 열기"
        case .systemStatus: "CPU·메모리·네트워크·디스크·배터리 (열었을 때만 측정)"
        case .appVolume: "재생 중인 앱마다 볼륨·음소거"
        case .colorPicker: "화면에서 색을 골라 코드 복사 (단축키와 같음)"
        case .microphone: "입력 장치 음소거 끄고 켜기 (단축키와 같음)"
        case .display: "디스플레이마다 해상도·HiDPI 바꾸기"
        case .search: "앱·파일·계산·명령 검색창 열기 (단축키와 같음)"
        }
    }

    public var symbol: String {
        switch self {
        case .keepAwake: "cup.and.saucer.fill"
        case .clipboard: "doc.on.clipboard"
        case .shelf: "tray.full.fill"
        case .keyboardClean: "keyboard"
        case .inputSource: "globe"
        case .uninstaller: "trash"
        case .appSettings: "square.grid.2x2"
        case .settings: "gearshape.fill"
        case .systemStatus: "gauge.with.dots.needle.67percent"
        case .appVolume: "speaker.wave.2.circle.fill"
        case .colorPicker: "eyedropper"
        case .microphone: "mic.fill"
        case .display: "display"
        case .search: "magnifyingglass"
        }
    }

    public var tint: Color {
        switch self {
        case .keepAwake: .orange
        case .clipboard: .purple
        case .shelf: .cyan
        case .keyboardClean: .teal
        case .inputSource: .indigo
        case .uninstaller: .red
        case .appSettings: .blue
        case .settings: .gray
        case .systemStatus: .green
        case .appVolume: .pink
        case .colorPicker: .mint
        case .microphone: .red
        case .display: .blue
        case .search: .indigo
        }
    }

    /// 아일랜드 도구 탭에 놓을 수 있는 타일 (보관함은 아일랜드에 따로 탭이 있다).
    public static let notchCandidates: [QuickTile] = [.keepAwake, .clipboard, .keyboardClean, .inputSource, .uninstaller, .appSettings, .settings,
                                                      .systemStatus, .colorPicker, .microphone, .display, .search]
    /// 메뉴바 패널에 놓을 수 있는 타일 (설정·업데이트 확인·종료는 패널 아래 줄에 항상 있다).
    public static let panelCandidates: [QuickTile] = [.keepAwake, .clipboard, .shelf, .keyboardClean, .inputSource, .uninstaller, .appSettings,
                                                      .systemStatus, .appVolume, .colorPicker, .microphone, .display, .search]
}

/// 펼친 아일랜드의 화면. 펼친 패널 둘레에 동그란 버튼으로 놓이며, 눌러서 패널 안 화면을 바꾼다.
public enum IslandTabKind: String, Codable, CaseIterable, Sendable {
    case music, tools, shelf, screenshots, downloads, alerts, system

    public var title: String {
        switch self {
        case .music: "음악"
        case .tools: "도구"
        case .shelf: "보관함"
        case .screenshots: "스크린샷"
        case .downloads: "받은 파일"
        case .alerts: "알림"
        case .system: "시스템"
        }
    }

    public var symbol: String {
        switch self {
        case .music: "music.note"
        case .tools: "square.grid.2x2.fill"
        case .shelf: "tray.full.fill"
        case .screenshots: "camera.viewfinder"
        case .downloads: "arrow.down.circle.fill"
        case .alerts: "bell.fill"
        case .system: "gauge.with.dots.needle.67percent"
        }
    }

    /// 보일 내용이 있을 때만 나타나는 화면 (찍은 스크린샷·받은 파일·받은 알림이 있을 때).
    public var isConditional: Bool { self == .screenshots || self == .downloads || self == .alerts }
}

/// 펼친 아일랜드의 화면 버튼을 패널 둘레 어디에 둘지.
public enum IslandButtonPlacement: String, Codable, CaseIterable, Sendable {
    /// 패널 아래 둘레에 한 줄로.
    case bottom
    /// 패널 왼쪽·오른쪽 옆에 나눠 세로로.
    case sides

    public var title: String {
        switch self {
        case .bottom: "아래 둘레"
        case .sides: "양옆 둘레"
        }
    }
}

/// 순서가 있는 켜기/끄기 목록 (순수 값 — 테스트 대상).
public struct LayoutList<ID: Hashable & Codable & Sendable>: Codable, Equatable, Sendable {
    public struct Entry: Codable, Equatable, Sendable {
        public var id: ID
        public var enabled: Bool
        public init(id: ID, enabled: Bool) { self.id = id; self.enabled = enabled }
    }

    public private(set) var entries: [Entry]

    public init(_ entries: [Entry]) { self.entries = entries }

    /// 켠 것만, 순서대로.
    public var enabledIDs: [ID] { entries.filter(\.enabled).map(\.id) }

    public func isEnabled(_ id: ID) -> Bool { entries.first { $0.id == id }?.enabled ?? false }

    public mutating func setEnabled(_ enabled: Bool, _ id: ID) {
        guard let i = entries.firstIndex(where: { $0.id == id }) else { return }
        entries[i].enabled = enabled
    }

    /// `id` 를 `target` 자리로 옮긴다 (끌어서 놓기).
    public mutating func move(_ id: ID, to target: ID) {
        guard id != target, let from = entries.firstIndex(where: { $0.id == id }),
              let to = entries.firstIndex(where: { $0.id == target }) else { return }
        let entry = entries.remove(at: from)
        entries.insert(entry, at: to)
    }

    public mutating func move(fromOffsets source: IndexSet, toOffset destination: Int) {
        let moving = source.map { entries[$0] }
        var rest = entries.enumerated().filter { !source.contains($0.offset) }.map(\.element)
        let adjusted = destination - source.filter { $0 < destination }.count
        rest.insert(contentsOf: moving, at: min(max(adjusted, 0), rest.count))
        entries = rest
    }

    /// 저장된 목록을 지금 고를 수 있는 항목(`candidates`)에 맞춘다:
    /// 모르는 항목은 버리고, 새로 생긴 항목은 기본값 목록의 켜짐 여부대로 끝에 붙인다.
    public func normalized(candidates: [ID], defaults: LayoutList<ID>) -> LayoutList<ID> {
        var seen = Set<ID>()
        var result = entries.filter { candidates.contains($0.id) && seen.insert($0.id).inserted }
        for id in candidates where !seen.contains(id) {
            result.append(Entry(id: id, enabled: defaults.isEnabled(id)))
        }
        return LayoutList(result)
    }
}

/// 노치(아일랜드) 도구 탭·탭 순서와 메뉴바 패널 구성. 변경 즉시 저장되고 화면에 바로 반영된다.
@MainActor
public final class QuickLayoutStore: ObservableObject {
    public static let shared = QuickLayoutStore()

    public struct Values: Codable, Equatable, Sendable {
        public var notchTiles: LayoutList<QuickTile>
        public var panelTiles: LayoutList<QuickTile>
        public var islandTabs: LayoutList<IslandTabKind>
        /// 화면 버튼 위치.
        public var buttonPlacement: IslandButtonPlacement = .bottom

        public init(notchTiles: LayoutList<QuickTile>, panelTiles: LayoutList<QuickTile>, islandTabs: LayoutList<IslandTabKind>,
                    buttonPlacement: IslandButtonPlacement = .bottom) {
            self.notchTiles = notchTiles
            self.panelTiles = panelTiles
            self.islandTabs = islandTabs
            self.buttonPlacement = buttonPlacement
        }

        // 새 항목이 생겨도 예전 저장값이 초기화되지 않도록 없는 키는 기본값으로 읽는다.
        public init(from decoder: Decoder) throws {
            let c = try decoder.container(keyedBy: CodingKeys.self)
            notchTiles = try c.decode(LayoutList<QuickTile>.self, forKey: .notchTiles)
            panelTiles = try c.decode(LayoutList<QuickTile>.self, forKey: .panelTiles)
            islandTabs = try c.decode(LayoutList<IslandTabKind>.self, forKey: .islandTabs)
            buttonPlacement = (try? c.decodeIfPresent(IslandButtonPlacement.self, forKey: .buttonPlacement)) ?? .bottom
        }

        /// 기본 구성: 자주 누르는 것만. 입력기·앱 삭제 등은 꺼 두고 설정에서 켤 수 있다.
        public static let defaults = Values(
            notchTiles: LayoutList([.init(id: .keepAwake, enabled: true), .init(id: .clipboard, enabled: true),
                                    .init(id: .keyboardClean, enabled: true), .init(id: .inputSource, enabled: false),
                                    .init(id: .uninstaller, enabled: false), .init(id: .appSettings, enabled: false),
                                    .init(id: .settings, enabled: false), .init(id: .systemStatus, enabled: false),
                                    .init(id: .colorPicker, enabled: false), .init(id: .microphone, enabled: false),
                                    .init(id: .display, enabled: false), .init(id: .search, enabled: false)]),
            panelTiles: LayoutList([.init(id: .keepAwake, enabled: true), .init(id: .clipboard, enabled: true),
                                    .init(id: .shelf, enabled: true), .init(id: .keyboardClean, enabled: true),
                                    .init(id: .inputSource, enabled: false), .init(id: .uninstaller, enabled: false),
                                    .init(id: .appSettings, enabled: false), .init(id: .systemStatus, enabled: false),
                                    .init(id: .appVolume, enabled: false), .init(id: .colorPicker, enabled: false),
                                    .init(id: .microphone, enabled: false), .init(id: .display, enabled: false),
                                    .init(id: .search, enabled: false)]),
            islandTabs: LayoutList([.init(id: .music, enabled: true), .init(id: .tools, enabled: true), .init(id: .shelf, enabled: true),
                                    .init(id: .screenshots, enabled: true), .init(id: .downloads, enabled: true), .init(id: .alerts, enabled: true),
                                    .init(id: .system, enabled: false)]))

        func normalized() -> Values {
            let d = Values.defaults
            return Values(notchTiles: notchTiles.normalized(candidates: QuickTile.notchCandidates, defaults: d.notchTiles),
                          panelTiles: panelTiles.normalized(candidates: QuickTile.panelCandidates, defaults: d.panelTiles),
                          islandTabs: islandTabs.normalized(candidates: IslandTabKind.allCases, defaults: d.islandTabs),
                          buttonPlacement: buttonPlacement)
        }
    }

    @Published public var values: Values {
        didSet {
            guard values != oldValue else { return }
            storage.save(values)
        }
    }

    private let storage: CodableDefaults<Values>

    public init(defaults: UserDefaults = .standard, key: String = "layout.v1") {
        storage = CodableDefaults(key: key, defaults: defaults)
        values = (storage.load() ?? Values.defaults).normalized()
    }

    public func resetNotch() {
        values.notchTiles = Values.defaults.notchTiles
        values.islandTabs = Values.defaults.islandTabs
        values.buttonPlacement = Values.defaults.buttonPlacement
    }

    public func resetPanel() {
        values.panelTiles = Values.defaults.panelTiles
    }

    /// 늘 보이는 아일랜드 탭(스크린샷처럼 있을 때만 보이는 탭 제외)은 하나 이상 켜져 있어야 한다.
    public func setTab(_ tab: IslandTabKind, enabled: Bool) {
        if !enabled && values.islandTabs.enabledIDs.filter({ !$0.isConditional }) == [tab] { return }
        values.islandTabs.setEnabled(enabled, tab)
    }
}

/// 타일 목록을 화면 줄로 나누는 규칙 (순수 로직 — 테스트 대상).
public enum QuickTileGrouping {
    /// 메뉴바 패널: 잠자기 방지는 한 줄 전체, 나머지는 두 개씩.
    public enum PanelRow: Hashable, Sendable {
        case wide(QuickTile)
        case pair([QuickTile])
    }

    public static func panelRows(_ tiles: [QuickTile]) -> [PanelRow] {
        var rows: [PanelRow] = []
        var pending: [QuickTile] = []
        for tile in tiles {
            if tile == .keepAwake {
                if !pending.isEmpty { rows.append(.pair(pending)); pending = [] }
                rows.append(.wide(tile))
            } else {
                pending.append(tile)
                if pending.count == 2 { rows.append(.pair(pending)); pending = [] }
            }
        }
        if !pending.isEmpty { rows.append(.pair(pending)) }
        return rows
    }

    /// 아일랜드 도구 탭: 잠자기 방지는 큰 카드, 나머지는 위아래 두 개씩 한 칸.
    public enum NotchSegment: Hashable, Sendable {
        case card
        case column([QuickTile])
    }

    public static func notchSegments(_ tiles: [QuickTile]) -> [NotchSegment] {
        var result: [NotchSegment] = []
        var pending: [QuickTile] = []
        func flush() {
            while !pending.isEmpty {
                result.append(.column(Array(pending.prefix(2))))
                pending.removeFirst(min(2, pending.count))
            }
        }
        for tile in tiles {
            if tile == .keepAwake { flush(); result.append(.card) } else { pending.append(tile) }
        }
        flush()
        return result
    }
}
