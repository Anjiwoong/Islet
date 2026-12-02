import AppKit
import Carbon
import IsletCore

/// 입력기 전환 실행기.
///
/// 알려진 문제: 한국어·일본어·중국어(CJKV) 입력 모드로 `TISSelectInputSource` 를 호출하면
/// 메뉴바 표시만 바뀌고 실제로 앞에 있는 앱에는 반영되지 않는 경우가 있다
/// (특히 다른 CJKV 입력기 → CJKV 입력기, 혹은 앱 전환 직후). 다음 우회책을 순서대로 적용한다.
///  1. CJKV 대상이면 먼저 ASCII 레이아웃(ABC 등)을 선택한 뒤 대상 입력기를 선택한다.
///  2. 잠시 후 실제 현재 입력기를 확인해 다르면 한 번 더 선택한다.
///  3. (강화 모드) Islet 의 보이지 않는 1px 패널로 키 포커스를 잠깐 가져왔다가
///     원래 앱에 돌려줘서 시스템이 입력기 변경을 앱에 다시 적용하게 한다 (macism 방식).
@MainActor
final class InputSourceSwitcher {
    private var focusPanel: NSPanel?
    /// 강화 모드가 다시 앱을 활성화하면서 생기는 재진입을 막기 위한 기록.
    private var lastNudge: (pid: pid_t, date: Date)?
    private var generation = 0

    func switchTo(_ targetID: String, enhanced: Bool, for app: NSRunningApplication) {
        guard let target = InputSourceCatalog.source(id: targetID),
              let info = InputSourceCatalog.item(for: target) else {
            IsletLog.inputSource.error("입력기를 찾을 수 없음: \(targetID, privacy: .public)")
            return
        }
        generation += 1
        let myGeneration = generation
        let alreadyCurrent = InputSourceCatalog.currentID() == targetID

        if !info.isASCIICapable {
            if !alreadyCurrent, let ascii = InputSourceCatalog.asciiCapableLayout() {
                InputSourceCatalog.select(ascii)
            }
            InputSourceCatalog.select(target)
        } else if !alreadyCurrent {
            InputSourceCatalog.select(target)
        }

        if !alreadyCurrent {
            IsletEvents.post(IsletEvent(kind: .inputSource, symbol: "keyboard", title: info.name, detail: app.localizedName))
        }

        // 2) 검증 후 재시도
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.08) { [weak self] in
            guard let self, self.generation == myGeneration else { return }
            if InputSourceCatalog.currentID() != targetID {
                InputSourceCatalog.select(target)
            }
            // 3) 강화 모드: CJKV 대상이고 실제로 전환이 필요했던 경우에만.
            if enhanced, !info.isASCIICapable, !alreadyCurrent {
                self.nudgeFocus(returningTo: app, target: target, generation: myGeneration)
            }
        }
    }

    private func nudgeFocus(returningTo app: NSRunningApplication, target: TISInputSource, generation myGeneration: Int) {
        if let last = lastNudge, last.pid == app.processIdentifier, Date().timeIntervalSince(last.date) < 1 { return }
        lastNudge = (app.processIdentifier, Date())

        let panel = focusPanel ?? makeFocusPanel()
        focusPanel = panel
        NSApp.activate()
        panel.makeKeyAndOrderFront(nil)
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.05) { [weak self] in
            panel.orderOut(nil)
            guard let self, self.generation == myGeneration, !app.isTerminated else { return }
            NSApp.yieldActivation(to: app)
            app.activate()
            InputSourceCatalog.select(target)
        }
    }

    private func makeFocusPanel() -> NSPanel {
        let panel = FocusPanel(contentRect: NSRect(x: 0, y: 0, width: 1, height: 1),
                               styleMask: [.borderless], backing: .buffered, defer: true)
        panel.alphaValue = 0
        panel.isOpaque = false
        panel.backgroundColor = .clear
        panel.hasShadow = false
        panel.ignoresMouseEvents = true
        panel.level = .floating
        panel.collectionBehavior = [.canJoinAllSpaces, .transient, .ignoresCycle]
        panel.isReleasedWhenClosed = false
        return panel
    }
}

/// 테두리 없는 패널은 기본적으로 키 윈도우가 될 수 없으므로 허용한다.
private final class FocusPanel: NSPanel {
    override var canBecomeKey: Bool { true }
}
