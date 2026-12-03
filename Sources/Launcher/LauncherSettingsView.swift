import SwiftUI
import IsletCore

struct LauncherSettingsView: View {
    @ObservedObject var store: LauncherStore

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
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
        AppBundle.chooseApplications().forEach(store.add(appURL:))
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
            ShortcutRecorder(combo: binding.combo, owner: LauncherBinding.ownerName(binding.displayName)) { store.setCombo($0, for: binding.id) }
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
