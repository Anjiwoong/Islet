import SwiftUI
import IsletCore

/// Alt-Tab 방식 창 전환기.
@MainActor
public final class AppSwitcherFeature: IsletFeature {
    public let id = "appSwitcher"
    public let title = "앱 스위처"
    public let systemImage = "square.stack.3d.up"

    public let store: AppSwitcherStore
    private lazy var controller = SwitcherController(store: store)

    public init(store: AppSwitcherStore? = nil) {
        self.store = store ?? AppSwitcherStore()
    }

    public func start() {
        store.onComboChange = { [weak self] in self?.controller.registerHotKey() }
        controller.registerHotKey()
    }

    public func stop() {
        controller.unregisterHotKey()
        store.onComboChange = nil
    }

    public func makeSettingsView() -> AnyView {
        AnyView(AppSwitcherSettingsView(store: store))
    }
}

struct AppSwitcherSettingsView: View {
    @ObservedObject var store: AppSwitcherStore

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text("앱 스위처").font(.title2.bold())
            Text("단축키의 수정키(기본 ⌥)를 누른 채 Tab 으로 창을 고르고, 손을 떼면 그 창으로 전환합니다.")
                .foregroundStyle(.secondary)

            PermissionNotice(.accessibility, reason: "창 목록(최소화된 창 포함)을 읽고 특정 창을 앞으로 가져오려면")

            Form {
                LabeledContent("단축키") {
                    VStack(alignment: .trailing, spacing: 2) {
                        ShortcutRecorder(combo: store.settings.combo) { store.settings.combo = $0 }
                        if let error = store.registrationError {
                            Text(error).font(.caption).foregroundStyle(.red)
                        }
                    }
                }
                Toggle("창 썸네일 표시", isOn: $store.settings.showThumbnails)
                if store.settings.showThumbnails {
                    PermissionNotice(.screenRecording, reason: "창 썸네일을 보여 주려면 필요합니다. 권한이 없으면 앱 아이콘만 표시합니다.")
                }
                LabeledContent("조작") {
                    Text("Tab / ⇧Tab · ← → ↑ ↓ 이동 · ↩ 바로 전환 · Esc 취소 · 클릭으로 선택")
                        .foregroundStyle(.secondary)
                }
            }
            .formStyle(.grouped)

            Text("최소화된 창(−), 다른 Space 의 창(⧉), 창이 없는 앱도 함께 표시합니다. ⌘Tab 은 시스템이 쓰므로 지정할 수 없습니다.")
                .font(.footnote)
                .foregroundStyle(.secondary)
            Spacer()
        }
        .padding(20)
    }
}
