import AppKit
import Carbon.HIToolbox
import SwiftUI
import IsletCore

/// 키 입력을 받는(키 창이 되는) 비활성화 패널: 앞의 앱을 그대로 활성 상태로 두고 검색어만 받는다.
final class ClipboardPanel: NSPanel {
    override var canBecomeKey: Bool { true }
    override var canBecomeMain: Bool { false }
}

@MainActor
final class ClipboardPopupModel: ObservableObject {
    @Published var query = "" { didSet { selection = 0 } }
    @Published var selection = 0
    let history: ClipboardHistory
    var onPaste: (ClipItem) -> Void = { _ in }
    var onCopyOnly: (ClipItem) -> Void = { _ in }
    var onClose: () -> Void = {}

    init(history: ClipboardHistory) {
        self.history = history
    }

    var items: [ClipItem] { history.filtered(query) }

    var selectedItem: ClipItem? {
        let list = items
        return list.indices.contains(selection) ? list[selection] : nil
    }

    func move(_ delta: Int) {
        let count = items.count
        guard count > 0 else { return }
        selection = min(max(selection + delta, 0), count - 1)
    }

    func paste(at index: Int? = nil) {
        let list = items
        let i = index ?? selection
        guard list.indices.contains(i) else { return }
        onPaste(list[i])
    }

    func togglePinSelected() {
        guard let item = selectedItem else { return }
        history.togglePin(item.id)
        // 고정하면 위로 올라가므로 같은 항목을 계속 가리키게.
        if let index = items.firstIndex(where: { $0.id == item.id }) { selection = index }
    }

    func deleteSelected() {
        guard let item = selectedItem else { return }
        history.remove(item.id)
        selection = min(selection, max(items.count - 1, 0))
    }
}

/// ⌘⇧V 로 여는 검색 가능한 클립보드 기록 팝업.
@MainActor
final class ClipboardPopupController: NSObject, NSWindowDelegate {
    static let size = CGSize(width: 460, height: 500)
    private let history: ClipboardHistory
    private var panel: ClipboardPanel?
    private var keyMonitor: Any?
    private var model: ClipboardPopupModel?
    /// 마지막으로 앞에 있던 다른 앱 (메뉴바 패널에서 열어 Islet 이 활성화된 경우 붙여넣을 곳).
    private var lastExternalApp: NSRunningApplication?
    private var activationObserver: NSObjectProtocol?

    init(history: ClipboardHistory) {
        self.history = history
        super.init()
        lastExternalApp = Self.externalFrontmost()
        activationObserver = NSWorkspace.shared.notificationCenter.addObserver(
            forName: NSWorkspace.didActivateApplicationNotification, object: nil, queue: .main) { [weak self] note in
            let app = note.userInfo?[NSWorkspace.applicationUserInfoKey] as? NSRunningApplication
            MainActor.assumeIsolated {
                if let app, app.processIdentifier != ProcessInfo.processInfo.processIdentifier { self?.lastExternalApp = app }
            }
        }
    }

    private static func externalFrontmost() -> NSRunningApplication? {
        let app = NSWorkspace.shared.frontmostApplication
        return app?.processIdentifier == ProcessInfo.processInfo.processIdentifier ? nil : app
    }

    var isVisible: Bool { panel?.isVisible == true }

    func toggle() {
        isVisible ? close() : show()
    }

    func show() {
        let model = ClipboardPopupModel(history: history)
        model.onPaste = { [weak self] in self?.paste($0) }
        model.onCopyOnly = { [weak self] item in
            guard let self else { return }
            ClipboardPaster.write(item, history: self.history)
            self.close()
        }
        model.onClose = { [weak self] in self?.close() }
        self.model = model

        let panel = self.panel ?? makePanel()
        self.panel = panel
        panel.contentView = NSHostingView(rootView: ClipboardPopupView(model: model))
        panel.setFrame(frame(for: panel), display: true)
        panel.makeKeyAndOrderFront(nil)
        installKeyMonitor()
    }

    func close() {
        removeKeyMonitor()
        panel?.orderOut(nil)
        model = nil
    }

