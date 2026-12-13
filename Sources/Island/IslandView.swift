import AppKit
import SwiftUI
import IsletCore

@MainActor
final class IslandViewModel: ObservableObject {
    @Published var geometry: IslandGeometry
    @Published var mode: IslandGeometry.Mode = .collapsed(hasActivity: false)
    @Published var event: IsletEvent?
    @Published var showMusic = true
    /// 안 읽은 알림 개수 배지 (설정).
    @Published var showUnreadBadge = true
    /// 펼친 상태의 탭.
    @Published var tab: IslandTab = .music
    /// 파일 보관함 사용 (설정).
    @Published var shelfEnabled = true
    /// 파일을 끌어 노치 위에 올려 둔 동안 true (드롭 영역 표시).
    @Published var isDropTargeted = false
    /// 음악 화면에서 앱별 볼륨 목록을 펼쳤는지.
    @Published var showAppVolume = false
    /// 스크린샷 미리보기 사용 (설정).
    @Published var screenshotsEnabled = true
    /// 받은 파일 사용 (설정).
    @Published var downloadsEnabled = false
    /// 알림 카드가 떠 있는 동안 더 들어온 다른 앱 알림 수 (카드 아래 뒷장·'+N').
    @Published var noticeStack = 0
    /// 알림 카드 위에 마우스가 있는지 (사라지는 타이머 멈춤 · 닫기 버튼).
    @Published var isNoticeHovered = false
    /// 큰 글자 설정에 따른 알림 카드 글자 배율 (뷰가 환경에서 읽어 알려 준다).
    var textScale: CGFloat = 1
    /// 알림 카드의 닫기 버튼.
    var onDismissNotice: (() -> Void)?
    /// 설정 미리보기: 탭 전환만 되고 타일·버튼은 동작하지 않는다. 담긴 것이 없어도 켠 화면 버튼을 모두 보여 준다.
    var isPreview = false
    let nowPlaying: NowPlayingCenter
    let shelf: ShelfStore
    /// 탭 표시·순서 (설정 › 노치 구성).
    let layout: QuickLayoutStore
    let tools = QuickTools.shared
    /// 방해금지 (켜 두면 접힌 노치가 재생·알림·보관 개수로 넓어지지 않는다).
    var quiet = QuietMode.shared
    var inbox = NotificationInbox()
    var screenshots = ScreenshotStore(defaults: nil)
    var downloads = DownloadsStore(defaults: nil)
    var onTap: (() -> Void)?
    /// 파일을 보관함에 담기 (받은 파일 화면). 담은 개수.
    var onShelveFiles: (([URL]) -> Int)?

    init(geometry: IslandGeometry, nowPlaying: NowPlayingCenter, shelf: ShelfStore, layout: QuickLayoutStore? = nil) {
        self.geometry = geometry
        self.nowPlaying = nowPlaying
        self.shelf = shelf
        self.layout = layout ?? .shared
    }

    var size: CGSize { geometry.size(for: mode) }
    var music: NowPlayingInfo? { showMusic ? nowPlaying.info : nil }
    /// 접힌 상태에서 보관함 개수 배지를 보일지.
    var shelfCount: Int { shelfEnabled ? shelf.items.count : 0 }
    /// 접힌 노치 옆 안 읽은 알림 개수 (배지를 끄면 0).
    var unreadCount: Int { showUnreadBadge ? inbox.unreadCount : 0 }
    /// 접힌 상태에서 노치 양옆을 넓힐 일이 있는지 (재생 중·보관 중·안 읽은 알림). 방해금지 중에는 넓히지 않는다.
    var hasCollapsedActivity: Bool {
        QuietModePolicy.allowsCollapsedActivity(quiet: quiet.isOn) && (music?.isPlaying == true || shelfCount > 0 || unreadCount > 0)
    }

    /// 펼친 아일랜드 화면(둘레 버튼): 노치 구성에서 켠 것을 그 순서대로.
    /// 보관함은 기능을 켰을 때만, 스크린샷·알림은 담긴 것이 있을 때만.
    var tabs: [IslandTab] {
        var result: [IslandTab] = layout.values.islandTabs.enabledIDs.compactMap { kind in
            switch kind {
            case .music: .music
            case .tools: .tools
            case .shelf: shelfEnabled ? .shelf : nil
            case .screenshots: screenshotsEnabled && (isPreview || !screenshots.shots.isEmpty) ? .screenshots : nil
            case .downloads: downloadsEnabled && (isPreview || !downloads.items.isEmpty) ? .downloads : nil
            case .alerts: isPreview || !inbox.items.isEmpty ? .alerts : nil
            case .system: .system
            }
        }
        // 도구 탭의 '시스템 상태' 타일로 연 경우: 버튼을 켜 두지 않았어도 보는 동안은 둘레에 둔다.
        if tab == .system, !result.contains(.system) { result.append(.system) }
        return result.isEmpty ? [.tools] : result
    }

