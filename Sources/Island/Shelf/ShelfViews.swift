import AppKit
import SwiftUI
import IsletCore

// 펼친 아일랜드의 '보관함' 탭과 노치 드롭 영역. 아일랜드는 항상 검은 바탕(다크)이다.

/// 보관함 탭: 파일 아이콘 목록 (끌어서 다른 앱·Finder 로, 더블클릭으로 열기) | 오른쪽 개수·모두 끌기·비우기.
struct IslandShelfTab: View {
    @ObservedObject var shelf: ShelfStore
    let isDropTargeted: Bool

    var body: some View {
        if isDropTargeted {
            dropZone
        } else if shelf.items.isEmpty {
            emptyState
        } else {
            HStack(spacing: 10) {
                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(spacing: 6) {
                        ForEach(shelf.items) { item in
                            ShelfItemTile(item: item, onRemove: { shelf.remove(item.id) })
                        }
                    }
                    .padding(.vertical, 2)
                }
                sideColumn
            }
        }
    }

    private var sideColumn: some View {
        VStack(alignment: .leading, spacing: 6) {
            // 이 칩을 끌면 보관한 파일 전부를 한 번에 끌어낸다.
            FileDragSource(urls: shelf.urls) {
                Label("\(shelf.items.count)개 모두 끌기", systemImage: "square.stack.3d.up.fill")
                    .font(.system(size: 11, weight: .semibold))
                    .padding(.horizontal, 9).padding(.vertical, 6)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .background(Color.white.opacity(0.14), in: RoundedRectangle(cornerRadius: 9, style: .continuous))
            }
            .help("끌어서 다른 앱이나 Finder 에 한꺼번에 놓기")
            Button { shelf.removeAll() } label: {
                Label("모두 비우기", systemImage: "trash")
                    .font(.system(size: 11))
                    .padding(.horizontal, 9).padding(.vertical, 6)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .background(Color.white.opacity(0.07), in: RoundedRectangle(cornerRadius: 9, style: .continuous))
                    .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .help("보관함 비우기 (원본 파일은 그대로)")
        }
        .frame(width: 112)
        .frame(maxHeight: .infinity, alignment: .center)
    }

    private var dropZone: some View {
        RoundedRectangle(cornerRadius: 14, style: .continuous)
            .strokeBorder(style: StrokeStyle(lineWidth: 1.5, dash: [5, 4]))
            .foregroundStyle(Color.white.opacity(0.7))
            .background(Color.white.opacity(0.1), in: RoundedRectangle(cornerRadius: 14, style: .continuous))
            .overlay {
                HStack(spacing: 10) {
                    Image(systemName: "tray.and.arrow.down.fill").font(.system(size: 22, weight: .semibold))
                    VStack(alignment: .leading, spacing: 2) {
                        Text("여기에 놓아 보관").font(.system(size: 13, weight: .semibold))
                        Text("원본은 그대로 두고 보관함에 담습니다").font(.system(size: 11)).opacity(0.65)
                    }
                }
            }
    }

    private var emptyState: some View {
        RoundedRectangle(cornerRadius: 14, style: .continuous)
            .strokeBorder(style: StrokeStyle(lineWidth: 1, dash: [4, 4]))
            .foregroundStyle(Color.white.opacity(0.3))
            .overlay {
                HStack(spacing: 10) {
                    Image(systemName: "tray").font(.system(size: 20)).opacity(0.6)
                    VStack(alignment: .leading, spacing: 2) {
                        Text("보관함이 비어 있습니다").font(.system(size: 12.5, weight: .medium))
                        Text("파일을 노치로 끌어 오면 잠깐 담아 둘 수 있어요").font(.system(size: 11)).opacity(0.6)
                    }
                }
            }
    }
}

/// 파일 하나: 아이콘 + 이름. 끌어내기, 더블클릭 열기, 마우스를 올리면 빼기(×) 버튼.
struct ShelfItemTile: View {
    let item: ShelfStore.Item
    let onRemove: () -> Void
    @State private var hovering = false

