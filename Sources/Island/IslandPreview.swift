import SwiftUI
import IsletCore

/// 설정 '노치 구성' 미리보기에서 보여 줄 아일랜드 상태 (순수 값 — 테스트 대상).
public enum IslandPreviewState: Hashable, Sendable {
    case collapsed
    case notification
    case tab(IslandTab)

    public var title: String {
        switch self {
        case .collapsed: "접힘"
        case .notification: "알림"
        case .tab(let tab): tab.title
        }
    }

    /// 고를 수 있는 상태: 접힘 · 알림 날개 · (켠 탭들, 알림 탭 제외).
    public static func choices(tabs: [IslandTab]) -> [IslandPreviewState] {
        [.collapsed, .notification] + tabs.filter { $0 != .alerts }.map(Self.tab)
    }

    /// 탭을 끄거나 순서를 바꿔 지금 상태가 없어졌으면 가장 가까운 것으로.
    public func resolved(in choices: [IslandPreviewState]) -> IslandPreviewState {
        if choices.contains(self) { return self }
        return choices.first { if case .tab = $0 { true } else { false } } ?? .collapsed
    }
}

/// 실제 아일랜드와 같은 뷰(IslandView)로 그리는 실시간 미리보기. 노치 구성을 바꾸면 바로 다시 그려진다.
/// 위의 칩이나 아일랜드 윗줄의 탭을 눌러 상태·탭을 바꿀 수 있고, 타일·버튼은 눌러도 동작하지 않는다.
struct IslandLayoutPreview: View {
    @StateObject private var model: IslandViewModel
    @ObservedObject private var layout: QuickLayoutStore
    @State private var state: IslandPreviewState = .tab(.tools)
    private let sampleEvent = IsletEvent(kind: .volume, symbol: "speaker.wave.2.fill", title: "볼륨", progress: 0.62)
    static let geometry = IslandGeometry(screenFrame: CGRect(x: 0, y: 0, width: 1512, height: 982),
                                         notch: CGSize(width: 185, height: 32), menuBarHeight: 32, placement: .overMenuBar)

    init(nowPlaying: NowPlayingCenter, shelf: ShelfStore, shelfEnabled: Bool, layout: QuickLayoutStore? = nil) {
        let layout = layout ?? .shared
        let model = IslandViewModel(geometry: Self.geometry, nowPlaying: nowPlaying, shelf: shelf, layout: layout)
        model.shelfEnabled = shelfEnabled
        model.isPreview = true
        _model = StateObject(wrappedValue: model)
        self.layout = layout
    }

    var body: some View {
        let choices = IslandPreviewState.choices(tabs: model.tabs)
        let current = state.resolved(in: choices)
        VStack(spacing: 10) {
            HStack(spacing: 4) {
                ForEach(choices, id: \.self) { choice in
                    Button { show(choice) } label: {
                        Text(choice.title)
                            .font(.system(size: 11.5, weight: choice == current ? .semibold : .regular))
                            .padding(.horizontal, 10).padding(.vertical, 4)
                            .foregroundStyle(choice == current ? Color.white : Color.primary)
                            .background(choice == current ? AnyShapeStyle(Color.accentColor) : AnyShapeStyle(.quaternary), in: Capsule())
                            .contentShape(Capsule())
                    }
                    .buttonStyle(.plain)
                    if choice == .notification { Divider().frame(height: 14).padding(.horizontal, 2) }
                }
                Spacer(minLength: 0)
                Text("실시간 미리보기").font(.caption2).foregroundStyle(.secondary)
            }
            desktop
        }
        .onAppear { show(current) }
        .onChange(of: choices) { _, new in show(state.resolved(in: new)) }
        // 아일랜드 윗줄의 탭을 직접 눌러도 위 칩이 따라간다.
        .onChange(of: model.tab) { _, tab in
            if case .tab = state, state != .tab(tab) { state = .tab(tab) }
        }
    }

    /// 화면 맨 위 한 조각: 바탕 + 메뉴바 + 아일랜드. 라이트/다크 설정 배경 모두에 어울리게 시스템 색을 쓴다.
    private var desktop: some View {
        let expandedHeight = Self.geometry.size(for: .expanded).height
        return ZStack(alignment: .top) {
            LinearGradient(colors: [Color(nsColor: .controlAccentColor).opacity(0.28), Color(nsColor: .controlAccentColor).opacity(0.06)],
                           startPoint: .top, endPoint: .bottom)
            Rectangle().fill(.bar).frame(height: Self.geometry.collapsedHeight)
                .overlay(alignment: .leading) {
                    HStack(spacing: 14) {
                        Image(systemName: "apple.logo").font(.system(size: 12, weight: .semibold))
                        Text("Finder").font(.system(size: 12, weight: .semibold))
                        Text("파일").font(.system(size: 12))
                        Text("편집").font(.system(size: 12))
                    }
                    .foregroundStyle(.secondary)
                    .padding(.leading, 14)
                }
                .overlay(alignment: .trailing) {
                    HStack(spacing: 12) {
                        Image(systemName: "wifi")
                        Image(systemName: "battery.75percent")
                        Text("오후 3:24")
                    }
                    .font(.system(size: 11.5))
                    .foregroundStyle(.secondary)
                    .padding(.trailing, 14)
                }
            IslandView(model: model)
                .frame(height: expandedHeight + 8)
        }
        .frame(height: expandedHeight + 22)
        .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
        .overlay(RoundedRectangle(cornerRadius: 12, style: .continuous).strokeBorder(.separator, lineWidth: 0.5))
    }

    private func show(_ choice: IslandPreviewState) {
        state = choice
        switch choice {
        case .collapsed:
            model.event = nil
            model.mode = .collapsed(hasActivity: model.hasCollapsedActivity)
        case .notification:
            model.event = sampleEvent
            model.mode = IslandNotice.mode(for: sampleEvent, collapsedHeight: Self.geometry.collapsedHeight)
        case .tab(let tab):
            model.event = nil
            model.tab = tab
            model.mode = .expanded
        }
    }
}

public extension IslandFeature {
    /// 설정 '노치 구성' 위쪽의 실시간 미리보기.
    func layoutPreview() -> AnyView {
        AnyView(IslandLayoutPreview(nowPlaying: nowPlaying, shelf: shelf, shelfEnabled: settings.values.shelfEnabled))
    }
}