    var buttonPlacement: IslandButtonPlacement { layout.values.buttonPlacement }

    /// 지금 보여 줄 탭 (선택한 탭이 꺼졌으면 첫 탭).
    var visibleTab: IslandTab {
        let list = tabs
        return list.contains(tab) ? tab : (list.first ?? .tools)
    }

    /// 펼칠 때 고를 탭: 알림 → 음악(재생 중) → 도구 순으로 원하되, 꺼 둔 탭이면 첫 탭.
    func preferredTab() -> IslandTab {
        // 방금 알림이 왔거나 안 읽은 알림 배지가 보이면 알림 탭부터.
        let wanted = IslandTab.preferred(isPlaying: music?.isPlaying == true, recentAlert: inbox.hasRecentArrival() || unreadCount > 0)
        let list = tabs
        return list.contains(wanted) ? wanted : (list.first ?? .tools)
    }
}

/// 펼친 아일랜드의 화면 (노치 구성의 IslandTabKind 와 1:1).
public enum IslandTab: String, CaseIterable, Sendable {
    case music, tools, shelf, screenshots, downloads, alerts, system

    var kind: IslandTabKind { IslandTabKind(rawValue: rawValue) ?? .tools }
    var title: String { kind.title }
    var symbol: String { kind.symbol }

    /// 날개를 누르면 펼칠 화면 (스크린샷·받은 파일).
    static func forEvent(_ kind: IsletEvent.Kind) -> IslandTab? {
        switch kind {
        case .screenshot: .screenshots
        case .download: .downloads
        default: nil
        }
    }

    /// 펼칠 때 기본 탭: 방금 알림이 왔으면 알림, 재생 중이면 음악, 아니면 도구.
    public static func preferred(isPlaying: Bool, recentAlert: Bool = false) -> IslandTab {
        if recentAlert { return .alerts }
        return isPlaying ? .music : .tools
    }
}

