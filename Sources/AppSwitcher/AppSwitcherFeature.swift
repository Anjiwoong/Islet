import Combine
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
    private var thumbnailSetting: AnyCancellable?

    public init(store: AppSwitcherStore? = nil) {
        self.store = store ?? AppSwitcherStore()
    }

    public func start() {
        store.onComboChange = { [weak self] in self?.controller.registerHotKey() }
        controller.registerHotKey()
        // 썸네일을 끄면 백그라운드 캡처도 멈춘다.
        thumbnailSetting = store.$settings.map(\.showThumbnails).removeDuplicates().sink { enabled in
            ThumbnailCache.shared.isEnabled = enabled
        }
        ThumbnailCache.shared.start()
    }

    public func stop() {
        controller.unregisterHotKey()
        store.onComboChange = nil
        ThumbnailCache.shared.stop()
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
            Text("⌘ 를 누른 채 Tab 으로 창을 고르고, ⌘ 를 떼면 그 창으로 전환합니다 (직접 지정한 단축키를 쓰면 그 수정키 기준).")
                .foregroundStyle(.secondary)

            PermissionNotice(.accessibility, reason: "⌘Tab 을 가로채고, 창 목록(최소화된 창 포함)을 읽고 특정 창을 앞으로 가져오려면")

            Form {
                Picker("단축키", selection: $store.settings.trigger) {
                    ForEach(AppSwitcherStore.Trigger.allCases, id: \.self) { Text($0.title).tag($0) }
                }
                if store.settings.trigger == .custom {
                    LabeledContent("직접 지정한 단축키") {
                        ShortcutRecorder(combo: store.settings.combo) { store.settings.combo = $0 }
                    }
                } else {
                    LabeledContent("⌘Tab 가로채기") {
                        Text(store.commandTabActive ? "동작 중 — macOS 기본 앱 전환 대신 Islet 스위처" : "꺼짐 — macOS 기본 ⌘Tab 사용 중")
                            .foregroundStyle(store.commandTabActive ? .green : .orange)
                    }
                }
                if let error = store.registrationError {
                    Text(error).font(.caption).foregroundStyle(.red)
                }
                Toggle("창 썸네일 표시", isOn: $store.settings.showThumbnails)
                if store.settings.showThumbnails {
                    PermissionNotice(.screenRecording, reason: "창 썸네일을 보여 주려면 필요합니다. 권한이 없으면 앱 아이콘만 표시합니다.")
                }
                LabeledContent("조작") {
                    Text("Tab / ⇧Tab / ⌘` · ← → ↑ ↓ 이동 · ↩ 바로 전환 · Esc 취소 · 클릭으로 선택")
                        .foregroundStyle(.secondary)
                }
            }
            .formStyle(.grouped)

            Text("최소화된 창(−), 다른 Space 의 창(⧉), 창이 없는 앱도 함께 표시합니다. ⌘Tab 가로채기에는 손쉬운 사용 권한이 필요하고, 권한이 없으면 macOS 기본 ⌘Tab 이 그대로 동작합니다. ⌘Q·⌘W 등 다른 ⌘ 조합은 영향을 받지 않습니다.")
                .font(.footnote)
                .foregroundStyle(.secondary)
            Spacer()
        }
        .padding(20)
    }
}
