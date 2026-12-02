import AppKit
import SwiftUI

@MainActor
final class CleanOverlayModel: ObservableObject {
    @Published var remaining = 0
    @Published var blockedCount = 0
    var onUnlock: (() -> Void)?
}

/// 모든 화면을 덮는 반투명 오버레이. 마우스로 '해제' 버튼을 누를 수 있다.
@MainActor
final class CleanOverlay {
    private var panels: [NSPanel] = []
    let model = CleanOverlayModel()

    func show() {
        hide()
        for screen in NSScreen.screens {
            let panel = OverlayPanel(contentRect: screen.frame, styleMask: [.borderless, .nonactivatingPanel],
                                     backing: .buffered, defer: false)
            panel.setFrame(screen.frame, display: false)
            panel.isOpaque = false
            panel.backgroundColor = .clear
            panel.level = .screenSaver
            panel.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .stationary, .ignoresCycle]
            panel.hidesOnDeactivate = false
            panel.isReleasedWhenClosed = false
            panel.contentView = NSHostingView(rootView: CleanOverlayView(model: model))
            panel.orderFrontRegardless()
            panels.append(panel)
        }
        // 첫 클릭이 바로 '해제' 버튼에 전달되도록 마우스가 있는 화면의 패널을 키 윈도우로.
        // (nonactivatingPanel 이라 다른 앱의 활성 상태는 바뀌지 않는다.)
        let mouse = NSEvent.mouseLocation
        if let panel = panels.first(where: { NSMouseInRect(mouse, $0.frame, false) }) ?? panels.first {
            panel.makeKey()
        }
    }

    func hide() {
        panels.forEach { $0.orderOut(nil) }
        panels.removeAll()
    }
}

private final class OverlayPanel: NSPanel {
    override var canBecomeKey: Bool { true }
}

struct CleanOverlayView: View {
    @ObservedObject var model: CleanOverlayModel

    var body: some View {
        ZStack {
            Color.black.opacity(0.65)
            VStack(spacing: 18) {
                Image(systemName: "keyboard.badge.ellipsis")
                    .font(.system(size: 64))
                Text("키보드 청소 중").font(.system(size: 34, weight: .bold))
                Text("모든 키 입력(수정키·미디어·밝기 키 포함)이 막혀 있습니다. 마음껏 닦으세요.")
                    .font(.title3)
                    .foregroundStyle(.white.opacity(0.8))
                Text(KeyboardCleanCountdown.format(model.remaining))
                    .font(.system(size: 56, weight: .semibold, design: .rounded))
                    .monospacedDigit()
                Text("시간이 지나면 자동으로 해제됩니다. 지금 끝내려면 마우스·트랙패드로 아래 버튼을 누르세요.")
                    .foregroundStyle(.white.opacity(0.7))
                Button {
                    model.onUnlock?()
                } label: {
                    Text("해제").font(.title2.bold()).frame(width: 160, height: 44)
                }
                .buttonStyle(.borderedProminent)
                .controlSize(.large)
                if model.blockedCount > 0 {
                    Text("막은 키 입력: \(model.blockedCount)")
                        .font(.footnote)
                        .foregroundStyle(.white.opacity(0.5))
                }
            }
            .foregroundStyle(.white)
            .padding(40)
        }
        .ignoresSafeArea()
    }
}
