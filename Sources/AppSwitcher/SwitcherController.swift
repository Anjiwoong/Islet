import AppKit
import Carbon.HIToolbox
import SwiftUI
import IsletCore

/// 단축키 처리와 스위처 패널 표시.
///
/// 흐름: 단축키(기본 ⌥Tab) → 창 목록 수집 → 수정키를 누르고 있는 동안 Tab/⇧Tab/방향키로 이동
/// → 수정키를 떼면 선택한 창을 앞으로. 수정키 해제는 권한이 필요 없는 `CGEventSource.flagsState` 폴링으로 감지하고,
/// 스위처가 열려 있는 동안에만 ⇧Tab·방향키·Esc·↩ 단축키를 임시로 등록한다.
@MainActor
final class SwitcherController {
    private enum State { case idle, pending, shown }

    private let store: AppSwitcherStore
    private let model = SwitcherModel()
    private var state = State.idle
    private var mainToken: HotKeyCenter.Token?
    private var tempTokens: [HotKeyCenter.Token] = []
    private var pollTimer: Timer?
    private var thumbnailTask: Task<Void, Never>?
    private var activeCombo: KeyCombo?
    private lazy var panel = makePanel()

    /// 빠르게 눌렀다 떼면 패널 없이 바로 직전 창으로 전환한다.
    private let showDelay: TimeInterval = 0.12

    init(store: AppSwitcherStore) {
        self.store = store
        model.onPick = { [weak self] index in
            self?.model.selection.index = index
            self?.commit()
        }
    }

    func registerHotKey() {
        unregisterHotKey()
        store.registrationError = nil
        guard let combo = store.settings.combo else { return }
        switch HotKeyCenter.shared.register(combo, handler: { [weak self] in self?.trigger() }) {
        case .success(let token): mainToken = token
        case .failure(.alreadyTaken): store.registrationError = "다른 앱·기능이 이미 사용 중인 단축키입니다."
        case .failure(.failed(let status)): store.registrationError = "단축키 등록 실패 (\(status))"
        }
    }

    func unregisterHotKey() {
        end()
        if let mainToken { HotKeyCenter.shared.unregister(mainToken) }
        mainToken = nil
    }

    // MARK: - 흐름

    private func trigger() {
        if state == .idle { begin() } else { move { $0.next() } }
    }

    private func begin() {
        guard let combo = store.settings.combo else { return }
        let items = WindowEnumerator.items()
        guard !items.isEmpty else { NSSound.beep(); return }
        activeCombo = combo

        let screen = NSScreen.screens.first { NSMouseInRect(NSEvent.mouseLocation, $0.frame, false) } ?? NSScreen.main
        let visible = screen?.visibleFrame ?? .zero
        let thumbnails = store.settings.showThumbnails && ThumbnailProvider.isAvailable
        let tile = SwitcherMetrics.tileSize(thumbnails: thumbnails)
        let columns = SwitcherSelection.columns(count: items.count, tileWidth: tile.width, spacing: SwitcherMetrics.spacing,
                                                availableWidth: visible.width * 0.9 - SwitcherMetrics.padding * 2)
        model.items = items
        model.thumbnails = [:]
        model.showThumbnails = thumbnails
        model.selection = SwitcherSelection(count: items.count, columns: columns)

        state = .pending
        registerTemporaryHotKeys(for: combo)
        pollTimer = Timer.scheduledTimer(withTimeInterval: 0.02, repeats: true) { [weak self] _ in
            MainActor.assumeIsolated { self?.checkModifiers() }
        }
        DispatchQueue.main.asyncAfter(deadline: .now() + showDelay) { [weak self] in
            guard let self, self.state == .pending else { return }
            self.showPanel(on: visible, tile: tile, columns: columns, count: items.count)
        }
    }

    private func move(_ change: (inout SwitcherSelection) -> Void) {
        guard state != .idle else { return }
        change(&model.selection)
    }

