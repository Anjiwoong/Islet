import SwiftUI
import IsletCore

// 펼친 아일랜드의 [음악 | 도구] 탭 머리줄과 도구 탭. 아일랜드는 항상 검은 바탕(다크)이다.

/// 작은 세그먼트 탭 (펼친 아일랜드 윗줄 왼쪽 날개).
struct IslandTabBar: View {
    @Binding var tab: IslandTab
    let tabs: [IslandTab]
    /// 노치가 낮으면(메뉴바 높이) 아이콘만.
    var compact = false

    var body: some View {
        HStack(spacing: 2) {
            ForEach(tabs, id: \.self) { item in
                Button { tab = item } label: {
                    Group {
                        // 좁은 날개에 맞추기: 선택된 탭만 글자, 나머지는 아이콘만 (탭이 셋이거나 노치가 낮을 때).
                        if compact || (tabs.count > 2 && tab != item) {
                            Image(systemName: item.symbol)
                        } else {
                            Label(item.title, systemImage: item.symbol)
                        }
                    }
                    .lineLimit(1)
                    .fixedSize()
                    .font(.system(size: 11, weight: tab == item ? .semibold : .regular))
                    .foregroundStyle(.white.opacity(tab == item ? 1 : 0.6))
                    .padding(.horizontal, compact ? 7 : 8).padding(.vertical, 3)
                    .background(tab == item ? Color.white.opacity(0.2) : .clear, in: Capsule())
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .help(item.title)
            }
        }
        .padding(2)
        .background(Color.white.opacity(0.1), in: Capsule())
    }
}

/// 펼친 아일랜드 윗줄 오른쪽 날개: 상태 아이콘들.
struct IslandStatusStrip: View {
    @ObservedObject var model: IslandViewModel
    @ObservedObject var tools: QuickTools
    @ObservedObject var nowPlaying: NowPlayingCenter
    @ObservedObject var inbox: NotificationInbox

    var body: some View {
        HStack(spacing: 10) {
            if !inbox.items.isEmpty {
                Label("\(inbox.items.count)", systemImage: "bell.fill")
                    .font(.system(size: 11, weight: .medium).monospacedDigit())
                    .foregroundStyle(.white.opacity(0.75))
                    .help("이번에 받은 알림")
            }
            if tools.keyboardCleanActive {
                Image(systemName: "keyboard.badge.ellipsis").font(.system(size: 12)).foregroundStyle(.orange)
            }
            KeepAwakePill(tools: tools)
            if let music = nowPlaying.info, model.showMusic {
                EqualizerBars(isPlaying: music.isPlaying).frame(width: 14, height: 11)
            }
        }
    }
}

/// 잠자기 방지가 켜져 있을 때만 머리줄 오른쪽에 보이는 남은 시간.
struct KeepAwakePill: View {
    @ObservedObject var tools: QuickTools

    var body: some View {
        if tools.keepAwakeActive {
            TimelineView(.periodic(from: .now, by: 1)) { context in
                Label(tools.keepAwakeShortRemaining(at: context.date), systemImage: "cup.and.saucer.fill")
                    .font(.system(size: 11.5, weight: .medium).monospacedDigit())
                    .foregroundStyle(Color.orange)
            }
            .help("잠자기 방지 켜짐")
        }
    }
}

/// 도구 탭 (넓고 얕게): 설정 › 노치 구성에서 고른 타일을 순서대로.
/// 잠자기 방지는 왼쪽 큰 카드, 나머지는 두 줄씩 칸을 채운다. 기본: 잠자기 방지 | 클립보드 기록 · 키보드 청소.
struct IslandToolsTab: View {
    @ObservedObject var tools: QuickTools
    @ObservedObject var layout = QuickLayoutStore.shared