struct IslandView: View {
    @ObservedObject var model: IslandViewModel
    @ObservedObject var nowPlaying: NowPlayingCenter
    @ObservedObject var shelf: ShelfStore
    @ObservedObject var layout: QuickLayoutStore
    @ObservedObject var inbox: NotificationInbox
    @ObservedObject var screenshots: ScreenshotStore
    @ObservedObject var downloads: DownloadsStore
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.accessibilityReduceTransparency) private var reduceTransparency
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize

    init(model: IslandViewModel) {
        self.model = model
        self.nowPlaying = model.nowPlaying
        self.shelf = model.shelf
        self.layout = model.layout
        self.inbox = model.inbox
        self.screenshots = model.screenshots
        self.downloads = model.downloads
    }

    var body: some View {
        let size = model.size
        let isCard = model.mode.isCard
        ZStack(alignment: .top) {
            shape.fill(Color.black)
            if isCard { cardSurface }
            content
                .frame(width: size.width, height: size.height, alignment: .top)
        }
        .frame(width: size.width, height: size.height)
        .clipShape(shape)
        // 알림 카드: 그 사이 더 온 알림은 카드 아래로 살짝 비치는 뒷장으로.
        .background(alignment: .bottom) { if isCard { stackPeek(width: size.width) } }
        .shadow(color: .black.opacity(isCard ? 0.32 : (model.geometry.attachedToTop ? 0 : 0.3)),
                radius: isCard ? 18 : 6, y: isCard ? 8 : 2)
        .contentShape(shape)
        .onTapGesture { model.onTap?() }
        // 펼친 패널 바깥 둘레에 떠 있는 화면 버튼 (패널과 살짝 떨어진 별도 원).
        .overlay { if model.mode == .expanded { IslandTabRing(model: model, inbox: inbox) } }
        // 비대칭 날개: 노치(화면 가운데)는 그대로 두고 모양만 옆으로 민다.
        .offset(x: model.geometry.horizontalOffset(for: model.mode))
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
        // 동작 줄이기: 튀는 스프링 대신 짧은 페이드에 가깝게.
        .animation(reduceMotion ? .easeInOut(duration: 0.15) : .spring(response: 0.4, dampingFraction: 0.8), value: model.mode)
        .animation(.easeInOut(duration: 0.2), value: model.event)
        .animation(.easeInOut(duration: 0.18), value: model.tab)
        .animation(.easeInOut(duration: 0.15), value: model.isNoticeHovered)
        .foregroundStyle(.white)
        .environment(\.colorScheme, .dark)
        .onAppear { model.textScale = IslandNoticeLayout.textScale(for: dynamicTypeSize) }
        .onChange(of: dynamicTypeSize) { _, size in model.textScale = IslandNoticeLayout.textScale(for: size) }
    }

    /// 알림 카드 바탕: 노치와 이어지는 검정 위에, 아래로 갈수록 아주 살짝 밝아지는 결과 가는 테두리.
    /// 투명도 줄이기를 켜면 단색 그대로.
    @ViewBuilder
    private var cardSurface: some View {
        if !reduceTransparency {
            LinearGradient(colors: [Color.white.opacity(0), Color.white.opacity(0.075)], startPoint: .top, endPoint: .bottom)
            shape.stroke(Color.white.opacity(0.1), lineWidth: 1)
        }
    }

    private func stackPeek(width: CGFloat) -> some View {
        let layers = IslandNoticeLayout.peekLayers(stacked: model.noticeStack)
        let peek = IslandNoticeLayout.peekHeight
        return ZStack(alignment: .bottom) {
            ForEach(0..<layers, id: \.self) { i in
                let depth = CGFloat(layers - i)
                UnevenRoundedRectangle(bottomLeadingRadius: 14, bottomTrailingRadius: 14, style: .continuous)
                    .fill(Color(white: 0.16 - 0.04 * depth))
                    .overlay(UnevenRoundedRectangle(bottomLeadingRadius: 14, bottomTrailingRadius: 14, style: .continuous)
                        .stroke(Color.white.opacity(0.08), lineWidth: 0.5))
                    .frame(width: width - 28 * depth, height: 30)
                    .offset(y: peek * depth)
            }
        }
        .allowsHitTesting(false)
    }

    private var isCollapsed: Bool {
        if case .collapsed = model.mode { return true }
        return false
    }

    private var shape: AnyShape {
        let size = model.size
        if model.geometry.attachedToTop {
            let r = min(size.height / 2, model.mode == .expanded || model.mode.isCard ? 24 : 10)
            return AnyShape(NotchShape(flare: IslandGeometry.topFlare, bottomRadius: r))
        }
        return AnyShape(RoundedRectangle(cornerRadius: min(size.height / 2, model.mode.isCard ? 22 : 24), style: .continuous))
    }

    @ViewBuilder
    private var content: some View {
        switch model.mode {
        case .collapsed: collapsed
        case .notification: notification
        case .card: noticeCard
        case .expanded: expanded
        }
    }

    // MARK: 접힘

    @ViewBuilder
    private var collapsed: some View {
        if model.geometry.attachedToTop {
            // 노치 모양: 가운데는 비워 두고(실제 노치 자리), 재생 중·보관 중·안 읽은 알림이 있을 때만 왼쪽 날개에
            // 앨범 아트(재생 중) · 종(안 읽은 알림) · 보관함 하나와, 그 오른쪽에 안 읽은 개수 · 보관 개수 · 파형 중 하나.
            // 오른쪽은 노치 폭을 넘지 않는다 (노치 바로 오른쪽 메뉴바 아이콘을 가리지 않게, 노치 안쪽은 카메라 자리라 비워 둠).
            if case .collapsed(true) = model.mode {
                let playing = model.music?.isPlaying == true
                let icon = model.geometry.activityIconSize
                HStack(spacing: 0) {
                    HStack(spacing: IslandGeometry.activitySpacing) {
                        Group {
                            if playing {
                                artwork(size: icon, radius: 4)
                            } else if model.unreadCount > 0 {
                                Image(systemName: "bell.fill").font(.system(size: 12, weight: .semibold)).opacity(0.9)
                            } else {
                                Image(systemName: "tray.full.fill").font(.system(size: 12, weight: .semibold)).opacity(0.85)
                            }
                        }
                        .frame(width: icon)
                        if model.unreadCount > 0 {
                            UnreadBadge(count: model.unreadCount)
                        } else if model.shelfCount > 0 {
                            ShelfCountBadge(count: model.shelfCount)
                        } else if let music = model.music {
                            EqualizerBars(isPlaying: music.isPlaying).frame(width: 14, height: 10)
                        }
                    }
                    .padding(.leading, IslandGeometry.activityOuterPadding)
                    .padding(.trailing, IslandGeometry.activityInnerPadding)
                    .frame(width: model.geometry.activityWing, alignment: .leading)
                    Spacer(minLength: 0)   // 실제(또는 가상) 노치 자리
                }
                .frame(maxHeight: .infinity)
            }
        } else {
            HStack(spacing: 6) {
                if let music = model.music {
                    artwork(size: max(14, model.geometry.collapsedHeight - 10), radius: 4)
                    Text(music.title).font(.system(size: 11, weight: .medium)).lineLimit(1)
                    Spacer(minLength: 0)
                    EqualizerBars(isPlaying: music.isPlaying).frame(width: 16, height: 12)
                } else if model.unreadCount > 0 {
                    Image(systemName: "bell.fill").font(.system(size: 11, weight: .semibold))
                    Text("알림").font(.system(size: 11, weight: .medium))
                    Spacer(minLength: 0)
                } else if model.shelfCount > 0 {
                    Image(systemName: "tray.full.fill").font(.system(size: 11, weight: .semibold))
                    Text("보관함").font(.system(size: 11, weight: .medium))
                    Spacer(minLength: 0)
                }
                if model.unreadCount > 0 { UnreadBadge(count: model.unreadCount) }
                if model.shelfCount > 0 { ShelfCountBadge(count: model.shelfCount) }
            }
            .padding(.horizontal, 10)
            .frame(maxHeight: .infinity)
        }
    }

    // MARK: 다른 앱 알림 카드 (노치에서 아래로)

    @ViewBuilder
    private var noticeCard: some View {
        if let event = model.event {
            IslandNoticeCard(event: event,
                             layout: IslandNoticeLayout(event: event, geometry: model.geometry, scale: model.textScale),
                             geometry: model.geometry, stacked: model.noticeStack, hovering: model.isNoticeHovered,
                             onClose: model.onDismissNotice)
                .transition(reduceMotion ? .opacity : .opacity.combined(with: .scale(scale: 0.96, anchor: .top)))
        }
    }

    // MARK: 알림 (노치 양옆 날개)

    /// 높이는 접힌 상태 그대로. 왼쪽 날개: 아이콘 + 짧은 라벨(보낸 이·앱·"볼륨"), 오른쪽 날개: 본문 또는 값.
    /// 좌우 폭은 각자 내용대로(비대칭)이고, 넘치면 오른쪽 본문만 말줄임(…).
    @ViewBuilder
    private var notification: some View {
        if let event = model.event, case .notification(let l, let r) = model.mode {
            let h = model.geometry.collapsedHeight
            let parts = IslandNotice.parts(for: event)
            let leftWidth = IslandGeometry.clamp(l, IslandGeometry.leftWingRange)
            let rightWidth = IslandGeometry.clamp(r, IslandGeometry.rightWingRange)
            let left = HStack(spacing: 6) {
                eventIcon(event, size: IslandNotice.iconSize(collapsedHeight: h))
                if let label = parts.left {
                    Text(label).font(IslandNotice.labelFont).lineLimit(1).truncationMode(.tail)
                }
            }
            let right = rightContent(parts)
            if model.geometry.attachedToTop {
                HStack(spacing: 0) {
                    left
                        .padding(.leading, IslandGeometry.topFlare + 8)
                        .padding(.trailing, 10)
                        .frame(width: leftWidth, alignment: .leading)
                    Spacer(minLength: 0)   // 실제(또는 가상) 노치 자리
                    right
                        .padding(.leading, 10)
                        .padding(.trailing, IslandGeometry.topFlare + 10)
                        .frame(width: rightWidth, alignment: .leading)
                }
                .frame(maxHeight: .infinity)
            } else {
                HStack(spacing: 10) {
                    left
                    right
                    Spacer(minLength: 0)
                }
                .padding(.horizontal, 10)
                .frame(maxHeight: .infinity)
            }
        }
    }

    @ViewBuilder
    private func rightContent(_ parts: IslandNotice.Parts) -> some View {
        if let progress = parts.progress {
            let p = min(max(progress, 0), 1)
            HStack(spacing: 6) {
                ZStack(alignment: .leading) {
                    Capsule().fill(.white.opacity(0.22))
                    Capsule().fill(.white).frame(width: IslandNotice.progressWidth * p)
                }
                .frame(width: IslandNotice.progressWidth, height: 4)
                Text("\(Int((p * 100).rounded()))").font(.system(size: 11, weight: .semibold).monospacedDigit())
                    .frame(minWidth: 24, alignment: .trailing)
            }
        } else if let text = parts.right {
            Text(text)
                .font(parts.left == nil ? IslandNotice.labelFont : IslandNotice.bodyFont)
                .foregroundStyle(.white.opacity(parts.left == nil ? 1 : 0.8))
                .lineLimit(1).truncationMode(.tail)
        }
    }

    @ViewBuilder
    private func eventIcon(_ event: IsletEvent, size: CGFloat) -> some View {
        if let paths = event.filePaths, let first = paths.first {
            // 받은 파일: 아이콘을 끌면 그 파일(들)을 바로 다른 앱에 놓는다. 누르면 '받은 파일' 화면.
            let urls = paths.map { URL(fileURLWithPath: $0) }
            FileDragSource(urls: urls, onClick: { model.onTap?() }) {
                ZStack(alignment: .bottomTrailing) {
                    Image(nsImage: NSWorkspace.shared.icon(forFile: first)).resizable().interpolation(.high)
                        .frame(width: size, height: size)
                    if paths.count > 1 {
                        Text("\(paths.count)").font(.system(size: 8, weight: .bold)).foregroundStyle(.black)
                            .padding(.horizontal, 3).background(Color.white, in: Capsule())
                    }
                }
            }
            .frame(width: size, height: size)
            .help("끌어서 다른 앱에 놓기 · 눌러서 받은 파일 보기")
        } else if let path = event.imagePath, let image = ScreenshotStore.thumbnail(for: path) {
            // 스크린샷 썸네일: 높이는 아이콘 크기, 폭은 비율대로(최대 1.8배).
            Image(nsImage: image).resizable().aspectRatio(contentMode: .fill)
                .frame(width: IslandNotice.iconWidth(for: event, size: size), height: size)
                .clipShape(RoundedRectangle(cornerRadius: 4, style: .continuous))
                .overlay(RoundedRectangle(cornerRadius: 4, style: .continuous).strokeBorder(Color.white.opacity(0.35), lineWidth: 0.5))
        } else if let hex = event.colorHex, let color = Color(hex: hex) {
            RoundedRectangle(cornerRadius: 5, style: .continuous).fill(color)
                .overlay(RoundedRectangle(cornerRadius: 5, style: .continuous).strokeBorder(Color.white.opacity(0.5), lineWidth: 1))
                .frame(width: size, height: size)
        } else if let bid = event.appBundleIdentifier, let icon = IslandAppIcons.icon(for: bid) {
            Image(nsImage: icon).resizable().interpolation(.high).frame(width: size, height: size)
        } else if event.kind == .music, nowPlaying.artwork != nil {
            artwork(size: size, radius: 4)
        } else {
            Image(systemName: event.symbol)
                .font(.system(size: size * 0.62, weight: .semibold))
                .frame(width: size, height: size)
        }
    }

    // MARK: 펼침 (노치를 감싸는 넓은 윗줄 + 얕은 본문)

    private var expanded: some View {
        let g = model.geometry
        return VStack(spacing: 0) {
            topStrip
                .frame(height: g.collapsedHeight)
            Group {
                switch model.visibleTab {
                case .music: musicTab
                case .tools: IslandToolsTab(tools: model.tools)
                case .shelf: IslandShelfTab(shelf: model.shelf, isDropTargeted: model.isDropTargeted)
                case .screenshots: IslandScreenshotsTab(store: model.screenshots)
                case .downloads: IslandDownloadsTab(store: model.downloads, onShelve: model.onShelveFiles)
                case .alerts: IslandAlertsTab(inbox: model.inbox)
                case .system: SystemStatsView(style: .island)
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
            .padding(.horizontal, 16)
            .padding(.top, 8)
            .padding(.bottom, 12)
            .transition(.opacity)
            .allowsHitTesting(!model.isPreview)
        }
    }

    /// 노치 높이의 윗줄: 왼쪽 날개에 탭, 오른쪽 날개에 상태(잠자기 방지 남은 시간·재생 파형·알림 수).
    private var topStrip: some View {
        let g = model.geometry
        let gap = g.attachedToTop ? (g.notch?.width ?? IslandGeometry.virtualNotchWidth) : 0
        return HStack(spacing: 0) {
            HStack(spacing: 6) {
                // 지금 화면 이름 (화면 전환은 패널 둘레의 동그란 버튼으로).
                Label(model.visibleTab.title, systemImage: model.visibleTab.symbol)
                    .font(.system(size: 11.5, weight: .semibold))
                    .foregroundStyle(.white.opacity(0.55))
                    .lineLimit(1)
                Spacer(minLength: 0)
            }
            .padding(.leading, IslandGeometry.topFlare + 14)
            .frame(maxWidth: .infinity)
            Color.clear.frame(width: gap)
            HStack(spacing: 10) {
                Spacer(minLength: 0)
                IslandStatusStrip(model: model, tools: model.tools, nowPlaying: nowPlaying, inbox: model.inbox)
            }
            .padding(.trailing, IslandGeometry.topFlare + 14)
            .frame(maxWidth: .infinity)
        }
    }

    @ViewBuilder
    private var musicTab: some View {
        if model.showAppVolume, let make = model.tools.makeAppVolumeView {
            HStack(alignment: .top, spacing: 8) {
                ScrollView(.vertical, showsIndicators: false) { make(true) }
                Button { model.showAppVolume = false } label: {
                    Image(systemName: "music.note").font(.system(size: 11, weight: .semibold))
                        .frame(width: 26, height: 26).background(Color.white.opacity(0.14), in: Circle())
                        .islandHitArea(visible: 26)
                }
                .buttonStyle(IslandPressButtonStyle(highlight: false))
                .help("재생 중인 곡으로")
            }
        } else {
            musicPlayer
                .overlay(alignment: .bottomTrailing) {
                    if model.tools.makeAppVolumeView != nil {
                        Button { model.showAppVolume = true } label: {
                            Image(systemName: "slider.horizontal.3").font(.system(size: 10.5, weight: .semibold))
                                .frame(width: 22, height: 22).background(Color.white.opacity(0.12), in: Circle())
                                .islandHitArea(visible: 22)
                        }
                        .buttonStyle(IslandPressButtonStyle(highlight: false))
                        .help("앱별 볼륨")
                        .offset(x: 6, y: 6)
                    }
                }
        }
    }

    @ViewBuilder
    private var musicPlayer: some View {
        if let music = model.music {
            // 넓고 얕게: 앨범 아트 | 제목·가수·진행 막대 | 재생 버튼
            HStack(spacing: 14) {
                artwork(size: 64, radius: 12)
                VStack(alignment: .leading, spacing: 4) {
                    Text(music.title).font(.system(size: 14, weight: .semibold)).lineLimit(1)
                    HStack(spacing: 5) {
                        if let bid = music.bundleIdentifier, let icon = IslandAppIcons.icon(for: bid) {
                            Image(nsImage: icon).resizable().frame(width: 13, height: 13)
                        }
                        Text([music.artist, music.album].compactMap { $0 }.joined(separator: " — "))
                            .font(.system(size: 12)).foregroundStyle(.white.opacity(0.7)).lineLimit(1)
                    }
                    ProgressRow(info: music) { nowPlaying.seek(to: $0) }
                        .padding(.top, 2)
                }
                // 누르는 영역을 빈틈없이 붙여 놓고, 양끝은 바깥 여백으로 조금 넘친다 (아이콘 자리·크기는 예전과 같다).
                HStack(spacing: 0) {
                    controlButton("backward.fill", help: "이전 곡") { nowPlaying.send(.previousTrack) }
                    controlButton(music.isPlaying ? "pause.fill" : "play.fill", size: 24, hitWidth: IslandMediaControls.playHitWidth,
                                  help: music.isPlaying ? "일시정지" : "재생") { nowPlaying.send(.togglePlayPause) }
                    controlButton("forward.fill", help: "다음 곡") { nowPlaying.send(.nextTrack) }
                }
                .padding(.horizontal, -IslandMediaControls.groupOverflow)
            }
            .frame(maxHeight: .infinity)
        } else {
            HStack(spacing: 12) {
                Image(systemName: "music.note").font(.system(size: 22)).foregroundStyle(.white.opacity(0.5))
                    .frame(width: 64, height: 64).background(Color.white.opacity(0.08), in: RoundedRectangle(cornerRadius: 12))
                VStack(alignment: .leading, spacing: 3) {
                    Text("재생 중인 음악 없음").font(.system(size: 13, weight: .medium))
                    Text("음악 앱이나 브라우저에서 재생하면 여기에 표시됩니다.")
                        .font(.system(size: 11)).foregroundStyle(.white.opacity(0.6))
                }
                Spacer(minLength: 0)
            }
            .frame(maxHeight: .infinity)
        }
    }

    @ViewBuilder
    private func artwork(size: CGFloat, radius: CGFloat) -> some View {
        Group {
            if let image = nowPlaying.artwork {
                Image(nsImage: image).resizable().aspectRatio(contentMode: .fill)
            } else {
                ZStack {
                    Color.white.opacity(0.12)
                    Image(systemName: "music.note").font(.system(size: size * 0.45)).foregroundStyle(.white.opacity(0.7))
                }
            }
        }
        .frame(width: size, height: size)
        .clipShape(RoundedRectangle(cornerRadius: radius, style: .continuous))
    }

    /// 재생 컨트롤 버튼: 아이콘 크기는 그대로, 누를 수 있는 영역은 아이콘 둘레의 정사각형 전체.
    private func controlButton(_ symbol: String, size: CGFloat = 17, hitWidth: CGFloat = IslandMediaControls.buttonHitWidth,
                               help: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Image(systemName: symbol).font(.system(size: size, weight: .semibold))
                .frame(width: hitWidth, height: IslandMediaControls.buttonHitHeight)
                .contentShape(Rectangle())
        }
        .buttonStyle(IslandPressButtonStyle())
        .help(help)
        .accessibilityLabel(help)
    }
}

