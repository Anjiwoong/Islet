import AppKit
import SwiftUI
import IsletCore

/// 다른 앱 알림 카드의 크기·줄 수 계산 (순수 값 — 단위 테스트 대상).
///
/// 카드 = 윗줄(노치 높이: 앱 이름 · 시간 · 닫기) + 본문 줄(큰 앱 아이콘 | 굵은 제목 한 줄 + 본문 최대 3줄 | 사진 썸네일).
/// 글자 크기 배율(`scale`)을 받아 큰 글자 설정에서도 잘리지 않게 높이를 다시 잰다.
struct IslandNoticeLayout: Equatable {
    static let maxBodyLines = 3
    static let titleSize: CGFloat = 14
    static let bodySize: CGFloat = 13
    static let headerSize: CGFloat = 11.5
    static let baseIconSize: CGFloat = 42
    static let horizontalPadding: CGFloat = 18
    static let spacing: CGFloat = 12
    static let titleBodyGap: CGFloat = 3
    static let contentTopPadding: CGFloat = 6
    static let bottomPadding: CGFloat = 16
    /// 노치 없는 '메뉴바 아래' 카드의 윗줄 높이.
    static let floatingHeaderHeight: CGFloat = 30
    /// 여러 알림이 쌓였을 때 카드 아래로 비치는 뒷장 하나의 높이.
    static let peekHeight: CGFloat = 5
    static let maxPeekLayers = 2

    var width: CGFloat
    var height: CGFloat
    var headerHeight: CGFloat
    var iconSize: CGFloat
    var thumbnailSize: CGFloat?
    /// 제목·본문이 쓸 수 있는 폭.
    var textWidth: CGFloat
    /// 보여 줄 본문 줄 수 (0 = 본문 없음, 넘치면 마지막 줄 말줄임).
    var bodyLines: Int
    var scale: CGFloat

    /// - Parameters:
    ///   - scale: 글자 크기 배율 (`textScale(for:)`).
    init(geometry g: IslandGeometry, title: String, body: String?, hasThumbnail: Bool, scale: CGFloat = 1) {
        let scale = min(max(scale, 0.8), 1.6)
        self.scale = scale
        width = g.noticeCardWidth
        headerHeight = g.attachedToTop ? g.collapsedHeight : Self.floatingHeaderHeight
        iconSize = (Self.baseIconSize * min(scale, 1.3)).rounded()
        thumbnailSize = hasThumbnail ? iconSize : nil
        let inset = Self.horizontalPadding + (g.attachedToTop ? IslandGeometry.topFlare : 0)
        textWidth = width - inset * 2 - iconSize - Self.spacing - (hasThumbnail ? iconSize + Self.spacing : 0)
        let bodyText = body?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        bodyLines = bodyText.isEmpty ? 0 : Self.lineCount(bodyText, font: Self.bodyFont(scale), width: textWidth, limit: Self.maxBodyLines)
        let textHeight = Self.lineHeight(Self.titleFont(scale))
            + (bodyLines > 0 ? Self.titleBodyGap + CGFloat(bodyLines) * Self.lineHeight(Self.bodyFont(scale)) : 0)
        height = (headerHeight + Self.contentTopPadding + max(iconSize, textHeight.rounded(.up)) + Self.bottomPadding).rounded(.up)
    }

    init(event: IsletEvent, geometry: IslandGeometry, scale: CGFloat = 1) {
        self.init(geometry: geometry, title: event.title, body: event.detail, hasThumbnail: event.imagePath != nil, scale: scale)
    }

    /// 쌓인 알림 수 → 카드 아래로 비치는 뒷장 수.
    static func peekLayers(stacked: Int) -> Int { min(max(stacked, 0), maxPeekLayers) }

    static func titleFont(_ scale: CGFloat) -> NSFont { .systemFont(ofSize: (titleSize * scale).rounded(), weight: .semibold) }
    static func bodyFont(_ scale: CGFloat) -> NSFont { .systemFont(ofSize: (bodySize * scale).rounded()) }

    /// 한 줄 높이 (한글 대체 글꼴까지 포함해 잰다).
    static func lineHeight(_ font: NSFont) -> CGFloat {
        ("가Ag" as NSString).boundingRect(with: CGSize(width: 10_000, height: 10_000), options: [.usesLineFragmentOrigin],
                                          attributes: [.font: font]).height.rounded(.up)
    }