    var body: some View {
        let tiles = layout.values.notchTiles.enabledIDs
        if tiles.isEmpty {
            Button { tools.openSettings(page: "notchLayout") } label: {
                Text("설정 › 노치 구성에서 도구를 고르세요").font(.system(size: 12)).opacity(0.7)
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
            }
            .buttonStyle(.plain)
        } else {
            HStack(spacing: 8) {
                ForEach(QuickTileGrouping.notchSegments(tiles), id: \.self) { segment in
                    switch segment {
                    case .card:
                        keepAwakeTile.frame(width: tiles.count == 1 ? nil : 236)
                    case .column(let column):
                        VStack(spacing: 8) {
                            ForEach(column, id: \.self) { tile($0) }
                        }
                    }
                }
            }
        }
    }

    @ViewBuilder
    private func tile(_ tile: QuickTile) -> some View {
        switch tile {
        case .keepAwake: keepAwakeTile
        case .inputSource: inputTile
        case .keyboardClean:
            smallTile(tools.keyboardCleanActive ? "청소 중 · 해제" : "키보드 청소",
                      symbol: "keyboard", tint: tools.keyboardCleanActive ? .orange : .teal) { tools.toggleKeyboardClean() }
        case .clipboard:
            smallTile("클립보드 기록", detail: tools.clipboardDetail(emptyText: tools.clipboardShortcut),
                      symbol: tile.symbol, tint: tile.tint) { tools.openClipboard() }
        case .shelf:
            smallTile("보관함", detail: "\(tools.shelfCount)개", symbol: tile.symbol, tint: tile.tint) { tools.openShelf() }
        case .uninstaller: smallTile("앱 삭제", symbol: "trash", tint: .red) { tools.openSettings(page: "uninstaller") }
        case .appSettings: smallTile("앱별 설정", symbol: "square.grid.2x2", tint: .blue) { tools.openSettings(page: "apps") }
        case .settings: smallTile("설정", symbol: "gearshape.fill", tint: .gray) { tools.openSettings() }
        }
    }

    private var keepAwakeTile: some View {
        let on = tools.keepAwakeActive
        return VStack(alignment: .leading, spacing: 0) {
            Button { tools.toggleKeepAwake() } label: {
                HStack(spacing: 8) {
                    IconCircle(symbol: on ? "cup.and.saucer.fill" : "cup.and.saucer", tint: on ? .orange : nil, size: 26)
                    VStack(alignment: .leading, spacing: 0) {
                        Text("잠자기 방지").font(.system(size: 12.5, weight: .semibold))
                        TimelineView(.periodic(from: .now, by: 1)) { context in
                            Text(tools.keepAwakeStatus(at: context.date))
                                .font(.system(size: 11).monospacedDigit()).opacity(0.6)
                        }
                    }
                    Spacer(minLength: 0)
                }
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            Spacer(minLength: 6)
            HStack(spacing: 4) {
                ForEach(tools.keepAwakeDurations) { duration in
                    let selected = on && tools.keepAwakeSelection == duration
                    Button { tools.activateKeepAwake(duration) } label: {
                        Text(duration.title == "무기한" ? "∞" : duration.title)
                            .font(.system(size: 10.5, weight: selected ? .semibold : .regular))
                            .frame(maxWidth: .infinity).padding(.vertical, 3)
                            .foregroundStyle(selected ? Color.white : (on ? Color.black.opacity(0.75) : Color.white.opacity(0.8)))
                            .background(selected ? Color.orange : (on ? Color.black.opacity(0.07) : Color.white.opacity(0.1)), in: Capsule())
                    }
                    .buttonStyle(.plain)
                }
                if on {
                    Button { tools.toggleKeepAwake() } label: {
                        Text("끄기").font(.system(size: 10.5)).padding(.horizontal, 7).padding(.vertical, 3)
                            .foregroundStyle(Color.black.opacity(0.75))
                            .background(Color.black.opacity(0.07), in: Capsule())
                    }
                    .buttonStyle(.plain)
                }
            }
        }
        .padding(10)
        .frame(maxHeight: .infinity, alignment: .top)
        .foregroundStyle(on ? Color.black : Color.white)
        .background(on ? Color.white.opacity(0.92) : Color.white.opacity(0.09), in: RoundedRectangle(cornerRadius: 14, style: .continuous))
    }

    private var inputTile: some View {
        Button { tools.toggleInputSource() } label: {
            HStack(spacing: 8) {
                Text(tools.inputSourceLabel)
                    .font(.system(size: 13, weight: .bold))
                    .frame(width: 26, height: 26)
                    .background(Color.indigo, in: Circle())
                VStack(alignment: .leading, spacing: 0) {
                    Text("입력기").font(.system(size: 12, weight: .semibold))
                    Text("눌러서 전환").font(.system(size: 10)).opacity(0.6)
                }
                Spacer(minLength: 0)
            }
            .tileStyle()
        }
        .buttonStyle(.plain)
        .help(tools.inputSourceName)
    }

    private func smallTile(_ title: String, detail: String? = nil, symbol: String, tint: Color, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            HStack(spacing: 8) {
                IconCircle(symbol: symbol, tint: tint, size: 26)
                VStack(alignment: .leading, spacing: 0) {
                    Text(title).font(.system(size: 12, weight: .semibold)).lineLimit(1)
                    if let detail { Text(detail).font(.system(size: 10)).opacity(0.6).lineLimit(1) }
                }
                Spacer(minLength: 0)
            }
            .tileStyle()
        }
        .buttonStyle(.plain)
    }
}

/// 알림 탭: 이번에 받은 다른 앱 알림 (누르면 그 앱 열기).
struct IslandAlertsTab: View {
    @ObservedObject var inbox: NotificationInbox

