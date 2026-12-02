import AppKit
import SwiftUI
import IsletCore

@MainActor
final class IslandViewModel: ObservableObject {
    @Published var geometry: IslandGeometry
    @Published var mode: IslandGeometry.Mode = .collapsed(hasActivity: false)
    @Published var event: IsletEvent?
    @Published var showMusic = true
    let nowPlaying: NowPlayingCenter
    var onTap: (() -> Void)?

    init(geometry: IslandGeometry, nowPlaying: NowPlayingCenter) {
        self.geometry = geometry
        self.nowPlaying = nowPlaying
    }

    var size: CGSize { geometry.size(for: mode) }
    var music: NowPlayingInfo? { showMusic ? nowPlaying.info : nil }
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
            let r = min(size.height / 2, model.mode == .expanded ? 24 : 12)
            return AnyShape(UnevenRoundedRectangle(bottomLeadingRadius: r, bottomTrailingRadius: r, style: .continuous))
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

    private var collapsed: some View {
        HStack(spacing: 6) {
            if let music = model.music {
                artwork(size: max(14, model.geometry.collapsedHeight - 10), radius: 4)
                if model.geometry.notch == nil {
                    Text(music.title).font(.system(size: 11, weight: .medium)).lineLimit(1)
                }
                Spacer(minLength: 0)
                EqualizerBars(isPlaying: music.isPlaying).frame(width: 16, height: 12)
            }
        }
        .padding(.horizontal, model.geometry.notch == nil ? 10 : 8)
        .frame(maxHeight: .infinity)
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

    @ViewBuilder
    private var expanded: some View {
        if let music = model.music {
            VStack(spacing: 10) {
                HStack(spacing: 12) {
                    artwork(size: 64, radius: 10)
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
                }
                ProgressRow(info: music) { nowPlaying.seek(to: $0) }
                HStack(spacing: 28) {
                    controlButton("backward.fill") { nowPlaying.send(.previousTrack) }
                    controlButton(music.isPlaying ? "pause.fill" : "play.fill", size: 22) { nowPlaying.send(.togglePlayPause) }
                    controlButton("forward.fill") { nowPlaying.send(.nextTrack) }
                }
            }
            .padding(.horizontal, 18)
            .padding(.vertical, 12)
        } else {
            VStack(spacing: 6) {
                Image(systemName: "music.note").font(.system(size: 24)).foregroundStyle(.white.opacity(0.5))
                Text("재생 중인 음악 없음").font(.system(size: 13, weight: .medium))
                Text("Apple Music·Spotify·브라우저 등에서 재생하면 여기에 표시됩니다.")
                    .font(.system(size: 11)).foregroundStyle(.white.opacity(0.6))
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .padding(12)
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