    /// `width` 안에서 줄바꿈했을 때 몇 줄인지 (`limit` 을 넘지 않음).
    static func lineCount(_ text: String, font: NSFont, width: CGFloat, limit: Int) -> Int {
        guard !text.isEmpty, width > 0 else { return 0 }
        let height = (text as NSString).boundingRect(with: CGSize(width: width, height: 10_000), options: [.usesLineFragmentOrigin],
                                                     attributes: [.font: font]).height
        let lines = Int((height / lineHeight(font)).rounded())
        return min(max(lines, 1), limit)
    }

    /// 큰 글자 설정 → 글자 배율.
    static func textScale(for size: DynamicTypeSize) -> CGFloat {
        switch size {
        case .xSmall: 0.88
        case .small: 0.92
        case .medium: 0.96
        case .large: 1
        case .xLarge: 1.1
        case .xxLarge: 1.2
        case .xxxLarge: 1.3
        default: 1.45   // 손쉬운 사용 크기
        }
    }
}

/// 알림 카드 표시 시간: 마우스를 올린 동안 멈추고, 내리면 남은 시간(최소 `minimumAfterHover`) 뒤에 접는다 (순수 — 테스트 대상).
enum IslandNoticeTimer {
    static let minimumAfterHover: TimeInterval = 2

    static func resumeDelay(remaining: TimeInterval) -> TimeInterval {
        max(remaining, minimumAfterHover)
    }
}

/// 알림 카드 내용. 바탕(검은 노치와 이어지는 카드)은 IslandView 가 그린다.
struct IslandNoticeCard: View {
    let event: IsletEvent
    let layout: IslandNoticeLayout
    let geometry: IslandGeometry
    /// 이 카드가 뜬 동안 더 들어온 알림 수.
    let stacked: Int
    let hovering: Bool
    var onClose: (() -> Void)?

