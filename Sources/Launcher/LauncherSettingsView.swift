import SwiftUI
import UniformTypeIdentifiers
import IsletCore

struct LauncherSettingsView: View {
    @ObservedObject var store: LauncherStore

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text("앱 단축키").font(.title2.bold())
            Text("단축키를 누르면 앱을 실행하거나 앞으로 가져옵니다. 이미 앞에 있으면 숨깁니다.")
                .foregroundStyle(.secondary)

            List {
                if store.bindings.isEmpty {
                    Text("‘앱 추가…’ 버튼으로 앱을 골라 주세요.")
                        .foregroundStyle(.secondary)
                }
                ForEach(store.bindings) { binding in
                    LauncherRow(binding: binding, error: store.registrationErrors[binding.id], store: store)
                }
            }
            .listStyle(.inset(alternatesRowBackgrounds: true))

            HStack {
                Button("앱 추가…", systemImage: "plus", action: chooseApp)
                Spacer()
                Text("단축키는 ⌘·⌥·⌃ 중 하나 이상을 포함해야 합니다 (F키는 단독 가능).")
                    .font(.footnote)
                    .foregroundStyle(.secondary)
            }
        }
        .padding(20)
    }

    private func chooseApp() {
        let panel = NSOpenPanel()
        panel.allowedContentTypes = [.application]
        panel.allowsMultipleSelection = true
        panel.canChooseDirectories = false
        panel.directoryURL = URL(fileURLWithPath: "/Applications")
        panel.prompt = "추가"
        if panel.runModal() == .OK {
            panel.urls.forEach(store.add(appURL:))
        }
    }
}

private struct LauncherRow: View {
    let binding: LauncherBinding
    let error: String?
    let store: LauncherStore

    var body: some View {
        HStack(spacing: 10) {
            Image(nsImage: NSWorkspace.shared.icon(forFile: binding.appPath))
                .resizable()
                .frame(width: 28, height: 28)
            VStack(alignment: .leading, spacing: 2) {
                Text(binding.displayName)
                if let error {
                    Text(error).font(.caption).foregroundStyle(.red)
                } else if !FileManager.default.fileExists(atPath: binding.appPath) {
                    Text("앱을 찾을 수 없습니다: \(binding.appPath)").font(.caption).foregroundStyle(.orange)
                }
            }
            Spacer()
            ShortcutRecorder(combo: binding.combo) { store.setCombo($0, for: binding.id) }
            Button(role: .destructive) {
                store.remove(id: binding.id)
            } label: {
                Image(systemName: "trash")
            }
            .buttonStyle(.borderless)
            .help("삭제")
        }
        .padding(.vertical, 4)
    }
}

/// 클릭 후 키 조합을 누르면 기록하는 버튼. Esc 취소, ⌫ 삭제.
struct ShortcutRecorder: View {
    let combo: KeyCombo?
    let onChange: (KeyCombo?) -> Void

    @State private var isRecording = false
    @State private var monitor: Any?

    var body: some View {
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