    var body: some View {
        FileDragSource(urls: [item.url], onDoubleClick: { NSWorkspace.shared.open(item.url) }) {
            VStack(spacing: 3) {
                Image(nsImage: ShelfIcons.icon(for: item.url))
                    .resizable()
                    .interpolation(.high)
                    .frame(width: 42, height: 42)
                Text(item.name)
                    .font(.system(size: 10))
                    .lineLimit(2)
                    .multilineTextAlignment(.center)
                    .truncationMode(.middle)
                    .frame(width: 66, height: 26, alignment: .top)
            }
            .padding(.top, 6).padding(.horizontal, 2)
            .frame(width: 72, height: 82)
            .background(Color.white.opacity(hovering ? 0.14 : 0.07), in: RoundedRectangle(cornerRadius: 11, style: .continuous))
        }
        .frame(width: 72, height: 82)
        .overlay(alignment: .topTrailing) {
            if hovering {
                Button(action: onRemove) {
                    Image(systemName: "xmark.circle.fill")
                        .font(.system(size: 13))
                        .symbolRenderingMode(.palette)
                        .foregroundStyle(.white, Color.white.opacity(0.35))
                }
                .buttonStyle(.plain)
                .padding(3)
                .help("보관함에서 빼기")
            }
        }
        .onHover { hovering = $0 }
        .help(item.path)
        .contextMenu {
            Button("열기") { NSWorkspace.shared.open(item.url) }
            Button("Finder 에서 보기") { NSWorkspace.shared.activateFileViewerSelecting([item.url]) }
            Divider()
            Button("보관함에서 빼기", action: onRemove)
        }
    }
}

enum ShelfIcons {
    private static let cache = NSCache<NSString, NSImage>()

    @MainActor
    static func icon(for url: URL) -> NSImage {
        if let cached = cache.object(forKey: url.path as NSString) { return cached }
        let image = NSWorkspace.shared.icon(forFile: url.path)
        image.size = NSSize(width: 64, height: 64)
        cache.setObject(image, forKey: url.path as NSString)
        return image
    }
}

// MARK: - 끌어내기 (AppKit 드래그 원본)

/// 내용을 끌면 파일 URL 들을 끌어낸다. Finder 에는 '복사'로 놓인다 (보관함 원본·복사본을 옮겨 버리지 않게).
struct FileDragSource<Content: View>: NSViewRepresentable {
    let urls: [URL]
    var onDoubleClick: (() -> Void)? = nil
    /// 끌지 않고 한 번 눌렀을 때.
    var onClick: (() -> Void)? = nil
    /// 끌 때 보일 그림 (nil 이면 파일 아이콘).
    var dragImage: NSImage? = nil
    @ViewBuilder var content: Content

    func makeNSView(context: Context) -> FileDragHostView<Content> {
        let view = FileDragHostView(rootView: content, urls: urls, onDoubleClick: onDoubleClick)
        view.onClick = onClick
        view.dragImage = dragImage
        return view
    }

    func updateNSView(_ view: FileDragHostView<Content>, context: Context) {
        view.rootView = content
        view.urls = urls
        view.onDoubleClick = onDoubleClick
        view.onClick = onClick
        view.dragImage = dragImage
    }
}

/// SwiftUI 내용을 감싸고 마우스를 직접 받아 끌기를 시작하는 뷰.
final class FileDragHostView<Content: View>: NSView, NSDraggingSource {
    var urls: [URL]
    var onDoubleClick: (() -> Void)?
    var onClick: (() -> Void)?
    var dragImage: NSImage?
    var rootView: Content {
        get { hosting.rootView }
        set { hosting.rootView = newValue }
    }
    private let hosting: NSHostingView<Content>
    private var mouseDownEvent: NSEvent?

    init(rootView: Content, urls: [URL], onDoubleClick: (() -> Void)?) {
        self.urls = urls
        self.onDoubleClick = onDoubleClick
        hosting = NSHostingView(rootView: rootView)
        super.init(frame: .zero)
        hosting.translatesAutoresizingMaskIntoConstraints = false
        addSubview(hosting)
        NSLayoutConstraint.activate([
            hosting.leadingAnchor.constraint(equalTo: leadingAnchor), hosting.trailingAnchor.constraint(equalTo: trailingAnchor),
            hosting.topAnchor.constraint(equalTo: topAnchor), hosting.bottomAnchor.constraint(equalTo: bottomAnchor),
        ])
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError() }

    override var intrinsicContentSize: NSSize { hosting.intrinsicContentSize }

