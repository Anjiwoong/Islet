import AppKit
import SwiftUI
import IsletCore

/// 설정 '노치 구성' · '메뉴바 구성' 페이지. 타일을 켜고 끄고 끌어서 순서를 바꾸면 바로 반영되고 재시작 후에도 유지된다.
@MainActor
final class LayoutFeature: IsletFeature {
    enum Kind { case notch, menuBar }

    let kind: Kind
    private let preview: () -> AnyView

    init(kind: Kind, preview: @escaping () -> AnyView) {
        self.kind = kind
        self.preview = preview
    }

    var id: String { kind == .notch ? "notchLayout" : "menuBarLayout" }
    var title: String { kind == .notch ? "노치 구성" : "메뉴바 구성" }
    var systemImage: String { kind == .notch ? "rectangle.topthird.inset.filled" : "menubar.rectangle" }

    func makeSettingsView() -> AnyView {
        switch kind {
        case .notch: AnyView(NotchLayoutView(layout: .shared, preview: preview))
        case .menuBar: AnyView(MenuBarLayoutView(layout: .shared, preview: preview))
        }
    }
}

// MARK: - 노치 구성

struct NotchLayoutView: View {
    @ObservedObject var layout: QuickLayoutStore
    let preview: () -> AnyView

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 18) {
                Text("노치에 마우스를 올리면 펼쳐지는 아일랜드 둘레의 화면 버튼과 '도구' 화면의 타일을 고릅니다. 끌어서 순서를 바꿀 수 있고, 바꾸면 바로 반영됩니다.")
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)

                // 실시간 미리보기: 실제 아일랜드와 같은 뷰 (접힘 · 알림 날개 · 펼친 탭)
                preview()

                LayoutGroup(title: "펼친 아일랜드 화면 버튼",
                            footer: "펼친 패널 둘레에 동그란 버튼으로 이 순서대로 놓이고, 눌러서 패널 안 화면을 바꿉니다. 스크린샷·알림은 담긴 것이 있을 때만 보입니다. 늘 보이는 화면은 하나 이상 켜 두어야 합니다.") {
                    ReorderableRows(entries: layout.values.islandTabs.entries.map(\.id),
                                    isEnabled: { layout.values.islandTabs.isEnabled($0) },
                                    setEnabled: { layout.setTab($1, enabled: $0) },
                                    move: { layout.values.islandTabs.move($0, to: $1) }) { tab in
                        RowLabel(symbol: tab.symbol, tint: Color(white: 0.15), title: tab.title, summary: Self.summary(tab))
                    }
                    Divider().padding(.leading, 40)
                    HStack(spacing: 10) {
                        Image(systemName: "circle.grid.cross").foregroundStyle(.secondary).frame(width: 18)
                        Text("버튼 위치")
                        Spacer(minLength: 8)
                        Picker("버튼 위치", selection: $layout.values.buttonPlacement) {
                            ForEach(IslandButtonPlacement.allCases, id: \.self) { Text($0.title).tag($0) }
                        }
                        .pickerStyle(.segmented).labelsHidden().fixedSize()
                    }
                    .padding(.horizontal, 10)
                    .padding(.vertical, 7)
                }

                LayoutGroup(title: "도구 탭 타일", footer: "잠자기 방지는 왼쪽 큰 카드로, 나머지는 두 줄씩 칸을 채웁니다. 너무 많이 켜면 타일이 좁아집니다 (권장: 3~5개).") {
                    ReorderableRows(entries: layout.values.notchTiles.entries.map(\.id),
                                    isEnabled: { layout.values.notchTiles.isEnabled($0) },
                                    setEnabled: { layout.values.notchTiles.setEnabled($0, $1) },
                                    move: { layout.values.notchTiles.move($0, to: $1) }) { tile in
                        RowLabel(symbol: tile.symbol, tint: tile.tint, title: tile.title, summary: tile.summary)
                    }
                }

                HStack {
                    Spacer()
                    Button("기본값으로 되돌리기") { layout.resetNotch() }
                        .disabled(layout.values.notchTiles == QuickLayoutStore.Values.defaults.notchTiles
                                  && layout.values.islandTabs == QuickLayoutStore.Values.defaults.islandTabs
                                  && layout.values.buttonPlacement == QuickLayoutStore.Values.defaults.buttonPlacement)
                }
            }
            .padding(20)
        }
    }

    static func summary(_ tab: IslandTabKind) -> String {
        switch tab {
        case .music: "지금 재생 중인 곡과 재생 컨트롤"
        case .tools: "아래에서 고른 도구 타일"
        case .shelf: "노치로 끌어 온 파일 (설정 › 아일랜드에서 보관함을 켰을 때)"
        case .screenshots: "최근 스크린샷 (찍은 것이 있을 때만 보임)"
        case .downloads: "다운로드 폴더에 새로 받은 파일 (설정 › 받은 파일을 켜고 받은 것이 있을 때만 보임)"
        case .alerts: "받은 다른 앱 알림을 앱별로 (받은 것이 있을 때만 보임)"
        case .system: "CPU·메모리·네트워크·디스크·배터리 (보는 동안만 측정)"
        }
    }
}

