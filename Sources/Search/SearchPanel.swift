import AppKit
import Carbon.HIToolbox
import SwiftUI
import IsletCore

/// 키 입력을 받는(키 창이 되는) 비활성화 패널: 앞의 앱을 그대로 활성 상태로 둔다.
/// 그래서 입력 소스도 사용자가 마지막으로 쓰던 것이 그대로 이어지고, 창 정렬 같은 명령은 원래 앱의 창에 적용된다.
final class SearchPanel: NSPanel {
    override var canBecomeKey: Bool { true }
    override var canBecomeMain: Bool { false }
}

/// 화면 가운데 위쪽에 뜨는 검색창.
@MainActor
final class SearchPanelController: NSObject, NSWindowDelegate {
    static let width: CGFloat = 680
    static let fieldHeight: CGFloat = 58
    static let rowHeight: CGFloat = 46
    static let footerHeight: CGFloat = 32

    private let settings: SearchSettings
    private let usage: SearchUsageStore
    private let catalog = SearchCatalog()
    private var panel: SearchPanel?
    private var model: SearchModel?
    private var keyMonitor: Any?
    private var topLeft: NSPoint = .zero

    /// 열 때마다 새로 받는 명령 목록과 창 목록 읽기 (앱이 이어 준다).
    var commands: () -> [SearchCommand] = { [] }
    var loadWindows: (@Sendable () async -> [SearchWindow])?

    init(settings: SearchSettings, usage: SearchUsageStore) {
        self.settings = settings
        self.usage = usage
        super.init()
    }

    var isVisible: Bool { panel?.isVisible == true }

    func toggle() { isVisible ? close() : show() }

    func show() {
        if isVisible { panel?.makeKeyAndOrderFront(nil); return }
        catalog.open(commands: settings.values.searchCommands ? commands() : [],
                     loadWindows: settings.values.searchWindows ? loadWindows : nil)
        let model = SearchModel(settings: settings, usage: usage, catalog: catalog)
        model.onPerform = { [weak self] item, reveal in self?.perform(item, reveal: reveal) }
        model.onClose = { [weak self] in self?.close() }
        catalog.onChange = { [weak model] in model?.sourcesChanged() }
        self.model = model

        let panel = self.panel ?? makePanel()
        self.panel = panel
        let host = NSHostingView(rootView: SearchView(model: model, onHeightChange: { [weak self] in self?.resize() }))
        panel.contentView = host
        topLeft = Self.topLeft()
        resize()
        panel.makeKeyAndOrderFront(nil)
        installKeyMonitor()
    }

    func close() {
        removeKeyMonitor()
        model?.stop()
        model = nil
        catalog.close()
        catalog.onChange = {}
        panel?.orderOut(nil)
        panel?.contentView = nil
    }

