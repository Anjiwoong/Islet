import Carbon
import SwiftUI
import IsletCore

/// 입력기 페이지: 전체 설정(강화 모드)과 현재 입력기. 앱별 입력기는 '앱' 페이지에서 지정한다.
struct InputSourceSettingsView: View {
    @ObservedObject var store: InputSourceStore
    @State private var sources: [InputSourceItem] = []
    @State private var currentID: String?

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text("앱이 앞으로 올 때 그 앱에 지정한 입력기로 바꿉니다. 앱마다 입력기는 ‘앱’ 페이지에서 지정합니다.")
                .foregroundStyle(.secondary)

            Form {
                Section {
                    LabeledContent("현재 입력기") {
                        Text(currentID.map { id in sources.first { $0.id == id }?.name ?? id } ?? "알 수 없음")
                    }
                    LabeledContent("입력기를 지정한 앱") {
                        HStack {
                            Text("\(store.rules.filter { $0.inputSourceID != nil }.count)개").foregroundStyle(.secondary)
                            Button("앱 페이지에서 보기") { IsletSettingsNavigation.open(page: "apps") }
                        }
                    }
                }
                Section {
                    Toggle(isOn: $store.enhancedMode) {
                        VStack(alignment: .leading, spacing: 2) {
                            Text("한글·일본어·중국어 전환 강화 모드 (기본값)")
                            Text("가끔 메뉴바 표시만 바뀌고 실제 입력은 그대로인 경우 켜세요. 전환 순간 앱의 포커스를 아주 잠깐 가져왔다 돌려줍니다. 앱마다 따로 켜고 끌 수도 있습니다(‘앱’ 페이지).")
                                .font(.caption)
                                .foregroundStyle(.secondary)
                        }
                    }
                }
            }
            .formStyle(.grouped)
            Spacer()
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
