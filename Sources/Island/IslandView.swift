import AppKit
import SwiftUI
import IsletCore

@MainActor
final class IslandViewModel: ObservableObject {
    @Published var geometry: IslandGeometry
    @Published var mode: IslandGeometry.Mode = .collapsed(hasActivity: false)
    @Published var event: IsletEvent?
    @Published var showMusic = true
    /// 펼친 상태의 탭.
    @Published var tab: IslandTab = .music
    let nowPlaying: NowPlayingCenter
    let tools = QuickTools.shared
    var onTap: (() -> Void)?

    init(geometry: IslandGeometry, nowPlaying: NowPlayingCenter) {
        self.geometry = geometry
        self.nowPlaying = nowPlaying
    }

    var size: CGSize { geometry.size(for: mode) }
    var music: NowPlayingInfo? { showMusic ? nowPlaying.info : nil }
}

/// 펼친 아일랜드의 탭.
public enum IslandTab: String, CaseIterable, Sendable {
    case music, tools

    var title: String { self == .music ? "음악" : "도구" }
    var symbol: String { self == .music ? "music.note" : "square.grid.2x2" }

    /// 펼칠 때 기본 탭: 재생 중이면 음악, 아니면 도구.
    public static func preferred(isPlaying: Bool) -> IslandTab { isPlaying ? .music : .tools }
}

struct IslandView: View {
    @ObservedObject var model: IslandViewModel
    @ObservedObject var nowPlaying: NowPlayingCenter

    init(model: IslandViewModel) {
        self.model = model
        self.nowPlaying = model.nowPlaying
    }

    var body: some View {
        let size = model.size
        ZStack(alignment: .top) {
            shape.fill(Color.black)
            content
                .padding(.top, model.geometry.attachedToTop && !isCollapsed ? model.geometry.collapsedHeight : 0)
                .frame(width: size.width, height: size.height, alignment: .top)
        }
        .frame(width: size.width, height: size.height)
        .clipShape(shape)
        .shadow(color: .black.opacity(model.geometry.attachedToTop ? 0 : 0.3), radius: 6, y: 2)
        .contentShape(shape)
        .onTapGesture { model.onTap?() }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
        .animation(.spring(response: 0.35, dampingFraction: 0.82), value: model.mode)
        .animation(.easeInOut(duration: 0.2), value: model.event)
        .animation(.easeInOut(duration: 0.18), value: model.tab)
        .foregroundStyle(.white)
        .environment(\.colorScheme, .dark)
    }

    private var isCollapsed: Bool {
        if case .collapsed = model.mode { return true }
        return false
    }

    private var shape: AnyShape {
        let size = model.size
        if model.geometry.attachedToTop {
            let r = min(size.height / 2, model.mode == .expanded ? 24 : 10)
            return AnyShape(NotchShape(flare: IslandGeometry.topFlare, bottomRadius: r))
        }
        return AnyShape(RoundedRectangle(cornerRadius: min(size.height / 2, 24), style: .continuous))
    }

    @ViewBuilder
    private var content: some View {
        switch model.mode {
        case .collapsed: collapsed
        case .notification: notification
        case .expanded: expanded
        }
    }

    // MARK: 접힘

    @ViewBuilder
    private var collapsed: some View {
        if model.geometry.attachedToTop {
            // 노치 모양: 가운데는 비워 두고(실제 노치 자리), 재생 중일 때만 양옆 날개에 앨범 아트·파형.
            if case .collapsed(true) = model.mode, let music = model.music {
                HStack(spacing: 0) {
                    artwork(size: max(14, model.geometry.collapsedHeight - 12), radius: 4)
                    Spacer(minLength: 0)
                    EqualizerBars(isPlaying: music.isPlaying).frame(width: 14, height: 10)
                }
                .padding(.horizontal, IslandGeometry.topFlare + 6)
                .frame(maxHeight: .infinity)
            }
        } else {
            HStack(spacing: 6) {
                if let music = model.music {
                    artwork(size: max(14, model.geometry.collapsedHeight - 10), radius: 4)
                    Text(music.title).font(.system(size: 11, weight: .medium)).lineLimit(1)
                    Spacer(minLength: 0)
                    EqualizerBars(isPlaying: music.isPlaying).frame(width: 16, height: 12)
                }
            }
            .padding(.horizontal, 10)
            .frame(maxHeight: .infinity)
        }
    }

    // MARK: 알림

