import AppKit
import ApplicationServices
import IsletCore

/// 창을 끌어 화면 가장자리·모서리에 놓으면 스냅 (가장자리 드래그 스냅).
/// 전역 마우스 모니터로 드래그를 보고, 끄는 동안 목표 영역을 반투명 미리보기로 보여 준다.
@MainActor
final class DragSnapController {
    private var monitors: [Any] = []
    private let zones = SnapZones()

    private var candidate: (window: AXUIElement, pid: pid_t, frame: CGRect)?
    private var isMoving = false
    /// 창 이동인지 확인하는 조회 횟수·간격 제한 (글자 선택·그림 그리기 같은 드래그에서 조회를 반복하지 않도록).
    private var probe = DragProbe()
    private var bottomSlideStart: Int?
    private var currentAction: WindowAction?
    private lazy var preview = makePreview()

    var isRunning: Bool { !monitors.isEmpty }

    func start() {
        guard monitors.isEmpty else { return }
        let handler: (NSEvent) -> Void = { [weak self] event in
            MainActor.assumeIsolated { self?.handle(event) }
        }
        if let m = NSEvent.addGlobalMonitorForEvents(matching: [.leftMouseDown, .leftMouseDragged, .leftMouseUp], handler: handler) {
            monitors.append(m)
        }
    }

    func stop() {
        monitors.forEach(NSEvent.removeMonitor)
        monitors.removeAll()
        reset()
    }

    private func handle(_ event: NSEvent) {
        switch event.type {
        case .leftMouseDown: mouseDown()
        case .leftMouseDragged: mouseDragged()
        case .leftMouseUp: mouseUp()
        default: break
        }
    }

    private func mouseDown() {
        reset()
        guard Permission.accessibility.isGranted else { return }
        let point = WindowManager.axPoint(fromCocoa: NSEvent.mouseLocation)
        guard let (window, pid) = WindowManager.window(at: point),
              pid != ProcessInfo.processInfo.processIdentifier,
              let frame = WindowManager.frame(of: window) else { return }
        candidate = (window, pid, frame)
        probe = DragProbe()
    }

    private func mouseDragged() {
        guard let candidate else { return }
        if !isMoving {
            // 크기는 그대로인데 위치만 바뀌면 "창 이동"(제목 막대 드래그)으로 본다.
            switch probe.next(at: ProcessInfo.processInfo.systemUptime) {
            case .skip: return
            case .giveUp: self.candidate = nil; return // 창 이동이 아닌 드래그: 이번 드래그는 더 묻지 않는다.
            case .check: break
            }
            guard let now = WindowManager.frame(of: candidate.window) else { self.candidate = nil; return }
            if now.size == candidate.frame.size && now.origin != candidate.frame.origin {
                isMoving = true
            } else if now.size != candidate.frame.size {
                self.candidate = nil // 크기 조절 중
                return
            } else {
                return
            }
        }

        let cocoaMouse = NSEvent.mouseLocation
        guard let screen = NSScreen.screens.first(where: { NSMouseInRect(cocoaMouse, $0.frame, false) }) else {
            showPreview(nil); return
        }
        let point = WindowManager.axPoint(fromCocoa: cocoaMouse)
        let screenAX = WindowLayout.axRect(fromCocoa: screen.frame, primaryScreenHeight: WindowManager.primaryScreenHeight)

        // 아래 가장자리에서 처음 닿은 3분할 칸을 기억해 두 칸에 걸치면 2/3 로.
        let plain = zones.action(at: point, screen: screenAX)
        switch plain {
        case .leftThird?, .centerThird?, .rightThird?:
            if bottomSlideStart == nil { bottomSlideStart = zones.thirdIndex(point.x - screenAX.minX, of: screenAX.width) }
        default:
            bottomSlideStart = nil
        }
        let action = zones.action(at: point, screen: screenAX, bottomSlideStart: bottomSlideStart)
        currentAction = action

        if let action, let unit = action.unitRect {
            let visibleAX = WindowLayout.axRect(fromCocoa: screen.visibleFrame, primaryScreenHeight: WindowManager.primaryScreenHeight)
            showPreview(WindowManager.cocoaRect(fromAX: WindowLayout.frame(unit: unit, in: visibleAX)))
        } else {
            showPreview(nil)
        }
    }

    private func mouseUp() {
        defer { reset() }
        guard isMoving, let candidate, let action = currentAction else { return }
        // 시스템이 드래그를 마무리한 뒤에 옮겨야 덮어쓰이지 않는다.
        let window = candidate.window, pid = candidate.pid
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.05) {
            WindowManager.apply(action, to: window, pid: pid)
        }
    }

    private func reset() {
        candidate = nil
        isMoving = false
        bottomSlideStart = nil
        currentAction = nil
        showPreview(nil)
    }

    // MARK: - 미리보기

    private func showPreview(_ rect: CGRect?) {
        guard let rect else { preview.orderOut(nil); return }
        preview.setFrame(rect.insetBy(dx: 4, dy: 4), display: true)
        preview.orderFrontRegardless()
    }

    private func makePreview() -> NSPanel {
        let panel = NSPanel(contentRect: .zero, styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: true)
        panel.isOpaque = false
        panel.backgroundColor = .clear
        panel.hasShadow = false
        panel.ignoresMouseEvents = true
        panel.level = .floating
        panel.collectionBehavior = [.canJoinAllSpaces, .transient, .ignoresCycle, .fullScreenAuxiliary]
        let view = NSView()
        view.wantsLayer = true
        view.layer?.backgroundColor = NSColor.controlAccentColor.withAlphaComponent(0.2).cgColor
        view.layer?.borderColor = NSColor.controlAccentColor.withAlphaComponent(0.8).cgColor
        view.layer?.borderWidth = 2
        view.layer?.cornerRadius = 10
        panel.contentView = view
        return panel
    }
}

/// 드래그가 창 이동인지 확인하는 조회 일정 (순수 값 — 테스트 대상).
///
/// 첫 드래그 이벤트부터 `window` 초 안에 최대 `maxChecks` 번, `interval` 초 간격으로만 창 위치를 묻는다.
/// 그 안에 창이 움직이지 않으면 창 이동이 아닌 드래그로 보고 포기한다.
struct DragProbe: Equatable {
    enum Decision: Equatable { case check, skip, giveUp }

    var window: TimeInterval = 0.3
    var maxChecks = 5
    /// 초당 20회.
    var interval: TimeInterval = 0.05
    private(set) var start: TimeInterval?
    private(set) var checks = 0
    private(set) var lastCheck: TimeInterval?

    mutating func next(at now: TimeInterval) -> Decision {
        let start = self.start ?? now
        self.start = start
        if checks >= maxChecks || now - start > window { return .giveUp }
        if let lastCheck, now - lastCheck < interval { return .skip }
        checks += 1
        lastCheck = now
        return .check
    }
}