/// 접힌 아일랜드의 보관 개수.
struct ShelfCountBadge: View {
    let count: Int

    var body: some View {
        Text(count > 99 ? "99+" : "\(count)")
            .font(.system(size: 10, weight: .bold).monospacedDigit())
            .foregroundStyle(.black)
            .padding(.horizontal, 5)
            .frame(minWidth: 16, minHeight: 16)
            .background(Color.white.opacity(0.92), in: Capsule())
            .help("보관함에 \(count)개")
    }
}

/// 접힌 노치 왼쪽 날개의 안 읽은 알림 개수 (빨간 배지).
struct UnreadBadge: View {
    let count: Int

    var body: some View {
        Text(count > 99 ? "99+" : "\(count)")
            .font(.system(size: 10, weight: .bold).monospacedDigit())
            .foregroundStyle(.white)
            .padding(.horizontal, 5)
            .frame(minWidth: 16, minHeight: 16)
            .background(Color.red, in: Capsule())
            .help("안 읽은 알림 \(count)개")
    }
}

/// 진행 막대 + 경과/남은 시간. 끌어서 이동(seek).
private struct ProgressRow: View {
    let info: NowPlayingInfo
    let onSeek: (Double) -> Void
    @State private var dragValue: Double?
    @State private var hovering = false