    private func makePanel() -> ClipboardPanel {
        let panel = ClipboardPanel(contentRect: NSRect(origin: .zero, size: Self.size),
                                   styleMask: [.nonactivatingPanel, .titled, .fullSizeContentView],
                                   backing: .buffered, defer: false)
        panel.titleVisibility = .hidden
        panel.titlebarAppearsTransparent = true
        [.closeButton, .miniaturizeButton, .zoomButton].forEach { panel.standardWindowButton($0)?.isHidden = true }
        panel.isOpaque = false
        panel.backgroundColor = .clear
        panel.hasShadow = true
        panel.level = .floating
        panel.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .transient, .ignoresCycle]
        panel.hidesOnDeactivate = false
        panel.isReleasedWhenClosed = false
        panel.isMovableByWindowBackground = true
        panel.title = "클립보드 기록"
        panel.delegate = self
        return panel
    }

    /// 마우스가 있는 화면 가운데 위쪽.
    private func frame(for panel: NSPanel) -> NSRect {
        let mouse = NSEvent.mouseLocation
        let screen = NSScreen.screens.first { $0.frame.contains(mouse) } ?? NSScreen.main
        let visible = screen?.visibleFrame ?? NSRect(x: 0, y: 0, width: 1440, height: 900)
        let x = visible.midX - Self.size.width / 2
        let y = visible.maxY - Self.size.height - min(140, visible.height * 0.12)
        return NSRect(x: x.rounded(), y: y.rounded(), width: Self.size.width, height: Self.size.height)
    }

    private func paste(_ item: ClipItem) {
        ClipboardPaster.write(item, history: history)
        close()
        // Islet 이 앞에 와 있으면(메뉴바 패널에서 연 경우) 원래 앱을 다시 앞으로.
        var delay = 0.08
        if NSApp.isActive, let target = lastExternalApp, !target.isTerminated {
            target.activate()
            delay = 0.25
        }
        // 패널이 내려가 키 입력이 원래 앱으로 돌아간 뒤에 ⌘V.
        DispatchQueue.main.asyncAfter(deadline: .now() + delay) {
            if !ClipboardPaster.sendPasteKeystroke() {
                IsletEvents.post(IsletEvent(kind: .general, symbol: "doc.on.clipboard", title: "복사했습니다",
                                            detail: "⌘V 로 붙여넣으세요 (자동 붙여넣기는 손쉬운 사용 권한 필요)"))
            }
        }
    }

    // MARK: 키보드

    private func installKeyMonitor() {
        removeKeyMonitor()
        keyMonitor = NSEvent.addLocalMonitorForEvents(matching: .keyDown) { [weak self] event in
            // 로컬 모니터는 메인 스레드에서 불린다.
            nonisolated(unsafe) let event = event
            let handled = MainActor.assumeIsolated { () -> Bool in
                guard let self, let model = self.model, event.window === self.panel else { return false }
                return self.handle(event, model: model)
            }
            return handled ? nil : event
        }
    }

    private func removeKeyMonitor() {
        if let keyMonitor { NSEvent.removeMonitor(keyMonitor) }
        keyMonitor = nil
    }

    /// 처리했으면 true (이벤트를 삼킴).
    private func handle(_ event: NSEvent, model: ClipboardPopupModel) -> Bool {
        let flags = event.modifierFlags.intersection([.command, .option, .control, .shift])
        switch Int(event.keyCode) {
        case kVK_DownArrow: model.move(1); return true
        case kVK_UpArrow: model.move(-1); return true
        case kVK_PageDown: model.move(8); return true
        case kVK_PageUp: model.move(-8); return true
        case kVK_Return, kVK_ANSI_KeypadEnter:
            if flags == .option, let item = model.selectedItem { model.onCopyOnly(item) } else { model.paste() }
            return true
        case kVK_Escape:
            if model.query.isEmpty { close() } else { model.query = "" }
            return true
        case kVK_Delete where flags == .command, kVK_ForwardDelete where flags == .command:
            model.deleteSelected(); return true
        case kVK_ANSI_P where flags == .command:
            model.togglePinSelected(); return true
        default:
            // ⌘1 ~ ⌘9: 그 번째 항목 바로 붙여넣기.
            if flags == .command, let digit = Self.digitKeys.firstIndex(of: Int(event.keyCode)) {
                model.paste(at: digit)
                return true
            }
            return false
        }
    }

    private static let digitKeys = [kVK_ANSI_1, kVK_ANSI_2, kVK_ANSI_3, kVK_ANSI_4, kVK_ANSI_5, kVK_ANSI_6, kVK_ANSI_7, kVK_ANSI_8, kVK_ANSI_9]

    /// 바깥을 누르는 등 키 창이 아니게 되면 닫는다.
    func windowDidResignKey(_ notification: Notification) {
        close()
    }
}

