import AppKit
import SwiftUI
import IsletCore

/// 윈도우 정렬: 단축키·메뉴·드래그 스냅으로 창을 정렬한다.
@MainActor
public final class WindowFeature: NSObject, IsletFeature {
    public let id = "window"
    public let title = "윈도우 정렬"
    public let systemImage = "rectangle.split.2x1"
    public var requiredPermissions: [Permission] { [.accessibility] }

    public let store: WindowShortcutStore
    private var tokens: [HotKeyCenter.Token] = []
    private let snapController = DragSnapController()

    public init(store: WindowShortcutStore? = nil) {
        self.store = store ?? WindowShortcutStore()
        super.init()
    }

    public func start() {
        store.onChange = { [weak self] in self?.registerAll() }
        store.onSnapChange = { [weak self] in self?.updateSnap() }
        registerAll()
        updateSnap()
    }

    public func stop() {
        tokens.forEach(HotKeyCenter.shared.unregister)
        tokens.removeAll()
        snapController.stop()
        store.onChange = nil
        store.onSnapChange = nil
    }

    public func makeSettingsView() -> AnyView {
        AnyView(WindowSettingsView(store: store))
    }

    public func makeMenuItems() -> [NSMenuItem] {
        let root = NSMenuItem(title: "윈도우 정렬", action: nil, keyEquivalent: "")
        let submenu = NSMenu()
        for (i, section) in WindowAction.Section.allCases.enumerated() {
            if i > 0 { submenu.addItem(.separator()) }
            let header = NSMenuItem(title: section.rawValue, action: nil, keyEquivalent: "")
            header.isEnabled = false
            submenu.addItem(header)
            for action in section.actions {
                let item = NSMenuItem(title: action.title, action: #selector(menuAction(_:)), keyEquivalent: "")
                item.target = self
                item.representedObject = action.rawValue
                item.image = NSImage(systemSymbolName: action.systemImage, accessibilityDescription: nil)
                if let combo = store.combo(for: action), let equivalent = combo.menuKeyEquivalent {
                    item.keyEquivalent = equivalent.key
                    item.keyEquivalentModifierMask = equivalent.modifiers
                }
                submenu.addItem(item)
            }
        }
        root.submenu = submenu
        return [root]
    }

    /// 맨 앞 앱의 포커스 창에 정렬 동작 (검색창 등 다른 기능에서 부름).
    public static func perform(_ action: WindowAction) {
        WindowManager.perform(action)
    }

    @objc private func menuAction(_ sender: NSMenuItem) {
        guard let raw = sender.representedObject as? String, let action = WindowAction(rawValue: raw) else { return }
        WindowManager.perform(action)
    }

    private func updateSnap() {
        if store.snapEnabled { snapController.start() } else { snapController.stop() }
    }

    private func registerAll() {
        tokens.forEach(HotKeyCenter.shared.unregister)
        tokens.removeAll()
        var errors: [WindowAction: String] = [:]
        for action in WindowAction.allCases {
            guard let combo = store.combo(for: action) else { continue }
            let half = action == .leftHalf || action == .rightHalf
            switch HotKeyCenter.shared.register(combo, owner: "윈도우 정렬: \(action.title)", allowsRepeat: !half,
                                                handler: { WindowManager.perform(action, repeatHalfToAdjacent: true) }) {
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
            Text("단축키·드래그로 맨 앞 창을 정렬합니다. 단축키는 아래에서 바꿀 수 있습니다.")
                .foregroundStyle(.secondary)
            Text("좌우 절반 단축키를 한 번 더 누르면 해당 방향의 인접 화면 같은 절반으로 이동합니다. 두 화면이 위아래 배치라면 다른 화면으로 이동합니다. 이동할 화면이 없으면 그대로 유지하며, 길게 누르는 자동 반복은 무시합니다.")
                .font(.caption).foregroundStyle(.secondary)


            Form {
                Section {
                    Toggle(isOn: $store.snapEnabled) {
                        VStack(alignment: .leading, spacing: 2) {
                            Text("화면 가장자리로 끌어서 스냅")
                            Text("모서리 → 사분면, 왼쪽·오른쪽 → 절반, 위 → 최대화, 아래 → 1/3 (아래를 따라 옆 칸으로 밀면 2/3). 세로 모니터는 좌우 가장자리 → 세로 1/3, 아래 → 아래쪽 절반.")
                                .font(.caption)
                                .foregroundStyle(.secondary)
                        }
                    }
                }
                ForEach(WindowAction.Section.allCases, id: \.self) { section in
                    Section(section.rawValue) {
                        ForEach(section.actions) { action in
                            LabeledContent {
                                ShortcutRecorder(combo: store.combo(for: action), owner: "윈도우 정렬: \(action.title)") { store.setCombo($0, for: action) }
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
                }
            }
            .formStyle(.grouped)

            HStack {
                Text("복원(⌃⌥⌫)은 Islet 이 마지막으로 옮기기 전 위치·크기로 되돌립니다.")
                    .font(.footnote).foregroundStyle(.secondary)
                Spacer()
                Button("단축키 기본값으로 되돌리기") { store.resetToDefaults() }
            }
        }
        .padding(20)
    }
}