    private func makePanel() -> SearchPanel {
        let panel = SearchPanel(contentRect: NSRect(x: 0, y: 0, width: Self.width, height: Self.fieldHeight),
                                styleMask: [.nonactivatingPanel, .borderless, .fullSizeContentView],
                                backing: .buffered, defer: false)
        panel.isOpaque = false
        panel.backgroundColor = .clear
        panel.hasShadow = true
        panel.level = .floating
        panel.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .transient, .ignoresCycle]
        panel.hidesOnDeactivate = false
        panel.isReleasedWhenClosed = false
        panel.isMovableByWindowBackground = false
        panel.title = "검색"
        panel.delegate = self
        return panel
    }

    /// 마우스가 있는 화면의 가운데 위쪽 (높이가 바뀌어도 위쪽 가장자리는 그대로).
    private static func topLeft() -> NSPoint {
        let mouse = NSEvent.mouseLocation
        let screen = NSScreen.screens.first { $0.frame.contains(mouse) } ?? NSScreen.main
        let visible = screen?.visibleFrame ?? NSRect(x: 0, y: 0, width: 1440, height: 900)
        let top = visible.maxY - (visible.height * 0.2).rounded()
        return NSPoint(x: (visible.midX - width / 2).rounded(), y: top)
    }

    static func height(rows: Int, hasFooter: Bool) -> CGFloat {
        let list = rows > 0 ? CGFloat(min(rows, SearchModel.visibleRows)) * rowHeight + 13 : 0
        return fieldHeight + list + (hasFooter ? footerHeight : 0)
    }

    private func resize() {
        guard let panel, let model else { return }
        let height = Self.height(rows: model.items.count, hasFooter: !model.items.isEmpty)
        panel.setFrame(NSRect(x: topLeft.x, y: topLeft.y - height, width: Self.width, height: height), display: true)
    }

    private func perform(_ item: SearchItem, reveal: Bool) {
        close()
        if reveal, let url = item.revealURL {
            NSWorkspace.shared.activateFileViewerSelecting([url])
            return
        }
        switch item.action {
        case .open(let url):
            NSWorkspace.shared.open(url)
        case .openApp(let url):
            let config = NSWorkspace.OpenConfiguration()
            config.activates = true
            NSWorkspace.shared.openApplication(at: url, configuration: config) { _, error in
                if let error { IsletLog.search.error("앱 열기 실패: \(error.localizedDescription, privacy: .public)") }
            }
        case .run(let action):
            action()
        case .copy(let text):
            NSPasteboard.general.clearContents()
            NSPasteboard.general.setString(text, forType: .string)
            IsletEvents.post(IsletEvent(kind: .general, symbol: "doc.on.doc", title: "복사했습니다", detail: text))
        case .web(let url):
            NSWorkspace.shared.open(url)
        case .fill:
            break
        }
    }

    // MARK: 키보드 (⌘ 조합 — ↑↓·↩·esc 는 검색 칸이 처리)

    private func installKeyMonitor() {
        removeKeyMonitor()
        keyMonitor = NSEvent.addLocalMonitorForEvents(matching: .keyDown) { [weak self] event in
            nonisolated(unsafe) let event = event
            let handled = MainActor.assumeIsolated { () -> Bool in
                guard let self, let model = self.model, event.window === self.panel else { return false }
                return Self.handleCommandKey(event, model: model)
            }
            return handled ? nil : event
        }
    }

    private func removeKeyMonitor() {
        if let keyMonitor { NSEvent.removeMonitor(keyMonitor) }
        keyMonitor = nil
    }

    private static let digitKeys = [kVK_ANSI_1, kVK_ANSI_2, kVK_ANSI_3, kVK_ANSI_4, kVK_ANSI_5, kVK_ANSI_6, kVK_ANSI_7, kVK_ANSI_8, kVK_ANSI_9]

    private static func handleCommandKey(_ event: NSEvent, model: SearchModel) -> Bool {
        let flags = event.modifierFlags.intersection([.command, .option, .control, .shift])
        guard flags == .command else { return false }
        switch Int(event.keyCode) {
        case kVK_Return, kVK_ANSI_KeypadEnter:
            model.perform(reveal: true)
            return true
        case kVK_ANSI_W:
            model.onClose()
            return true
        default:
            if let digit = digitKeys.firstIndex(of: Int(event.keyCode)) {
                model.perform(at: digit)
                return true
            }
            return false
        }
    }

    /// 바깥을 누르는 등 키 창이 아니게 되면 닫는다.
    func windowDidResignKey(_ notification: Notification) {
        close()
    }
}

// MARK: - 화면

struct SearchView: View {
    @ObservedObject var model: SearchModel
    let onHeightChange: () -> Void