    /// 안쪽 SwiftUI 뷰 대신 이 뷰가 마우스를 받는다.
    override func hitTest(_ point: NSPoint) -> NSView? {
        frame.contains(point) ? self : nil
    }

    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }

    override func mouseDown(with event: NSEvent) {
        mouseDownEvent = event
        if event.clickCount == 2 { onDoubleClick?() }
    }

    override func mouseDragged(with event: NSEvent) {
        guard let start = mouseDownEvent, !urls.isEmpty else { return }
        let dx = event.locationInWindow.x - start.locationInWindow.x
        let dy = event.locationInWindow.y - start.locationInWindow.y
        guard dx * dx + dy * dy > 9 else { return }
        mouseDownEvent = nil
        let origin = convert(start.locationInWindow, from: nil)
        let items = urls.enumerated().map { index, url -> NSDraggingItem in
            let item = NSDraggingItem(pasteboardWriter: url as NSURL)
            let icon = dragImage ?? NSWorkspace.shared.icon(forFile: url.path)
            let offset = CGFloat(min(index, 4)) * 4
            // 미리보기 그림은 비율을 지켜 최대 96pt, 아이콘은 48pt.
            let side: CGFloat = dragImage == nil ? 48 : 96
            let ratio = icon.size.height > 0 ? icon.size.width / icon.size.height : 1
            let size = ratio >= 1 ? NSSize(width: side, height: side / ratio) : NSSize(width: side * ratio, height: side)
            item.setDraggingFrame(NSRect(x: origin.x - size.width / 2 + offset, y: origin.y - size.height / 2 - offset,
                                         width: size.width, height: size.height), contents: icon)
            return item
        }
        beginDraggingSession(with: items, event: event, source: self)
    }

    override func mouseUp(with event: NSEvent) {
        // 끌기를 시작하지 않은 채 손을 떼면 클릭.
        if mouseDownEvent != nil, event.clickCount == 1 { onClick?() }
        mouseDownEvent = nil
    }

    func draggingSession(_ session: NSDraggingSession, sourceOperationMaskFor context: NSDraggingContext) -> NSDragOperation {
        context == .outsideApplication ? [.copy, .generic] : []
    }
}

// MARK: - 노치로 끌어오기 (드롭 대상)

/// 아일랜드 창의 내용 뷰 (SwiftUI 를 감싼 컨테이너). 파일을 끌어 노치에 올리면 펼치고 드롭 영역을 보여 준다.
final class IslandDropView: NSView {
    /// 마우스가 아일랜드 창에 들어오거나 안에서 움직이거나 나갈 때 (전역 마우스 감시 대신 추적 영역).
    var onMouseActivity: () -> Void = {}
    var onDragEntered: () -> Void = {}
    var onDragExited: () -> Void = {}
    var onDropFiles: ([URL]) -> Bool = { _ in false }
    /// 보관함을 끄면 파일 드래그를 받지 않는다.
    var acceptsFiles = true {
        didSet {
            guard acceptsFiles != oldValue else { return }
            if acceptsFiles { registerForDraggedTypes([.fileURL]) } else { unregisterDraggedTypes() }
        }
    }

    init(content: NSView) {
        super.init(frame: .zero)
        content.autoresizingMask = [.width, .height]
        content.frame = bounds
        addSubview(content)
        registerForDraggedTypes([.fileURL])
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError() }

    override func updateTrackingAreas() {
        super.updateTrackingAreas()
        trackingAreas.filter { $0.owner === self }.forEach(removeTrackingArea)
        addTrackingArea(NSTrackingArea(rect: .zero, options: [.mouseEnteredAndExited, .mouseMoved, .activeAlways, .inVisibleRect],
                                       owner: self, userInfo: nil))
    }

    override func mouseEntered(with event: NSEvent) { onMouseActivity() }
    override func mouseMoved(with event: NSEvent) { onMouseActivity() }
    override func mouseExited(with event: NSEvent) { onMouseActivity() }

    static func fileURLs(from pasteboard: NSPasteboard) -> [URL] {
        (pasteboard.readObjects(forClasses: [NSURL.self], options: [.urlReadingFileURLsOnly: true]) as? [URL]) ?? []
    }

    override func draggingEntered(_ sender: NSDraggingInfo) -> NSDragOperation {
        guard acceptsFiles, !Self.fileURLs(from: sender.draggingPasteboard).isEmpty else { return [] }
        onDragEntered()
        return .copy
    }

    override func draggingUpdated(_ sender: NSDraggingInfo) -> NSDragOperation {
        acceptsFiles && !Self.fileURLs(from: sender.draggingPasteboard).isEmpty ? .copy : []
    }

    override func draggingExited(_ sender: NSDraggingInfo?) {
        onDragExited()
    }

    override func prepareForDragOperation(_ sender: NSDraggingInfo) -> Bool { acceptsFiles }

    override func performDragOperation(_ sender: NSDraggingInfo) -> Bool {
        onDropFiles(Self.fileURLs(from: sender.draggingPasteboard))
    }
}