    var body: some View {
        TimelineView(.periodic(from: .now, by: 0.5)) { context in
            let duration = info.duration ?? 0
            let elapsed = dragValue ?? info.elapsed(at: context.date) ?? 0
            let active = hovering || dragValue != nil
            HStack(spacing: 8) {
                Text(NowPlayingInfo.formatTime(elapsed)).font(.system(size: 10).monospacedDigit()).foregroundStyle(.white.opacity(0.6))
                GeometryReader { geo in
                    let fraction = duration > 0 ? min(max(elapsed / duration, 0), 1) : 0
                    ZStack(alignment: .leading) {
                        Capsule().fill(.white.opacity(active ? 0.28 : 0.2))
                        Capsule().fill(.white).frame(width: geo.size.width * fraction)
                    }
                    // 올리거나 끄는 동안 살짝 두꺼워진다.
                    .frame(height: active ? IslandMediaControls.seekBarActiveHeight : IslandMediaControls.seekBarHeight)
                    .frame(maxHeight: .infinity)
                    .animation(.easeOut(duration: 0.12), value: active)
                    .contentShape(Rectangle())
                    .onHover { hovering = $0 }
                    .gesture(DragGesture(minimumDistance: 0)
                        .onChanged { v in
                            guard duration > 0 else { return }
                            dragValue = min(max(v.location.x / geo.size.width, 0), 1) * duration
                        }
                        .onEnded { _ in
                            if let dragValue { onSeek(dragValue) }
                            dragValue = nil
                        })
                }
                // 막대는 가늘게 그리되 위아래로 넉넉하게 잡힌다 (자리는 예전 높이만큼만 차지).
                .frame(height: IslandMediaControls.seekHitHeight)
                .padding(.vertical, -(IslandMediaControls.seekHitHeight - IslandMediaControls.seekLayoutHeight) / 2)
                Text(duration > 0 ? "-" + NowPlayingInfo.formatTime(max(0, duration - elapsed)) : "--:--")
                    .font(.system(size: 10).monospacedDigit()).foregroundStyle(.white.opacity(0.6))
            }
        }
    }
}