    var body: some View {
        let items = model.items
        VStack(spacing: 0) {
            HStack(spacing: 12) {
                Image(systemName: "magnifyingglass")
                    .font(.system(size: 19, weight: .medium))
                    .foregroundStyle(.secondary)
                SearchField(text: $model.query, placeholder: "앱·파일·계산·명령 검색", onCommand: handle)
                    .frame(height: 30)
                if model.searchingFiles {
                    ProgressView().controlSize(.small).transition(.opacity)
                }
            }
            .padding(.horizontal, 18)
            .frame(height: SearchPanelController.fieldHeight)
            if !items.isEmpty {
                Divider().opacity(0.6)
                ScrollViewReader { proxy in
                    ScrollView {
                        LazyVStack(spacing: 0) {
                            ForEach(Array(items.enumerated()), id: \.element.id) { index, item in
                                SearchRow(item: item, index: index, selected: index == model.selection)
                                    .id(item.id)
                                    .onTapGesture { model.perform(at: index, reveal: NSEvent.modifierFlags.contains(.command)) }
                                    .onHover { if $0 { model.selection = index } }
                            }
                        }
                        .padding(6)
                    }
                    .scrollIndicators(items.count > SearchModel.visibleRows ? .automatic : .never)
                    .onChange(of: model.selection) { _, new in
                        if items.indices.contains(new) { proxy.scrollTo(items[new].id) }
                    }
                }
                footer
            }
        }
        .frame(width: SearchPanelController.width)
        .frame(maxHeight: .infinity, alignment: .top)
        .background(.regularMaterial, in: RoundedRectangle(cornerRadius: 18, style: .continuous))
        .overlay(RoundedRectangle(cornerRadius: 18, style: .continuous).strokeBorder(.separator.opacity(0.6), lineWidth: 0.5))
        .ignoresSafeArea()
        .onChange(of: items.count) { _, _ in onHeightChange() }
    }

    private var footer: some View {
        HStack(spacing: 10) {
            if let item = model.selectedItem {
                SearchKeyHint(key: "↩", text: item.primaryHint)
                if item.revealURL != nil { SearchKeyHint(key: "⌘↩", text: "Finder 에서 보기") }
            }
            SearchKeyHint(key: "⌘1–9", text: "바로 고르기")
            Spacer()
            if model.query.trimmingCharacters(in: .whitespaces).isEmpty {
                Text("자주 쓰는 항목").font(.system(size: 11)).foregroundStyle(.tertiary)
            }
            SearchKeyHint(key: "esc", text: "닫기")
        }
        .padding(.horizontal, 14)
        .frame(height: SearchPanelController.footerHeight)
        .overlay(alignment: .top) { Divider().opacity(0.6) }
    }

    /// 검색 칸이 넘겨 준 키 동작. 처리했으면 true.
    private func handle(_ command: SearchField.Command) -> Bool {
        switch command {
        case .up: model.move(-1)
        case .down: model.move(1)
        case .pageUp: model.move(-SearchModel.visibleRows)
        case .pageDown: model.move(SearchModel.visibleRows)
        case .submit: model.perform()
        case .cancel: model.onClose()
        }
        return true
    }
}

struct SearchKeyHint: View {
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

struct SearchRow: View {
    let item: SearchItem
    let index: Int
    let selected: Bool

    var body: some View {
        HStack(spacing: 11) {
            icon.frame(width: 30, height: 30)
            VStack(alignment: .leading, spacing: 1) {
                Text(item.title)
                    .font(.system(size: item.kind == .calculation || item.kind == .conversion ? 15 : 13.5,
                                  weight: item.kind == .calculation || item.kind == .conversion ? .semibold : .medium))
                    .lineLimit(1).truncationMode(.middle)
                if !item.subtitle.isEmpty {
                    Text(item.subtitle)
                        .font(.system(size: 11))
                        .lineLimit(1).truncationMode(.middle)
                        .foregroundStyle(selected ? Color.white.opacity(0.75) : Color.secondary)
                }
            }
            Spacer(minLength: 8)
            Text(item.kind.label)
                .font(.system(size: 10.5, weight: .medium))
                .foregroundStyle(selected ? Color.white.opacity(0.8) : Color.secondary)
                .padding(.horizontal, 6).padding(.vertical, 2)
                .background((selected ? Color.white.opacity(0.18) : Color.secondary.opacity(0.12)), in: Capsule())
            if index < 9 {
                Text("⌘\(index + 1)").font(.system(size: 11).monospacedDigit())
                    .foregroundStyle(selected ? Color.white.opacity(0.8) : Color.secondary.opacity(0.7))
                    .frame(width: 24, alignment: .trailing)
            }
        }
        .padding(.horizontal, 9)
        .frame(height: SearchPanelController.rowHeight)
        .foregroundStyle(selected ? Color.white : Color.primary)
        .background(selected ? AnyShapeStyle(Color.accentColor) : AnyShapeStyle(.clear), in: RoundedRectangle(cornerRadius: 10, style: .continuous))
        .contentShape(Rectangle())
    }

