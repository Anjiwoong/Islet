import AppKit
import QuartzCore
import Carbon.HIToolbox
import SwiftUI
import IsletCore

/// 단축키 처리와 스위처 패널 표시.
///
/// 흐름: 단축키(기본 ⌘Tab) → 창 목록 수집 → 수정키를 누르고 있는 동안 Tab/⇧Tab/방향키로 이동
/// → 수정키를 떼면 선택한 창을 앞으로. 수정키 해제는 권한이 필요 없는 `CGEventSource.flagsState` 폴링으로 감지한다.
/// - ⌘Tab: CGEventTap(CommandTabTap)으로 가로채고 조작 키도 탭에서 처리. 권한이 없으면 탭을 만들지 못하고
///   macOS 기본 ⌘Tab 이 그대로 동작하며, 권한이 생기면 3초 안에 자동으로 다시 시도한다.
/// - 직접 지정: Carbon 전역 단축키 + 스위처가 열려 있는 동안만 ⇧Tab·방향키·Esc·↩ 임시 단축키.
@MainActor
final class SwitcherController {
    /// collecting: 창 목록을 백그라운드에서 모으는 중 · pending: 목록은 있고 패널을 띄우기 전 · shown: 패널 표시 중.
    private enum State { case idle, collecting, pending, shown }

    private let store: AppSwitcherStore
    private let model = SwitcherModel()
    private var state = State.idle {
        didSet { if state != oldValue { commandTab.setSwitcherOpen(state != .idle) } }
    }
    /// 창 목록을 모으는 동안 들어온 이동 (목록이 오면 차례로 적용).
    private var queuedMoves: [(inout SwitcherSelection) -> Void] = []
    /// 창 목록을 모으는 동안 수정키를 뗐거나 ↩ 를 눌렀다 → 목록이 오면 바로 전환.
    private var commitWhenReady = false
    /// 늦게 도착한 이전 수집 결과를 버리기 위한 번호.
    private var generation = 0
    private static let collectQueue = DispatchQueue(label: "Islet.SwitcherCollect", qos: .userInteractive)
    private var mainToken: HotKeyCenter.Token?
    private var tempTokens: [HotKeyCenter.Token] = []
    private var pollTimer: Timer?
    private var thumbnailTask: Task<Void, Never>?
    private var activeCombo: KeyCombo?
    private lazy var panel = makePanel()
    private let commandTab = CommandTabTap()
    private var tapRetryTimer: Timer?
    private static let commandTabCombo = KeyCombo(keyCode: UInt32(kVK_Tab), carbonModifiers: UInt32(cmdKey))

    /// 빠르게 눌렀다 떼면 패널 없이 바로 직전 창으로 전환한다.
    private let showDelay: TimeInterval = 0.12

    init(store: AppSwitcherStore) {
        self.store = store
        model.onPick = { [weak self] index in
            self?.model.selection.index = index
            self?.commit()
        }
        // 탭은 전용 스레드에서 돌고, 조작만 메인 큐로 (FIFO 순서 유지) 넘어온다.
        commandTab.onAction = { [weak self] action in self?.handleTap(action) }
    }

    func registerHotKey() {
        unregisterHotKey()
        store.registrationError = nil
        if store.settings.trigger == .commandTab {
            startCommandTab()
            return
        }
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
        commandTab.stop()
        tapRetryTimer?.invalidate()
        tapRetryTimer = nil
        store.commandTabActive = false
    }

    // MARK: - ⌘Tab

    private func startCommandTab() {
        if Permission.accessibility.isGranted && commandTab.start() {
            store.commandTabActive = true
            store.registrationError = nil
            tapRetryTimer?.invalidate()
            tapRetryTimer = nil
            return
        }
        store.commandTabActive = false
        store.registrationError = "손쉬운 사용 권한이 없어 ⌘Tab 을 가로챌 수 없습니다. 지금은 macOS 기본 ⌘Tab 이 동작합니다. 권한을 켜면 자동으로 바뀝니다."
        guard tapRetryTimer == nil else { return }
        tapRetryTimer = Timer.scheduledTimer(withTimeInterval: 3, repeats: true) { [weak self] _ in
            MainActor.assumeIsolated {
                guard let self, self.store.settings.trigger == .commandTab, !self.commandTab.isRunning else { return }
                self.startCommandTab()
            }
        }
    }

    private func handleTap(_ action: CommandTabTap.Action) {
        switch action {
        case .begin(let reverse):
            defer { commandTab.beginHandled() }
            guard state == .idle else { return }
            begin(combo: Self.commandTabCombo, temporaryHotKeys: false, reverse: reverse)
        case .next: move { $0.next() }
        case .previous: move { $0.previous() }
        case .up: move { $0.up() }
        case .down: move { $0.down() }
        case .cancel: end()
        case .commit: commit()
        case .pass, .swallow: break
        }
    }

    // MARK: - 흐름

    private func trigger() {
        guard let combo = store.settings.combo else { return }
        if state == .idle { begin(combo: combo, temporaryHotKeys: true) } else { move { $0.next() } }
    }

