import SwiftUI
import AppKit

/// 클릭 후 키 조합을 누르면 기록하는 버튼. Esc 취소, ⌫ 삭제.
public struct ShortcutRecorder: View {
    let combo: KeyCombo?
    let onChange: (KeyCombo?) -> Void

    public init(combo: KeyCombo?, onChange: @escaping (KeyCombo?) -> Void) {
        self.combo = combo
        self.onChange = onChange
    }

    @State private var isRecording = false
    @State private var monitor: Any?

    public var body: some View {
        Button(action: toggleRecording) {
            Text(label)
                .frame(minWidth: 110)
                .foregroundStyle(isRecording ? Color.accentColor : (combo == nil ? .secondary : .primary))
        }
        .help(isRecording ? "키 조합을 누르세요 · Esc 취소 · ⌫ 지우기" : "클릭해서 단축키 지정")
        .onDisappear(perform: stopRecording)
    }

    private var label: String {
        if isRecording { return "키 입력 대기…" }
        return combo?.displayString ?? "단축키 지정"
    }

    private func toggleRecording() {
        isRecording ? stopRecording() : startRecording()
    }

    private func startRecording() {
        isRecording = true
        HotKeyCenter.shared.setPaused(true)
        monitor = NSEvent.addLocalMonitorForEvents(matching: .keyDown) { event in
            let plain = event.modifierFlags.intersection([.command, .option, .control, .shift]).isEmpty
            if plain && Int(event.keyCode) == 53 { // Esc
                stopRecording()
            } else if plain && (event.keyCode == 51 || event.keyCode == 117) { // ⌫, ⌦
                onChange(nil)
                stopRecording()
            } else if let newCombo = KeyCombo(event: event) {
                stopRecording()
                onChange(newCombo)
            } else {
                NSSound.beep()
            }
            return nil // 녹화 중에는 키 입력을 삼킨다.
        }
    }

    private func stopRecording() {
        if let monitor { NSEvent.removeMonitor(monitor) }
        monitor = nil
        if isRecording { HotKeyCenter.shared.setPaused(false) }
        isRecording = false
    }
}