    @ViewBuilder
    private var icon: some View {
        switch item.icon {
        case .file(let path):
            Image(nsImage: SearchIcons.icon(forFile: path)).resizable().interpolation(.high)
        case .image(let image):
            Image(nsImage: image).resizable()
        case .symbol(let name, let tint):
            Image(systemName: name)
                .font(.system(size: 14, weight: .semibold))
                .foregroundStyle(selected ? Color.accentColor : Color.white)
                .frame(width: 28, height: 28)
                .background(selected ? Color.white : tint, in: RoundedRectangle(cornerRadius: 7, style: .continuous))
        }
    }
}

@MainActor
enum SearchIcons {
    private static let cache = NSCache<NSString, NSImage>()

    static func icon(forFile path: String) -> NSImage {
        if let cached = cache.object(forKey: path as NSString) { return cached }
        let icon = NSWorkspace.shared.icon(forFile: path)
        icon.size = NSSize(width: 32, height: 32)
        cache.setObject(icon, forKey: path as NSString)
        return icon
    }
}

// MARK: - 검색 칸

/// 한글 조합 중인 글자까지 바로 검색어로 넘기는 입력 칸.
/// ↑↓·↩·esc 는 입력기 처리가 끝난 뒤(조합 확정 뒤) 받는다.
struct SearchField: NSViewRepresentable {
    enum Command { case up, down, pageUp, pageDown, submit, cancel }

    @Binding var text: String
    let placeholder: String
    let onCommand: (Command) -> Bool

    func makeNSView(context: Context) -> NSTextField {
        let field = FocusingTextField()
        field.isBordered = false
        field.drawsBackground = false
        field.focusRingType = .none
        field.font = .systemFont(ofSize: 21, weight: .regular)
        field.placeholderString = placeholder
        field.cell?.usesSingleLineMode = true
        field.cell?.wraps = false
        field.cell?.isScrollable = true
        field.delegate = context.coordinator
        field.stringValue = text
        return field
    }

    func updateNSView(_ field: NSTextField, context: Context) {
        context.coordinator.parent = self
        // 조합 중에는 바깥 값으로 덮어쓰지 않는다.
        if let editor = field.currentEditor() as? NSTextView, editor.hasMarkedText() { return }
        if field.stringValue != text { field.stringValue = text }
    }

    func makeCoordinator() -> Coordinator { Coordinator(self) }

    final class Coordinator: NSObject, NSTextFieldDelegate {
        var parent: SearchField

        init(_ parent: SearchField) { self.parent = parent }

        func controlTextDidChange(_ notification: Notification) {
            guard let field = notification.object as? NSTextField else { return }
            // 필드 편집기의 글에는 아직 조합 중인 글자도 들어 있다.
            let current = (field.currentEditor() as? NSTextView)?.string ?? field.stringValue
            if parent.text != current { parent.text = current }
        }

        func control(_ control: NSControl, textView: NSTextView, doCommandBy selector: Selector) -> Bool {
            switch selector {
            case #selector(NSResponder.moveUp(_:)): parent.onCommand(.up)
            case #selector(NSResponder.moveDown(_:)): parent.onCommand(.down)
            case #selector(NSResponder.scrollPageUp(_:)), #selector(NSResponder.pageUp(_:)): parent.onCommand(.pageUp)
            case #selector(NSResponder.scrollPageDown(_:)), #selector(NSResponder.pageDown(_:)): parent.onCommand(.pageDown)
            case #selector(NSResponder.insertNewline(_:)): parent.onCommand(.submit)
            case #selector(NSResponder.cancelOperation(_:)): parent.onCommand(.cancel)
            default: false
            }
        }
    }
}

/// 창에 붙자마자 입력 칸이 키 입력을 받도록.
final class FocusingTextField: NSTextField {
    override func viewDidMoveToWindow() {
        super.viewDidMoveToWindow()
        guard let window else { return }
        DispatchQueue.main.async { [weak self] in
            guard let self else { return }
            window.makeFirstResponder(self)
            // 커서를 끝으로.
            self.currentEditor()?.selectedRange = NSRange(location: self.stringValue.utf16.count, length: 0)
        }
    }
}
