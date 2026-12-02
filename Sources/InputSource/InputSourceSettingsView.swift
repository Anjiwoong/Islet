import Carbon
import SwiftUI
import IsletCore

struct InputSourceSettingsView: View {
    @ObservedObject var store: InputSourceStore
    @State private var sources: [InputSourceItem] = []
    @State private var currentID: String?

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text("입력기 자동 전환").font(.title2.bold())
            Text("앱이 앞으로 올 때 지정한 입력기로 바꿉니다. ‘지정 안 함’이면 입력기를 그대로 둡니다.")
                .foregroundStyle(.secondary)

            List {
                if store.rules.isEmpty {
                    Text("‘앱 추가…’ 버튼으로 앱을 골라 주세요.").foregroundStyle(.secondary)
                }
                ForEach(store.rules) { rule in
                    InputSourceRow(rule: rule, sources: sources, store: store)
                }
            }
            .listStyle(.inset(alternatesRowBackgrounds: true))

            HStack {
                Button("앱 추가…", systemImage: "plus") {
                    AppBundle.chooseApplications().forEach(store.add(appURL:))
                }
                Spacer()
                if let currentID {
                    Text("현재 입력기: \(sources.first { $0.id == currentID }?.name ?? currentID)")
                        .font(.footnote)
                        .foregroundStyle(.secondary)
                }
            }

            Toggle(isOn: $store.enhancedMode) {
                VStack(alignment: .leading, spacing: 2) {
                    Text("한글·일본어·중국어 전환 강화 모드")
                    Text("가끔 메뉴바 표시만 바뀌고 실제 입력은 그대로인 경우 켜세요. 전환 순간 앱의 포커스를 아주 잠깐 가져왔다 돌려줍니다.")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
            }
        }
        .padding(20)
        .onAppear(perform: reload)
        .onReceive(DistributedNotificationCenter.default().publisher(
            for: Notification.Name(kTISNotifyEnabledKeyboardInputSourcesChanged as String))) { _ in reload() }
        .onReceive(DistributedNotificationCenter.default().publisher(
            for: Notification.Name(kTISNotifySelectedKeyboardInputSourceChanged as String))) { _ in
            currentID = InputSourceCatalog.currentID()
        }
    }

    private func reload() {
        sources = InputSourceCatalog.available()
        currentID = InputSourceCatalog.currentID()
    }
}

private struct InputSourceRow: View {
    let rule: InputSourceRule
    let sources: [InputSourceItem]
    let store: InputSourceStore

    var body: some View {
        HStack(spacing: 10) {
            Image(nsImage: NSWorkspace.shared.icon(forFile: rule.appPath))
                .resizable()
                .frame(width: 28, height: 28)
            Text(rule.displayName)
            Spacer()
            Picker("", selection: Binding(
                get: { rule.inputSourceID },
                set: { store.setInputSource($0, for: rule.id) }
            )) {
                Text("지정 안 함").tag(String?.none)
                Divider()
                ForEach(sources) { source in
                    Text(source.name).tag(Optional(source.id))
                }
                // 저장된 입력기가 지금은 꺼져 있거나 삭제된 경우에도 선택값을 보여 준다.
                if let id = rule.inputSourceID, !sources.contains(where: { $0.id == id }) {
                    Text("\(id) (사용 불가)").tag(Optional(id))
                }
            }
            .labelsHidden()
            .frame(width: 220)
            Button(role: .destructive) {
                store.remove(id: rule.id)
            } label: {
                Image(systemName: "trash")
            }
            .buttonStyle(.borderless)
            .help("삭제")
        }
        .padding(.vertical, 4)
    }
}