struct ClipboardPopupView: View {
    @ObservedObject var model: ClipboardPopupModel
    @ObservedObject var history: ClipboardHistory
    @FocusState private var searchFocused: Bool

    init(model: ClipboardPopupModel) {
        self.model = model
        self.history = model.history
    }

    var body: some View {
        let items = model.items
        VStack(spacing: 0) {
            HStack(spacing: 8) {
                Image(systemName: "magnifyingglass").foregroundStyle(.secondary)
                TextField("클립보드 기록 검색", text: $model.query)
                    .textFieldStyle(.plain)
                    .font(.system(size: 15))
                    .focused($searchFocused)
                Text("\(items.count)개").font(.caption).foregroundStyle(.tertiary).monospacedDigit()
            }
            .padding(.horizontal, 14)
            .padding(.top, 14)
            .padding(.bottom, 10)
            Divider()
            if items.isEmpty {
                VStack(spacing: 8) {
                    Image(systemName: model.query.isEmpty ? "doc.on.clipboard" : "magnifyingglass")
                        .font(.system(size: 28)).foregroundStyle(.tertiary)
                    Text(model.query.isEmpty ? "아직 복사한 기록이 없습니다" : "‘\(model.query)’ 와 맞는 기록이 없습니다")
                        .foregroundStyle(.secondary)
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)
            } else {
                ScrollViewReader { proxy in
                    ScrollView {
                        LazyVStack(spacing: 2) {
                            ForEach(Array(items.enumerated()), id: \.element.id) { index, item in
                                ClipRow(item: item, index: index, selected: index == model.selection, history: history)
                                    .id(item.id)
                                    .onTapGesture { model.paste(at: index) }
                                    .onHover { if $0 { model.selection = index } }
                                    .contextMenu {
                                        Button("붙여넣기") { model.paste(at: index) }
                                        Button("복사만 하기") { model.onCopyOnly(item) }
                                        Button(item.pinned ? "고정 해제" : "고정") { history.togglePin(item.id) }
                                        Divider()
                                        Button("삭제") { history.remove(item.id) }
                                    }
                            }
                        }
                        .padding(6)
                    }
                    .onChange(of: model.selection) { _, new in
                        if items.indices.contains(new) { proxy.scrollTo(items[new].id) }
                    }
                }
            }
            Divider()
            HStack(spacing: 12) {
                KeyHint(key: "↩", text: "붙여넣기")
                KeyHint(key: "⌥↩", text: "복사만")
                KeyHint(key: "⌘P", text: "고정")
                KeyHint(key: "⌘⌫", text: "삭제")
                Spacer()
                KeyHint(key: "esc", text: "닫기")
            }
            .padding(.horizontal, 14)
            .padding(.vertical, 8)
        }
        .frame(width: ClipboardPopupController.size.width, height: ClipboardPopupController.size.height)
        .background(.regularMaterial, in: RoundedRectangle(cornerRadius: 16, style: .continuous))
        .overlay(RoundedRectangle(cornerRadius: 16, style: .continuous).strokeBorder(.separator.opacity(0.6), lineWidth: 0.5))
        .onAppear { searchFocused = true }
    }
}

private struct KeyHint: View {
    let key: String
    let text: String

    var body: some View {
        HStack(spacing: 4) {
            Text(key)
                .font(.system(size: 10.5, weight: .semibold).monospaced())
                .padding(.horizontal, 5).padding(.vertical, 1.5)
                .background(.quaternary, in: RoundedRectangle(cornerRadius: 4))
            Text(text).font(.system(size: 11)).foregroundStyle(.secondary)
        }
    }
}

struct ClipRow: View {
    let item: ClipItem
    let index: Int
    let selected: Bool
    let history: ClipboardHistory