/// 펼친 음악 화면의 재생 컨트롤 크기 (테스트 대상).
enum IslandMediaControls {
    /// 이전·다음 버튼이 눌리는 영역 (아이콘 17pt).
    static let buttonHitWidth: CGFloat = 44
    /// 재생·일시정지 버튼이 눌리는 영역 폭 (아이콘 24pt). 이웃 버튼과 빈틈없이 붙는다.
    static let playHitWidth: CGFloat = 56
    static let buttonHitHeight: CGFloat = 44
    /// 아이콘 가운데 사이 거리 (예전 배치: 32pt 버튼 + 18pt 간격 → 50).
    static var iconSpacing: CGFloat { (buttonHitWidth + playHitWidth) / 2 }
    /// 세 버튼이 자리로 차지하는 폭 (예전과 같은 132pt). 누르는 영역은 양끝에서 `groupOverflow` 만큼 넘친다.
    static let groupLayoutWidth: CGFloat = 132
    static var groupOverflow: CGFloat { (buttonHitWidth * 2 + playHitWidth - groupLayoutWidth) / 2 }
    /// 진행 막대: 그리는 두께, 올렸을 때 두께, 잡히는 높이, 자리 차지 높이.
    static let seekBarHeight: CGFloat = 4
    static let seekBarActiveHeight: CGFloat = 6
    static let seekHitHeight: CGFloat = 22
    static let seekLayoutHeight: CGFloat = 12
    /// 작은 원형 버튼(앱별 볼륨 등)이 눌리는 최소 크기.
    static let minimumHitSize: CGFloat = 36
}

