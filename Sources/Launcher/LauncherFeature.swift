import SwiftUI
import IsletCore

/// 단축키 앱 실행기: 전역 단축키로 지정한 앱을 열거나 앞으로 가져온다.
@MainActor
public final class LauncherFeature: IsletFeature {
    public let id = "launcher"
    public let title = "앱 단축키"
    public let systemImage = "command"
    /// 앱별 단축키는 설정 창 '앱' 페이지에서 편집한다.
    public var showsInSettings: Bool { false }

    public let store: LauncherStore
    private var tokens: [HotKeyCenter.Token] = []

    public init(store: LauncherStore? = nil) {
        self.store = store ?? LauncherStore()
    }

    public func start() {
        store.onChange = { [weak self] _ in self?.registerAll() }
        registerAll()
    }

    public func stop() {
        unregisterAll()
        store.onChange = nil
    }

    public func makeSettingsView() -> AnyView {
        AnyView(LauncherSettingsView(store: store))
    }

    private func unregisterAll() {
        tokens.forEach(HotKeyCenter.shared.unregister)
        tokens.removeAll()
    }

    private func registerAll() {
        unregisterAll()
        var errors: [UUID: String] = [:]
        for binding in store.bindings {
            guard let combo = binding.combo else { continue }
            let id = binding.id
            let result = HotKeyCenter.shared.register(combo, owner: LauncherBinding.ownerName(binding.displayName)) { [weak self] in
                // 최신 설정 기준으로 실행 (경로가 바뀌었을 수 있으므로).
                guard let current = self?.store.bindings.first(where: { $0.id == id }) else { return }
                AppToggler.toggle(current)
            }
            switch result {
            case .success(let token):
                tokens.append(token)
            case .failure(.alreadyTaken):
                errors[id] = "다른 앱이나 시스템이 이미 사용 중인 단축키입니다."
            case .failure(.failed(let status)):
                errors[id] = "단축키 등록 실패 (OSStatus \(status))"
            }
        }
        store.registrationErrors = errors
    }
}
