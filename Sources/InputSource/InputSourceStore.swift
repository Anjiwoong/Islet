import Foundation
import IsletCore

/// "이 앱이 앞으로 오면 이 입력기" 규칙 하나.
public struct InputSourceRule: Codable, Identifiable, Hashable, Sendable {
    public var id: UUID
    public var appPath: String
    public var bundleIdentifier: String?
    public var displayName: String
    /// nil = 지정 안 함 (전환하지 않음).
    public var inputSourceID: String?
    /// 이 앱만 강화 모드를 켜거나 끔. nil = 전체 설정을 따름. (예전 저장값에는 없는 필드 — 없으면 nil)
    public var enhancedMode: Bool?

    public init(id: UUID = UUID(), appPath: String, bundleIdentifier: String?, displayName: String,
                inputSourceID: String? = nil, enhancedMode: Bool? = nil) {
        self.id = id
        self.appPath = appPath
        self.bundleIdentifier = bundleIdentifier
        self.displayName = displayName
        self.inputSourceID = inputSourceID
        self.enhancedMode = enhancedMode
    }

    /// 아무것도 지정하지 않은 규칙 (저장할 필요 없음).
    public var isEmpty: Bool { inputSourceID == nil && enhancedMode == nil }

    public init(appURL: URL, inputSourceID: String? = nil) {
        self.init(appPath: appURL.path, bundleIdentifier: AppBundle.bundleIdentifier(at: appURL),
                  displayName: AppBundle.displayName(at: appURL), inputSourceID: inputSourceID)
    }
}

/// 입력기 규칙 저장소. 변경 즉시 UserDefaults 에 저장된다.
@MainActor
public final class InputSourceStore: ObservableObject {
    @Published public private(set) var rules: [InputSourceRule]
    /// CJKV 입력기 전환이 안 먹는 경우를 위한 강화 모드 (잠깐 포커스를 가져왔다 돌려줌).
    @Published public var enhancedMode: Bool {
        didSet { defaults.set(enhancedMode, forKey: enhancedKey) }
    }

    private let storage: CodableDefaults<[InputSourceRule]>
    private let defaults: UserDefaults
    private let enhancedKey: String

    public init(defaults: UserDefaults = .standard, keyPrefix: String = "inputSource") {
        self.defaults = defaults
        storage = CodableDefaults(key: "\(keyPrefix).rules", defaults: defaults)
        enhancedKey = "\(keyPrefix).enhancedMode"
        rules = storage.load() ?? []
        enhancedMode = defaults.bool(forKey: enhancedKey)
    }

    public func add(appURL: URL) {
        guard !rules.contains(where: { $0.appPath == appURL.path }) else { return }
        rules.append(InputSourceRule(appURL: appURL))
        commit()
    }

    public func remove(id: UUID) {
        rules.removeAll { $0.id == id }
        commit()
    }

    public func setInputSource(_ inputSourceID: String?, for id: UUID) {
        guard let index = rules.firstIndex(where: { $0.id == id }) else { return }
        rules[index].inputSourceID = inputSourceID
        commit()
    }

    // MARK: 앱 중심 편집 (설정 창 '앱' 페이지)

    public func rule(forAppPath path: String, bundleIdentifier: String?) -> InputSourceRule? {
        rules.first { AppBundle.sameApp(path: path, bundleIdentifier: bundleIdentifier,
                                        otherPath: $0.appPath, otherBundleIdentifier: $0.bundleIdentifier) }
    }

    public func setInputSource(_ inputSourceID: String?, forAppPath path: String, bundleIdentifier: String?, displayName: String) {
        update(path: path, bundleIdentifier: bundleIdentifier, displayName: displayName) { $0.inputSourceID = inputSourceID }
    }

    /// 앱별 강화 모드 (nil = 전체 설정 따름).
    public func setEnhancedMode(_ enabled: Bool?, forAppPath path: String, bundleIdentifier: String?, displayName: String) {
        update(path: path, bundleIdentifier: bundleIdentifier, displayName: displayName) { $0.enhancedMode = enabled }
    }

    /// 규칙을 고치거나 만들고, 비게 되면 지운다.
    private func update(path: String, bundleIdentifier: String?, displayName: String, _ change: (inout InputSourceRule) -> Void) {
        if let index = rules.firstIndex(where: { AppBundle.sameApp(path: path, bundleIdentifier: bundleIdentifier,
                                                                    otherPath: $0.appPath, otherBundleIdentifier: $0.bundleIdentifier) }) {
            change(&rules[index])
            if rules[index].isEmpty { rules.remove(at: index) }
        } else {
            var rule = InputSourceRule(appPath: path, bundleIdentifier: bundleIdentifier, displayName: displayName)
            change(&rule)
            guard !rule.isEmpty else { return }
            rules.append(rule)
        }
        commit()
    }

    /// 앱에 적용할 강화 모드: 앱별 지정이 있으면 그것, 없으면 전체 설정.
    public func enhancedMode(bundleIdentifier: String?, appPath: String?) -> Bool {
        matchingRule(bundleIdentifier: bundleIdentifier, appPath: appPath)?.enhancedMode ?? enhancedMode
    }

    /// 활성화된 앱에 적용할 입력기 ID. 규칙이 없거나 '지정 안 함'이면 nil.
    /// 번들 ID 가 우선이고, 번들 ID 가 없는 앱은 경로로 비교한다.
    public func inputSourceID(bundleIdentifier: String?, appPath: String?) -> String? {
        matchingRule(bundleIdentifier: bundleIdentifier, appPath: appPath)?.inputSourceID
    }

    private func matchingRule(bundleIdentifier: String?, appPath: String?) -> InputSourceRule? {
        rules.first { rule in
            if let bid = bundleIdentifier, let ruleBID = rule.bundleIdentifier { return bid == ruleBID }
            guard let appPath else { return false }
            return URL(fileURLWithPath: appPath).standardizedFileURL == URL(fileURLWithPath: rule.appPath).standardizedFileURL
        }
    }

    private func commit() {
        storage.save(rules)
    }
}