/// 눌림 피드백: 누르는 동안 살짝 작아지고 뒤에 둥근 하이라이트, 올려 두면 옅은 하이라이트.
struct IslandPressButtonStyle: ButtonStyle {
    /// 둥근 하이라이트를 그릴지 (이미 배경 원이 있는 버튼은 크기만 줄인다).
    var highlight = true

    func makeBody(configuration: Configuration) -> some View {
        PressBody(configuration: configuration, highlight: highlight)
    }

    private struct PressBody: View {
        let configuration: ButtonStyleConfiguration
        let highlight: Bool
        @State private var hovering = false

        var body: some View {
            let pressed = configuration.isPressed
            configuration.label
                .background {
                    if highlight {
                        Circle().fill(Color.white.opacity(pressed ? 0.2 : (hovering ? 0.08 : 0))).padding(2)
                    }
                }
                .scaleEffect(pressed ? 0.88 : 1)
                .animation(.easeOut(duration: 0.12), value: pressed)
                .animation(.easeOut(duration: 0.12), value: hovering)
                .onHover { hovering = $0 }
        }
    }
}

extension View {
    /// 겉모습(`visible` 크기)과 자리는 그대로 두고, 누를 수 있는 영역만 `IslandMediaControls.minimumHitSize` 정사각형으로 넓힌다.
    func islandHitArea(visible: CGFloat) -> some View {
        let hit = max(visible, IslandMediaControls.minimumHitSize)
        return frame(width: hit, height: hit)
            .contentShape(Rectangle())
            .padding(-(hit - visible) / 2)
    }
}