// MARK: - 메뉴바 구성

struct MenuBarLayoutView: View {
    @ObservedObject var layout: QuickLayoutStore
    let preview: () -> AnyView

    var body: some View {
        HStack(alignment: .top, spacing: 18) {
            ScrollView {
                VStack(alignment: .leading, spacing: 18) {
                    Text("메뉴바의 Islet 아이콘을 누르면 열리는 패널에 놓을 타일을 고릅니다. 끌어서 순서를 바꿀 수 있고, 바꾸면 바로 반영됩니다.")
                        .foregroundStyle(.secondary)
                        .fixedSize(horizontal: false, vertical: true)
                    LayoutGroup(title: "패널 타일", footer: "잠자기 방지는 한 줄 전체, 나머지는 두 개씩 놓입니다. 설정 · 업데이트 확인 · 종료는 패널 아래에 항상 있습니다.") {
                        ReorderableRows(entries: layout.values.panelTiles.entries.map(\.id),
                                        isEnabled: { layout.values.panelTiles.isEnabled($0) },
                                        setEnabled: { layout.values.panelTiles.setEnabled($0, $1) },
                                        move: { layout.values.panelTiles.move($0, to: $1) }) { tile in
                            RowLabel(symbol: tile.symbol, tint: tile.tint, title: tile.title, summary: tile.summary)
                        }
                    }
                    HStack {
                        Spacer()
                        Button("기본값으로 되돌리기") { layout.resetPanel() }
                            .disabled(layout.values.panelTiles == QuickLayoutStore.Values.defaults.panelTiles)
                    }
                }
                .padding(.leading, 20)
                .padding(.vertical, 20)
            }
            // 실시간 미리보기: 메뉴바 아이콘 아래로 열린 실제 패널 (같은 뷰).
            MenuBarPanelPreview(panel: preview)
            .padding(.top, 20)
            .padding(.trailing, 20)
        }
    }
}

// MARK: - 공용 행

/// 설정 '묶음' 상자 (제목 · 행들 · 설명).
struct LayoutGroup<Content: View>: View {
    let title: String
    let footer: String
    @ViewBuilder var content: Content

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            Text(title).font(.headline).padding(.leading, 4)
            VStack(spacing: 0) { content }
                .background(Color(nsColor: .controlBackgroundColor).opacity(0.7), in: RoundedRectangle(cornerRadius: 10, style: .continuous))
                .overlay(RoundedRectangle(cornerRadius: 10, style: .continuous).strokeBorder(.separator.opacity(0.6), lineWidth: 0.5))
            Text(footer).font(.caption).foregroundStyle(.secondary).padding(.leading, 4)
                .fixedSize(horizontal: false, vertical: true)
        }
    }
}

/// 끌어서 순서를 바꾸고 스위치로 켜고 끄는 행 목록.
struct ReorderableRows<ID: Hashable & RawRepresentable, Label: View>: View where ID.RawValue == String {
    let entries: [ID]
    let isEnabled: (ID) -> Bool
    let setEnabled: (Bool, ID) -> Void
    let move: (ID, ID) -> Void
    @ViewBuilder let label: (ID) -> Label
    @State private var dropTarget: ID?

