import SwiftUI
import AppKit

/// 클릭 후 키 조합을 누르면 기록하는 버튼. Esc 취소, ⌫ 삭제.
/// `owner` 를 주면 Islet 의 다른 기능·시스템 단축키·흔한 앱 단축키와 겹칠 때 아래에 경고를 보여 준다.
public struct ShortcutRecorder: View {
    let combo: KeyCombo?
    let owner: String?
    let onChange: (KeyCombo?) -> Void

    public init(combo: KeyCombo?, owner: String? = nil, onChange: @escaping (KeyCombo?) -> Void) {
        self.combo = combo
        self.owner = owner
        self.onChange = onChange
    }

    @State private var isRecording = false
    @State private var monitor: Any?

    public var body: some View {
        VStack(alignment: .trailing, spacing: 4) {
            Button(action: toggleRecording) {
                Text(label)
                    .frame(minWidth: 110)
                    .foregroundStyle(isRecording ? Color.accentColor : (combo == nil ? .secondary : .primary))
            }
            .help(isRecording ? "키 조합을 누르세요 · Esc 취소 · ⌫ 지우기" : "클릭해서 단축키 지정")
            if !isRecording, owner != nil, let combo, let warning = ShortcutConflicts.currentWarning(for: combo, owner: owner) {
                Label(warning, systemImage: "exclamationmark.triangle.fill")
                    .font(.caption)
                    .foregroundStyle(.orange)
                    .multilineTextAlignment(.trailing)
                    .fixedSize(horizontal: false, vertical: true)
                    .frame(maxWidth: 320, alignment: .trailing)
            }
        }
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