    private func checkModifiers() {
        guard let combo = activeCombo else { return end() }
        let flags = CGEventSource.flagsState(.combinedSessionState)
        let required: [(Int, CGEventFlags)] = [(cmdKey, .maskCommand), (optionKey, .maskAlternate), (controlKey, .maskControl)]
        let released = required.contains { bit, flag in
            combo.carbonModifiers & UInt32(bit) != 0 && !flags.contains(flag)
        }
        if released { commit() }
    }

    private func commit() {
        let item = model.selectedItem
        end()
        if let item { WindowActivator.activate(item) }
    }

    private func end() {
        state = .idle
        activeCombo = nil
        pollTimer?.invalidate()
        pollTimer = nil
        thumbnailTask?.cancel()
        thumbnailTask = nil
        tempTokens.forEach(HotKeyCenter.shared.unregister)
        tempTokens.removeAll()
        panel.orderOut(nil)
    }

    private func registerTemporaryHotKeys(for combo: KeyCombo) {
        let mods = combo.carbonModifiers
        var keys: [(UInt32, UInt32, () -> Void)] = [
            (UInt32(kVK_LeftArrow), mods, { [weak self] in self?.move { $0.previous() } }),
            (UInt32(kVK_RightArrow), mods, { [weak self] in self?.move { $0.next() } }),
            (UInt32(kVK_UpArrow), mods, { [weak self] in self?.move { $0.up() } }),
            (UInt32(kVK_DownArrow), mods, { [weak self] in self?.move { $0.down() } }),
            (UInt32(kVK_Escape), mods, { [weak self] in self?.end() }),
            (UInt32(kVK_Return), mods, { [weak self] in self?.commit() }),
        ]
        if mods & UInt32(shiftKey) == 0 {
            keys.append((combo.keyCode, mods | UInt32(shiftKey), { [weak self] in self?.move { $0.previous() } }))
        }
        for (key, mods, handler) in keys where !(key == combo.keyCode && mods == combo.carbonModifiers) {
            // 다른 기능과 겹쳐 등록에 실패하면 그 키만 쓰지 않는다.
            if case .success(let token) = HotKeyCenter.shared.register(KeyCombo(keyCode: key, carbonModifiers: mods), handler: handler) {
                tempTokens.append(token)
            }
        }
    }

    // MARK: - 패널

    private func showPanel(on visible: CGRect, tile: CGSize, columns: Int, count: Int) {
        state = .shown
        let rows = Int(ceil(Double(count) / Double(columns)))
        let p = SwitcherMetrics.padding, s = SwitcherMetrics.spacing
        let width = CGFloat(columns) * tile.width + CGFloat(columns - 1) * s + p * 2
        let height = min(CGFloat(rows) * tile.height + CGFloat(rows - 1) * s + p * 2, visible.height * 0.8)
        let frame = CGRect(x: (visible.midX - width / 2).rounded(), y: (visible.midY - height / 2).rounded(), width: width, height: height)
        panel.setFrame(frame, display: true)
        panel.orderFrontRegardless()

        if model.showThumbnails {
            let ids = model.items.compactMap { $0.candidate.kind == .appOnly ? nil : $0.candidate.windowID }
            thumbnailTask = ThumbnailProvider.load(windowIDs: ids, maxSize: CGSize(width: tile.width - 16, height: tile.height - 50)) { [weak self] id, image in
                guard let self, self.state == .shown else { return }
                self.model.thumbnails[id] = image
            }
        }
    }

    private func makePanel() -> NSPanel {
        let panel = NSPanel(contentRect: .zero, styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: true)
        panel.isOpaque = false
        panel.backgroundColor = .clear
        panel.hasShadow = true
        panel.level = .popUpMenu
        panel.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .transient, .ignoresCycle]
        panel.isReleasedWhenClosed = false
        panel.hidesOnDeactivate = false
        panel.contentView = NSHostingView(rootView: SwitcherView(model: model))
        return panel
    }
}