    var body: some View {
        ForEach(Array(entries.enumerated()), id: \.element) { index, id in
            if index > 0 { Divider().padding(.leading, 40) }
            let on = isEnabled(id)
            HStack(spacing: 10) {
                Image(systemName: "line.3.horizontal")
                    .foregroundStyle(.tertiary)
                    .frame(width: 18)
                    .help("끌어서 순서 바꾸기")
                label(id).opacity(on ? 1 : 0.5)
                Spacer(minLength: 8)
                Toggle("", isOn: Binding(get: { on }, set: { setEnabled($0, id) }))
                    .toggleStyle(.switch).labelsHidden().controlSize(.small)
            }
            .padding(.horizontal, 10)
            .padding(.vertical, 7)
            .contentShape(Rectangle())
            .background(alignment: .top) {
                if dropTarget == id { Rectangle().fill(Color.accentColor).frame(height: 2) }
            }
            .draggable(id.rawValue) {
                label(id).padding(8).background(.regularMaterial, in: RoundedRectangle(cornerRadius: 8))
            }
            .dropDestination(for: String.self) { items, _ in
                guard let raw = items.first, let dragged = ID(rawValue: raw), entries.contains(dragged) else { return false }
                // 드롭 처리 중에 바꾸면 목록이 바로 다시 그려지지 않는 경우가 있어 다음 런루프에서 옮긴다.
                DispatchQueue.main.async {
                    withAnimation(.easeInOut(duration: 0.18)) { move(dragged, id) }
                }
                dropTarget = nil
                return true
            } isTargeted: { targeted in
                if targeted { dropTarget = id } else if dropTarget == id { dropTarget = nil }
            }
        }
    }
}

struct RowLabel: View {
    let symbol: String
    let tint: Color
    let title: String
    let summary: String

    var body: some View {
        HStack(spacing: 10) {
            SettingsIcon(symbol: symbol, tint: tint, size: 24)
            VStack(alignment: .leading, spacing: 1) {
                Text(title)
                Text(summary).font(.caption).foregroundStyle(.secondary).lineLimit(1)
            }
        }
    }
}

/// 메뉴바 한 조각 + 아이콘 아래로 열린 패널. 실제 패널 뷰를 그대로 줄여 그린다 (누르면 동작하지 않음).
struct MenuBarPanelPreview: View {
    let panel: () -> AnyView
    static let scale: CGFloat = 0.82

    var body: some View {
        VStack(alignment: .trailing, spacing: 6) {
            HStack(spacing: 10) {
                Spacer(minLength: 0)
                Image(nsImage: StatusIcon.image(.normal))
                    .renderingMode(.template)
                    .padding(.horizontal, 6).padding(.vertical, 2)
                    .background(Color.primary.opacity(0.15), in: RoundedRectangle(cornerRadius: 5))
                Image(systemName: "wifi")
                Image(systemName: "battery.75percent")
                Text("오후 3:24")
            }
            .font(.system(size: 11.5))
            .foregroundStyle(.secondary)
            .padding(.horizontal, 12)
            .frame(height: 24)
            .background(.bar)
            ScaledToFit(scale: Self.scale) {
                panel()
                    .allowsHitTesting(false)
                    .background(.regularMaterial, in: RoundedRectangle(cornerRadius: 16, style: .continuous))
                    .overlay(RoundedRectangle(cornerRadius: 16, style: .continuous).strokeBorder(.separator, lineWidth: 0.5))
                    .shadow(color: .black.opacity(0.15), radius: 8, y: 3)
            }
            .padding(.trailing, 8)
            Text("실시간 미리보기").font(.caption2).foregroundStyle(.secondary)
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(.leading, 10).padding(.bottom, 6)
        }
        .frame(width: 320 * Self.scale + 30)
        .background(LinearGradient(colors: [Color(nsColor: .controlAccentColor).opacity(0.28), Color(nsColor: .controlAccentColor).opacity(0.06)],
                                   startPoint: .top, endPoint: .bottom))
        .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
        .overlay(RoundedRectangle(cornerRadius: 12, style: .continuous).strokeBorder(.separator, lineWidth: 0.5))
    }
}

/// 자식을 원래 크기로 그린 뒤 줄이고, 줄인 크기만큼만 자리를 차지한다 (scaleEffect 는 자리를 줄이지 않음).
struct ScaledToFit<Content: View>: View {
    let scale: CGFloat
    @ViewBuilder var content: Content

    var body: some View {
        ScaledLayout(scale: scale) {
            content.fixedSize().scaleEffect(scale, anchor: .topLeading)
        }
    }
}

private struct ScaledLayout: Layout {
    let scale: CGFloat

    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        guard let child = subviews.first else { return .zero }
        let size = child.sizeThatFits(.unspecified)
        return CGSize(width: size.width * scale, height: size.height * scale)
    }

    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        subviews.first?.place(at: bounds.origin, anchor: .topLeading, proposal: .unspecified)
    }
}
