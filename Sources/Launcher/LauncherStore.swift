import Foundation
import IsletCore

/// 런처 설정(단축키 목록)의 단일 저장소. 변경 즉시 UserDefaults 에 저장된다.
@MainActor
public final class LauncherStore: ObservableObject {
    @Published public private(set) var bindings: [LauncherBinding]
    /// 단축키 등록 실패 사유 (바인딩 ID → 메시지). LauncherFeature 가 채운다.
    @Published public var registrationErrors: [UUID: String] = [:]

    /// 설정이 바뀔 때마다 호출 (단축키 재등록용).
    public var onChange: (([LauncherBinding]) -> Void)?

    private let storage: CodableDefaults<[LauncherBinding]>

    public init(defaults: UserDefaults = .standard, key: String = "launcher.bindings") {
        storage = CodableDefaults(key: key, defaults: defaults)
        bindings = storage.load() ?? []
    }

    public func add(appURL: URL) {
        // 같은 앱은 한 번만 추가.
        guard !bindings.contains(where: { $0.appPath == appURL.path }) else { return }
        bindings.append(LauncherBinding(appURL: appURL))
        commit()
    }

    public func remove(id: UUID) {
        bindings.removeAll { $0.id == id }
        registrationErrors[id] = nil
        commit()
    }

    /// 단축키 지정. 다른 바인딩이 같은 단축키를 쓰고 있으면 그쪽의 단축키를 해제한다.
    public func setCombo(_ combo: KeyCombo?, for id: UUID) {
        guard let index = bindings.firstIndex(where: { $0.id == id }) else { return }
        if let combo {
            for i in bindings.indices where i != index && bindings[i].combo == combo {
                bindings[i].combo = nil
            }
        }
        bindings[index].combo = combo
        commit()
    }

    private func commit() {
        storage.save(bindings)
        onChange?(bindings)
    }
}
