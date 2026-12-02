import Carbon.HIToolbox
import Foundation
import IsletCore

/// 스위처 설정. 변경 즉시 저장된다.
@MainActor
public final class AppSwitcherStore: ObservableObject {
    public struct Settings: Codable, Equatable, Sendable {
        /// nil = 스위처 끔.
        public var combo: KeyCombo?
        public var showThumbnails: Bool

        public static let `default` = Settings(
            combo: KeyCombo(keyCode: UInt32(kVK_Tab), carbonModifiers: UInt32(optionKey)),
            showThumbnails: true)
    }

    @Published public var settings: Settings {
        didSet {
            guard settings != oldValue else { return }
            storage.save(settings)
            if settings.combo != oldValue.combo { onComboChange?() }
        }
    }
    @Published public var registrationError: String?
    public var onComboChange: (() -> Void)?

    private let storage: CodableDefaults<Settings>

    public init(defaults: UserDefaults = .standard, key: String = "appSwitcher.settings") {
        storage = CodableDefaults(key: key, defaults: defaults)
        settings = storage.load() ?? .default
    }
}