    var body: some View {
        ScrollView(.vertical, showsIndicators: false) {
            VStack(spacing: 6) {
                ForEach(inbox.items) { item in
                    Button { NotificationInbox.open(item) } label: {
                        HStack(spacing: 10) {
                            Group {
                                if let bid = item.appBundleIdentifier, let icon = IslandAppIcons.icon(for: bid) {
                                    Image(nsImage: icon).resizable()
                                } else {
                                    Image(systemName: "app.badge").resizable().scaledToFit().padding(4)
                                }
                            }
                            .frame(width: 26, height: 26)
                            VStack(alignment: .leading, spacing: 1) {
                                HStack(spacing: 6) {
                                    Text(item.title).font(.system(size: 12, weight: .semibold)).lineLimit(1)
                                    Spacer(minLength: 4)
                                    Text(item.date, style: .time).font(.system(size: 10)).opacity(0.5)
                                }
                                Text(item.message.isEmpty ? item.appName : item.message)
                                    .font(.system(size: 11)).opacity(0.7).lineLimit(1).truncationMode(.tail)
                            }
                        }
                        .padding(.horizontal, 10).padding(.vertical, 6)
                        .background(Color.white.opacity(0.09), in: RoundedRectangle(cornerRadius: 12, style: .continuous))
                        .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                }
            }
        }
        .overlay(alignment: .topTrailing) {
            if inbox.items.isEmpty {
                Text("받은 알림 없음").font(.system(size: 12)).opacity(0.6).frame(maxWidth: .infinity, maxHeight: .infinity)
            }
        }
    }
}

private extension View {
    func tileStyle() -> some View {
        padding(.horizontal, 9)
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .background(Color.white.opacity(0.09), in: RoundedRectangle(cornerRadius: 12, style: .continuous))
            .contentShape(Rectangle())
    }
}

private struct IconCircle: View {
    let symbol: String
    let tint: Color?
    var size: CGFloat = 28

    var body: some View {
        Image(systemName: symbol)
            .font(.system(size: size * 0.46, weight: .semibold))
            .foregroundStyle(.white)
            .frame(width: size, height: size)
            .background(tint ?? Color.white.opacity(0.16), in: Circle())
    }
}