    private func begin(combo: KeyCombo, temporaryHotKeys: Bool, reverse: Bool = false) {
        activeCombo = combo
        state = .collecting
        queuedMoves.removeAll()
        commitWhenReady = false
        generation += 1
        let generation = generation
        let startedAt = ProcessInfo.processInfo.systemUptime
        if temporaryHotKeys { registerTemporaryHotKeys(for: combo) }
        pollTimer = Timer.scheduledTimer(withTimeInterval: 0.02, repeats: true) { [weak self] _ in
            MainActor.assumeIsolated { self?.checkModifiers() }
        }
        // 창 목록 수집은 실행 중인 모든 앱에 동기 접근성 호출을 하므로(응답 없는 앱은 최대 0.2초) 메인 밖에서 한다.
        let trusted = Permission.accessibility.isGranted
        Self.collectQueue.async { [weak self] in
            let items = WindowEnumerator.items(trusted: trusted)
            DispatchQueue.main.async {
                MainActor.assumeIsolated {
                    self?.present(items, generation: generation, reverse: reverse, startedAt: startedAt)
                }
            }
        }
    }

    /// 모은 창 목록으로 선택을 정하고, 잠시 뒤 패널을 띄운다.
    private func present(_ items: [SwitcherItem], generation: Int, reverse: Bool, startedAt: TimeInterval) {
        guard generation == self.generation, state == .collecting else { return }
        guard !items.isEmpty else { NSSound.beep(); end(); return }

        let screen = NSScreen.screens.first { NSMouseInRect(NSEvent.mouseLocation, $0.frame, false) } ?? NSScreen.main
        let visible = screen?.visibleFrame ?? .zero
        let thumbnails = store.settings.showThumbnails && ThumbnailCache.isAvailable
        let tile = SwitcherMetrics.tileSize(thumbnails: thumbnails)
        let columns = SwitcherSelection.columns(count: items.count, tileWidth: tile.width, spacing: SwitcherMetrics.spacing,
                                                availableWidth: visible.width * 0.9 - SwitcherMetrics.padding * 2)
        model.items = items
        model.showThumbnails = thumbnails
        // macOS 처럼 처음 선택은 '직전 앱' (맨 앞 앱이 아닌 첫 항목).
        let initial = SwitcherSelection.initialIndex(pids: items.map(\.candidate.pid))
        model.selection = SwitcherSelection(count: items.count, columns: columns, initial: initial)
        if reverse { model.selection.index = max(0, model.selection.count - 1) }
        state = .pending
        // 모으는 동안 누른 Tab·방향키를 순서대로 반영.
        queuedMoves.forEach { $0(&model.selection) }
        queuedMoves.removeAll()
        if commitWhenReady { commit(); return }

        // 썸네일: 캐시된 것으로 바로 그리고, 없거나 오래된 것만 패널이 뜨기 전(약 0.12초) 동안 한꺼번에 찍는다.
        let windowIDs = items.compactMap { $0.candidate.kind == .appOnly ? nil : $0.candidate.windowID }
        let cache = ThumbnailCache.shared
        cache.prune(keeping: Set(windowIDs))
        model.thumbnails = thumbnails ? cache.cached(for: windowIDs) : [:]
        thumbnailTask?.cancel()
        thumbnailTask = thumbnails ? cache.refresh(windowIDs) { [weak self] batch in
            guard let self, self.state != .idle else { return }
            // 한 장씩이 아니라 모아서 한 번에, 짧은 크로스페이드로 반영.
            withAnimation(.easeInOut(duration: 0.18)) {
                self.model.thumbnails.merge(batch) { _, new in new }
            }
        } : nil

        let delay = max(0, showDelay - (ProcessInfo.processInfo.systemUptime - startedAt))
        DispatchQueue.main.asyncAfter(deadline: .now() + delay) { [weak self] in
            guard let self, self.state == .pending, generation == self.generation else { return }
            self.showPanel(on: visible, tile: tile, columns: columns, count: items.count)
        }
    }

    private func move(_ change: @escaping (inout SwitcherSelection) -> Void) {
        switch state {
        case .idle: return
        case .collecting: queuedMoves.append(change)
        case .pending, .shown: change(&model.selection)
        }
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
        if state == .collecting {
            // 목록이 오면 바로 전환한다.
            commitWhenReady = true
            pollTimer?.invalidate()
            pollTimer = nil
            return
        }
        let item = model.selectedItem
        end()
        if let item { WindowActivator.activate(item) }
    }

    private func end() {
        state = .idle
        generation += 1
        queuedMoves.removeAll()
        commitWhenReady = false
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
        // 첫 표시는 짧은 페이드인 한 번.
        panel.alphaValue = 0
        panel.orderFrontRegardless()
        NSAnimationContext.runAnimationGroup { context in
            context.duration = 0.12
            context.timingFunction = CAMediaTimingFunction(name: .easeOut)
            panel.animator().alphaValue = 1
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
