import AppKit
import SwiftUI
import IsletCore

// 펼친 아일랜드의 '스크린샷' 탭과 크게 보기 창. 아일랜드는 항상 검은 바탕(다크)이다.

/// 스크린샷 탭: 고른 스크린샷 미리보기(끌어서 다른 앱에 놓기 · 눌러서 크게 보기) | 최근 스크린샷 줄 | 동작 버튼.
struct IslandScreenshotsTab: View {
    @ObservedObject var store: ScreenshotStore
    @State private var selection: String?

    private var current: ScreenshotStore.Shot? {
        store.shots.first { $0.path == selection } ?? store.shots.first
    }

    var body: some View {
        if let shot = current {
            HStack(spacing: 10) {
                preview(shot)
                if store.shots.count > 1 {
                    ScrollView(.horizontal, showsIndicators: false) {
                        HStack(spacing: 6) {
                            ForEach(store.shots) { item in
                                thumb(item, selected: item.path == shot.path)
                            }
                        }
                        .padding(.vertical, 2)
                    }
                } else {
                    VStack(alignment: .leading, spacing: 3) {
                        Text(shot.name).font(.system(size: 12, weight: .semibold)).lineLimit(2)
                        Text(shot.date, style: .relative).font(.system(size: 11)).opacity(0.6)
                        Text("미리보기를 끌어 다른 앱에 놓을 수 있습니다").font(.system(size: 10.5)).opacity(0.5)
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                }
                actions(shot)
            }
        } else {
            RoundedRectangle(cornerRadius: 14, style: .continuous)
                .strokeBorder(style: StrokeStyle(lineWidth: 1, dash: [4, 4]))
                .foregroundStyle(Color.white.opacity(0.3))
                .overlay {
                    HStack(spacing: 10) {
                        Image(systemName: "camera.viewfinder").font(.system(size: 20)).opacity(0.6)
                        VStack(alignment: .leading, spacing: 2) {
                            Text("최근 스크린샷 없음").font(.system(size: 13, weight: .semibold))
                            Text("⇧⌘3 · ⇧⌘4 로 찍으면 여기에 모입니다").font(.system(size: 11)).opacity(0.6)
                        }
                    }
                }
        }
    }

    private func preview(_ shot: ScreenshotStore.Shot) -> some View {
        let image = ScreenshotStore.thumbnail(for: shot.path)
        return FileDragSource(urls: [shot.url], onDoubleClick: { store.open(shot) },
                              onClick: { ScreenshotViewer.shared.show(shot, store: store) }, dragImage: image) {
            ZStack {
                Color.white.opacity(0.08)
                if let image {
                    Image(nsImage: image).resizable().aspectRatio(contentMode: .fit)
                } else {
                    Image(systemName: "photo").font(.system(size: 22)).opacity(0.5)
                }
            }
            .frame(width: 150, height: 92)
            .clipShape(RoundedRectangle(cornerRadius: 10, style: .continuous))
            .overlay(RoundedRectangle(cornerRadius: 10, style: .continuous).strokeBorder(Color.white.opacity(0.2), lineWidth: 0.5))
        }
        .frame(width: 150, height: 92)
        .help("눌러서 크게 보기 · 끌어서 다른 앱에 놓기 · 두 번 눌러 열기")
    }

    private func thumb(_ shot: ScreenshotStore.Shot, selected: Bool) -> some View {
        Button { selection = shot.path } label: {
            Group {
                if let image = ScreenshotStore.thumbnail(for: shot.path) {
                    Image(nsImage: image).resizable().aspectRatio(contentMode: .fill)
                } else {
                    Image(systemName: "photo").opacity(0.5)
                }
            }
            .frame(width: 64, height: 42)
            .clipShape(RoundedRectangle(cornerRadius: 6, style: .continuous))
            .overlay(RoundedRectangle(cornerRadius: 6, style: .continuous)
                .strokeBorder(selected ? Color.white : Color.white.opacity(0.15), lineWidth: selected ? 1.5 : 0.5))
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .help(shot.name)
    }

    private func actions(_ shot: ScreenshotStore.Shot) -> some View {
        VStack(spacing: 5) {
            HStack(spacing: 5) {
                actionButton("복사", "doc.on.doc") { store.copy(shot); flash("복사됨") }
                actionButton("크게", "arrow.up.left.and.arrow.down.right") { ScreenshotViewer.shared.show(shot, store: store) }
            }
            HStack(spacing: 5) {
                actionButton("Finder", "folder") { store.reveal(shot) }
                actionButton("삭제", "trash", tint: .red) { store.trash(shot); selection = nil }
            }
        }
        .frame(width: 128)
        .frame(maxHeight: .infinity, alignment: .center)
    }

    private func flash(_ text: String) {
        IsletEvents.post(IsletEvent(kind: .general, symbol: "doc.on.clipboard.fill", title: text))
    }

    private func actionButton(_ title: String, _ symbol: String, tint: Color? = nil, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            VStack(spacing: 2) {
                Image(systemName: symbol).font(.system(size: 12, weight: .semibold))
                Text(title).font(.system(size: 10))
            }
            .foregroundStyle(tint ?? .white)
            .frame(maxWidth: .infinity).padding(.vertical, 5)
            .background(Color.white.opacity(0.1), in: RoundedRectangle(cornerRadius: 9, style: .continuous))
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
    }
}

/// 스크린샷 크게 보기: 화면 가운데 떠 있는 창. 바깥을 누르거나 esc·space 로 닫는다.
@MainActor
final class ScreenshotViewer: NSObject, NSWindowDelegate {
    static let shared = ScreenshotViewer()
    private var panel: NSPanel?
    private var monitor: Any?

    func show(_ shot: ScreenshotStore.Shot, store: ScreenshotStore) {
        close()
        guard let image = NSImage(contentsOf: shot.url), let screen = NSScreen.main else { return }
        let maxSize = CGSize(width: screen.visibleFrame.width * 0.7, height: screen.visibleFrame.height * 0.7)
        let ratio = image.size.width / max(image.size.height, 1)
        var size = CGSize(width: maxSize.width, height: maxSize.width / ratio)
        if size.height > maxSize.height { size = CGSize(width: maxSize.height * ratio, height: maxSize.height) }
        size.height += 40
        let panel = NSPanel(contentRect: NSRect(origin: .zero, size: size), styleMask: [.titled, .closable, .fullSizeContentView],
                            backing: .buffered, defer: false)
        panel.titlebarAppearsTransparent = true
        panel.titleVisibility = .hidden
        panel.isMovableByWindowBackground = true
        panel.level = .floating
        panel.isReleasedWhenClosed = false
        panel.delegate = self
        panel.contentView = NSHostingView(rootView: ScreenshotViewerView(shot: shot, image: image, store: store) { [weak self] in self?.close() })
        panel.setFrameOrigin(NSPoint(x: screen.visibleFrame.midX - size.width / 2, y: screen.visibleFrame.midY - size.height / 2))
        // 아일랜드(활성화하지 않는 창)에서 열므로 앱을 앞으로 가져와야 esc·space 로 닫을 수 있다.
        NSApp.activate(ignoringOtherApps: true)
        panel.makeKeyAndOrderFront(nil)
        self.panel = panel
        monitor = NSEvent.addLocalMonitorForEvents(matching: .keyDown) { [weak self] event in
            if event.keyCode == 53 || event.keyCode == 49 { self?.close(); return nil }   // esc · space
            return event
        }
    }

    func close() {
        if let monitor { NSEvent.removeMonitor(monitor) }
        monitor = nil
        panel?.orderOut(nil)
        panel = nil
    }

    func windowWillClose(_ notification: Notification) {
        if let monitor { NSEvent.removeMonitor(monitor) }
        monitor = nil
        panel = nil
    }
}

private struct ScreenshotViewerView: View {
    let shot: ScreenshotStore.Shot
    let image: NSImage
    let store: ScreenshotStore
    let onClose: () -> Void

    var body: some View {
        VStack(spacing: 0) {
            FileDragSource(urls: [shot.url], onDoubleClick: { store.open(shot); onClose() }, dragImage: ScreenshotStore.thumbnail(for: shot.path)) {
                Image(nsImage: image).resizable().aspectRatio(contentMode: .fit)
            }
            HStack(spacing: 8) {
                Text(shot.name).font(.callout).lineLimit(1)
                Spacer()
                Button("복사") { store.copy(shot) }
                Button("Finder 에서 보기") { store.reveal(shot); onClose() }
                Button("휴지통으로", role: .destructive) { store.trash(shot); onClose() }
            }
            .padding(.horizontal, 12)
            .frame(height: 40)
        }
        .background(.regularMaterial)
    }
}