    var body: some View {
        let inset = IslandNoticeLayout.horizontalPadding + (geometry.attachedToTop ? IslandGeometry.topFlare : 0)
        VStack(alignment: .leading, spacing: 0) {
            header
                .frame(height: layout.headerHeight)
                .padding(.horizontal, inset)
            HStack(alignment: .top, spacing: IslandNoticeLayout.spacing) {
                icon
                VStack(alignment: .leading, spacing: IslandNoticeLayout.titleBodyGap) {
                    Text(event.title)
                        .font(Font(IslandNoticeLayout.titleFont(layout.scale)))
                        .foregroundStyle(.white)
                        .lineLimit(1).truncationMode(.tail)
                    if layout.bodyLines > 0, let detail = event.detail {
                        Text(detail)
                            .font(Font(IslandNoticeLayout.bodyFont(layout.scale)))
                            .foregroundStyle(.white.opacity(0.72))
                            .lineLimit(IslandNoticeLayout.maxBodyLines).truncationMode(.tail)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                if let size = layout.thumbnailSize, let path = event.imagePath {
                    thumbnail(path: path, size: size)
                }
            }
            .padding(.top, IslandNoticeLayout.contentTopPadding)
            .padding(.horizontal, inset)
            Spacer(minLength: 0)
        }
        .accessibilityElement(children: .combine)
        .accessibilityLabel([appName, event.title, event.detail].compactMap { $0 }.joined(separator: ", "))
        .accessibilityHint("눌러서 \(appName ?? "앱") 열기")
    }

    private var appName: String? { event.appBundleIdentifier.flatMap(IslandAppIcons.name(for:)) }

    /// 윗줄: 왼쪽 앱 이름, 오른쪽 '지금' · 쌓인 개수 · 닫기(마우스를 올렸을 때). 노치 화면은 가운데 노치 자리를 비운다.
    private var header: some View {
        let gap = geometry.attachedToTop ? (geometry.notch?.width ?? IslandGeometry.virtualNotchWidth) : 0
        let font = Font.system(size: (IslandNoticeLayout.headerSize * min(layout.scale, 1.3)).rounded(), weight: .semibold)
        return HStack(spacing: 0) {
            HStack(spacing: 6) {
                Text(appName ?? "알림")
                    .lineLimit(1).truncationMode(.tail)
                Spacer(minLength: 0)
            }
            .frame(maxWidth: .infinity)
            Color.clear.frame(width: gap)
            HStack(spacing: 6) {
                Spacer(minLength: 0)
                if stacked > 0 {
                    Text("+\(stacked)")
                        .font(font.monospacedDigit())
                        .padding(.horizontal, 6).padding(.vertical, 1)
                        .background(Color.white.opacity(0.16), in: Capsule())
                        .help("이 알림이 떠 있는 동안 \(stacked)개가 더 왔습니다 · 펼친 아일랜드의 '알림' 탭에서 모두 볼 수 있습니다")
                }
                Text("지금")
                if hovering, let onClose {
                    Button(action: onClose) {
                        Image(systemName: "xmark")
                            .font(.system(size: 8.5, weight: .bold))
                            .frame(width: 18, height: 18)
                            .background(Color.white.opacity(0.18), in: Circle())
                            .contentShape(Circle())
                    }
                    .buttonStyle(.plain)
                    .help("닫기 (알림 목록에는 남습니다)")
                    .accessibilityLabel("알림 닫기")
                    .transition(.opacity)
                }
            }
            .frame(maxWidth: .infinity)
        }
        .font(font)
        .foregroundStyle(.white.opacity(0.55))
    }

    private var icon: some View {
        let size = layout.iconSize
        let radius = (size * 0.225).rounded()
        return Group {
            if let bid = event.appBundleIdentifier, let image = IslandAppIcons.icon(for: bid) {
                // 앱 아이콘은 이미 둥근 모양이라 그대로 (투명 여백만 살짝 잘라 크게).
                Image(nsImage: image).resizable().interpolation(.high)
                    .scaleEffect(1.12)
                    .frame(width: size, height: size)
                    .clipShape(RoundedRectangle(cornerRadius: radius, style: .continuous))
            } else {
                Image(systemName: event.symbol)
                    .font(.system(size: size * 0.48, weight: .semibold))
                    .frame(width: size, height: size)
                    .background(Color.white.opacity(0.14), in: RoundedRectangle(cornerRadius: radius, style: .continuous))
            }
        }
        .accessibilityHidden(true)
    }

    @ViewBuilder
    private func thumbnail(path: String, size: CGFloat) -> some View {
        if let image = ScreenshotStore.thumbnail(for: path) {
            Image(nsImage: image).resizable().aspectRatio(contentMode: .fill)
                .frame(width: size, height: size)
                .clipShape(RoundedRectangle(cornerRadius: 9, style: .continuous))
                .overlay(RoundedRectangle(cornerRadius: 9, style: .continuous).strokeBorder(Color.white.opacity(0.18), lineWidth: 0.5))
                .accessibilityHidden(true)
        } else {
            Color.clear.frame(width: size, height: size)
        }
    }
}

#if DEBUG
public extension IslandFeature {
    /// 개발용 스냅샷: 노치 화면(또는 노치 없는 화면)에 다른 앱 알림 카드가 펼쳐진 모습. `stacked` 는 그 사이 더 온 알림 수.
    func snapshotNoticeView(event: IsletEvent, stacked: Int = 0, notch: Bool = true, hovering: Bool = false) -> AnyView {
        let geometry = IslandGeometry(screenFrame: CGRect(x: 0, y: 0, width: 1512, height: 982),
                                      notch: notch ? CGSize(width: 185, height: 32) : nil, menuBarHeight: notch ? 32 : 24,
                                      placement: notch ? .overMenuBar : .belowMenuBar)
        let model = IslandViewModel(geometry: geometry, nowPlaying: nowPlaying, shelf: shelf)
        model.inbox = NotificationInbox()
        model.event = event
        model.noticeStack = stacked
        model.isNoticeHovered = hovering
        model.onDismissNotice = {}
        model.mode = IslandNotice.mode(for: event, geometry: geometry)
        return AnyView(ZStack(alignment: .top) {
            LinearGradient(colors: [Color(nsColor: .controlAccentColor).opacity(0.35), Color(nsColor: .windowBackgroundColor)],
                           startPoint: .top, endPoint: .bottom)
            Rectangle().fill(.bar).frame(height: geometry.menuBarHeight)
            IslandView(model: model)
                .padding(.top, geometry.attachedToTop ? 0 : geometry.menuBarHeight + IslandGeometry.gap)
                .frame(height: 280)
        })
    }
}
#endif
