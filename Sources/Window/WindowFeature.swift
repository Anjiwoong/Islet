import AppKit
import SwiftUI
import IsletCore

/// 윈도우 정렬 (Rectangle 대체). 전역 단축키로 앞 창을 정렬한다.
@MainActor
public final class WindowFeature: IsletFeature {
    public let id = "window"
    public let title = "윈도우 정렬"
    public let systemImage = "rectangle.split.2x1"

    public let store: WindowShortcutStore
    private var tokens: [HotKeyCenter.Token] = []

    public init(store: WindowShortcutStore? = nil) {
        self.store = store ?? WindowShortcutStore()
    }

    public func start() {
        store.onChange = { [weak self] in self?.registerAll() }
        registerAll()
    }

    public func stop() {
        tokens.forEach(HotKeyCenter.shared.unregister)
        tokens.removeAll()
        store.onChange = nil
    }

    public func makeSettingsView() -> AnyView {
        AnyView(WindowSettingsView(store: store))
    }

    private func registerAll() {
        tokens.forEach(HotKeyCenter.shared.unregister)
        tokens.removeAll()
        var errors: [WindowAction: String] = [:]
        for action in WindowAction.allCases {
            guard let combo = store.combo(for: action) else { continue }
            switch HotKeyCenter.shared.register(combo, handler: { WindowManager.perform(action) }) {
            case .success(let token): tokens.append(token)
            case .failure(.alreadyTaken): errors[action] = "이미 다른 앱·기능이 사용 중"
            case .failure(.failed(let status)): errors[action] = "등록 실패 (\(status))"
            }
        }
        store.registrationErrors = errors
    }
}

struct WindowSettingsView: View {
    @ObservedObject var store: WindowShortcutStore

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text("윈도우 정렬").font(.title2.bold())
            Text("단축키로 맨 앞 창을 정렬합니다.").foregroundStyle(.secondary)

            PermissionNotice(.accessibility, reason: "다른 앱의 창을 움직이려면")

            Form {
                ForEach(WindowAction.allCases) { action in
                    LabeledContent {
                        ShortcutRecorder(combo: store.combo(for: action)) { store.setCombo($0, for: action) }
                    } label: {
                        Label {
                            VStack(alignment: .leading, spacing: 2) {
                                Text(action.title)
                                if let error = store.registrationErrors[action] {
                                    Text(error).font(.caption).foregroundStyle(.red)
                                }
                            }
                        } icon: {
                            Image(systemName: action.systemImage)
                        }
                    }
                }
            }
            .formStyle(.grouped)

            HStack {
                Spacer()
                Button("기본값으로 되돌리기") { store.resetToDefaults() }
            }
        }
        .padding(20)
    }
}