    private var notification: some View {
        HStack(spacing: 12) {
            if let event = model.event {
                Image(systemName: event.symbol)
                    .font(.system(size: 20, weight: .semibold))
                    .frame(width: 28)
                VStack(alignment: .leading, spacing: 2) {
                    Text(event.title).font(.system(size: 13, weight: .semibold)).lineLimit(1)
                    if let detail = event.detail {
                        Text(detail).font(.system(size: 11)).foregroundStyle(.white.opacity(0.7)).lineLimit(1)
                    }
                }
                Spacer(minLength: 0)
                if let progress = event.progress {
                    ZStack(alignment: .leading) {
                        Capsule().fill(.white.opacity(0.2))
                        Capsule().fill(.white).frame(width: 90 * min(max(progress, 0), 1))
                    }
                    .frame(width: 90, height: 5)
                }
            }
        }
        .padding(.horizontal, 16)
        .frame(height: 44)
    }

    // MARK: 펼침

    private var expanded: some View {
        VStack(spacing: 10) {
            HStack {
                IslandTabBar(tab: $model.tab)
                Spacer()
                KeepAwakePill(tools: model.tools)
            }
            Group {
                switch model.tab {
                case .music: musicTab
                case .tools: IslandToolsTab(tools: model.tools)
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
            .transition(.opacity)
        }
        .padding(.horizontal, 16)
        .padding(.top, 10)
        .padding(.bottom, 12)
    }

    @ViewBuilder
    private var musicTab: some View {
        if let music = model.music {
            VStack(spacing: 10) {
                HStack(spacing: 12) {
                    artwork(size: 56, radius: 10)
                    VStack(alignment: .leading, spacing: 3) {
                        Text(music.title).font(.system(size: 14, weight: .semibold)).lineLimit(1)
                        Text([music.artist, music.album].compactMap { $0 }.joined(separator: " — "))
                            .font(.system(size: 12)).foregroundStyle(.white.opacity(0.7)).lineLimit(1)
                        if let bid = music.bundleIdentifier, let url = NSWorkspace.shared.urlForApplication(withBundleIdentifier: bid) {
                            HStack(spacing: 4) {
                                Image(nsImage: NSWorkspace.shared.icon(forFile: url.path)).resizable().frame(width: 14, height: 14)
                                Text(FileManager.default.displayName(atPath: url.path).replacingOccurrences(of: ".app", with: ""))
                                    .font(.system(size: 10)).foregroundStyle(.white.opacity(0.5))
                            }
                        }
                    }
                    Spacer(minLength: 0)
                    EqualizerBars(isPlaying: music.isPlaying).frame(width: 16, height: 14)
                }
                ProgressRow(info: music) { nowPlaying.seek(to: $0) }
                HStack(spacing: 28) {
                    controlButton("backward.fill") { nowPlaying.send(.previousTrack) }
                    controlButton(music.isPlaying ? "pause.fill" : "play.fill", size: 22) { nowPlaying.send(.togglePlayPause) }
                    controlButton("forward.fill") { nowPlaying.send(.nextTrack) }
                }
            }
        } else {
            VStack(spacing: 6) {
                Image(systemName: "music.note").font(.system(size: 22)).foregroundStyle(.white.opacity(0.5))
                Text("재생 중인 음악 없음").font(.system(size: 13, weight: .medium))
                Text("Apple Music·Spotify·브라우저 등에서 재생하면 여기에 표시됩니다.")
                    .font(.system(size: 11)).foregroundStyle(.white.opacity(0.6))
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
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

    private func controlButton(_ symbol: String, size: CGFloat = 17, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Image(systemName: symbol).font(.system(size: size, weight: .semibold)).frame(width: 32, height: 28)
        }
        .buttonStyle(.plain)
        .contentShape(Rectangle())
    }
}

/// 진행 막대 + 경과/남은 시간. 끌어서 이동(seek).
private struct ProgressRow: View {
    let info: NowPlayingInfo
    let onSeek: (Double) -> Void
    @State private var dragValue: Double?

    var body: some View {
        TimelineView(.periodic(from: .now, by: 0.5)) { context in
            let duration = info.duration ?? 0
            let elapsed = dragValue ?? info.elapsed(at: context.date) ?? 0
            HStack(spacing: 8) {
                Text(NowPlayingInfo.formatTime(elapsed)).font(.system(size: 10).monospacedDigit()).foregroundStyle(.white.opacity(0.6))
                GeometryReader { geo in
                    let fraction = duration > 0 ? min(max(elapsed / duration, 0), 1) : 0
                    ZStack(alignment: .leading) {
                        Capsule().fill(.white.opacity(0.2))
                        Capsule().fill(.white).frame(width: geo.size.width * fraction)
                    }
                    .frame(height: 4)
                    .frame(maxHeight: .infinity)
                    .contentShape(Rectangle())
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
                .frame(height: 12)
                Text(duration > 0 ? "-" + NowPlayingInfo.formatTime(max(0, duration - elapsed)) : "--:--")
                    .font(.system(size: 10).monospacedDigit()).foregroundStyle(.white.opacity(0.6))
            }
        }
    }
}

/// 재생 중 표시 막대.
private struct EqualizerBars: View {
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