    var body: some View {
        HStack(spacing: 10) {
            leading
                .frame(width: 34, height: 34)
            VStack(alignment: .leading, spacing: 2) {
                Text(item.title.isEmpty ? " " : item.title)
                    .font(.system(size: 13))
                    .lineLimit(item.kind == .text ? 2 : 1)
                    .truncationMode(.tail)
                HStack(spacing: 5) {
                    if let bid = item.sourceBundleID, let icon = ClipIcons.appIcon(bid) {
                        Image(nsImage: icon).resizable().frame(width: 12, height: 12)
                    }
                    Text(item.date, format: .relative(presentation: .named))
                }
                .font(.system(size: 11))
                .foregroundStyle(selected ? Color.white.opacity(0.75) : Color.secondary)
            }
            Spacer(minLength: 4)
            if item.pinned {
                Image(systemName: "pin.fill").font(.system(size: 11)).rotationEffect(.degrees(35))
                    .foregroundStyle(selected ? Color.white : Color.orange)
            }
            if index < 9 {
                Text("⌘\(index + 1)").font(.system(size: 11).monospacedDigit())
                    .foregroundStyle(selected ? Color.white.opacity(0.8) : Color.secondary.opacity(0.7))
            }
        }
        .padding(.horizontal, 8)
        .padding(.vertical, 6)
        .foregroundStyle(selected ? Color.white : Color.primary)
        .background(selected ? AnyShapeStyle(Color.accentColor) : AnyShapeStyle(.clear), in: RoundedRectangle(cornerRadius: 9, style: .continuous))
        .contentShape(Rectangle())
    }

    @ViewBuilder
    private var leading: some View {
        switch item.kind {
        case .image:
            if let url = history.imageURL(for: item), let image = ClipIcons.thumbnail(url) {
                Image(nsImage: image).resizable().aspectRatio(contentMode: .fill)
                    .frame(width: 34, height: 34)
                    .clipShape(RoundedRectangle(cornerRadius: 6, style: .continuous))
            } else {
                symbol("photo")
            }
        case .files:
            if let path = item.paths?.first {
                Image(nsImage: NSWorkspace.shared.icon(forFile: path)).resizable()
            } else {
                symbol("doc")
            }
        case .text:
            symbol(item.text.map(Self.looksLikeLink) == true ? "link" : "text.alignleft")
        }
    }

    private func symbol(_ name: String) -> some View {
        Image(systemName: name)
            .font(.system(size: 14, weight: .medium))
            .foregroundStyle(selected ? Color.white : Color.secondary)
            .frame(width: 34, height: 34)
            .background((selected ? Color.white.opacity(0.2) : Color.secondary.opacity(0.12)), in: RoundedRectangle(cornerRadius: 7, style: .continuous))
    }

    static func looksLikeLink(_ text: String) -> Bool {
        let t = text.trimmingCharacters(in: .whitespacesAndNewlines)
        return (t.hasPrefix("http://") || t.hasPrefix("https://")) && !t.contains(" ")
    }
}

@MainActor
enum ClipIcons {
    private static let thumbnails = NSCache<NSString, NSImage>()
    private static var apps: [String: NSImage?] = [:]

    static func thumbnail(_ url: URL) -> NSImage? {
        if let cached = thumbnails.object(forKey: url.path as NSString) { return cached }
        guard let image = NSImage(contentsOf: url) else { return nil }
        let size = NSSize(width: 68, height: 68)
        let thumb = NSImage(size: size, flipped: false) { rect in
            let s = image.size
            let scale = max(rect.width / max(s.width, 1), rect.height / max(s.height, 1))
            let w = s.width * scale, h = s.height * scale
            image.draw(in: NSRect(x: (rect.width - w) / 2, y: (rect.height - h) / 2, width: w, height: h))
            return true
        }
        thumbnails.setObject(thumb, forKey: url.path as NSString)
        return thumb
    }

    static func appIcon(_ bundleID: String) -> NSImage? {
        if let cached = apps[bundleID] { return cached }
        let icon = NSWorkspace.shared.urlForApplication(withBundleIdentifier: bundleID).map { NSWorkspace.shared.icon(forFile: $0.path) }
        apps[bundleID] = icon
        return icon
    }
}