/// 재생 중 표시 막대.
struct EqualizerBars: View {
    let isPlaying: Bool

    var body: some View {
        TimelineView(.animation(minimumInterval: 0.12, paused: !isPlaying)) { context in
            let t = context.date.timeIntervalSinceReferenceDate
            HStack(alignment: .bottom, spacing: 2) {
                ForEach(0..<4, id: \.self) { i in
                    let phase = sin(t * (5 + Double(i) * 1.7) + Double(i))
                    Capsule()
                        .fill(Color.white.opacity(isPlaying ? 0.9 : 0.4))
                        .frame(width: 2.5)
                        .frame(height: isPlaying ? 4 + 8 * (phase + 1) / 2 : 3)
                }
            }
            .frame(maxHeight: .infinity, alignment: .bottom)
        }
    }
}

/// 진짜 노치 모양: 윗변은 화면 맨 위에 붙고, 위쪽 양끝은 바깥으로 살짝 퍼지는 곡선,
/// 아래쪽 두 모서리는 둥글다. `flare` 만큼 양옆이 윗변에서 안쪽으로 들어간다.
struct NotchShape: Shape {
    var flare: CGFloat
    var bottomRadius: CGFloat

    var animatableData: CGFloat {
        get { bottomRadius }
        set { bottomRadius = newValue }
    }

    func path(in rect: CGRect) -> Path {
        let f = min(flare, rect.width / 4, rect.height / 2)
        let r = min(bottomRadius, (rect.width - 2 * f) / 2, rect.height - f)
        var p = Path()
        p.move(to: CGPoint(x: rect.minX, y: rect.minY))
        p.addQuadCurve(to: CGPoint(x: rect.minX + f, y: rect.minY + f), control: CGPoint(x: rect.minX + f, y: rect.minY))
        p.addLine(to: CGPoint(x: rect.minX + f, y: rect.maxY - r))
        p.addQuadCurve(to: CGPoint(x: rect.minX + f + r, y: rect.maxY), control: CGPoint(x: rect.minX + f, y: rect.maxY))
        p.addLine(to: CGPoint(x: rect.maxX - f - r, y: rect.maxY))
        p.addQuadCurve(to: CGPoint(x: rect.maxX - f, y: rect.maxY - r), control: CGPoint(x: rect.maxX - f, y: rect.maxY))
        p.addLine(to: CGPoint(x: rect.maxX - f, y: rect.minY + f))
        p.addQuadCurve(to: CGPoint(x: rect.maxX, y: rect.minY), control: CGPoint(x: rect.maxX - f, y: rect.minY))
        p.closeSubpath()
        return p
    }
}
