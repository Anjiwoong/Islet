import AppKit
import SwiftUI
import IsletCore

/// 앱별 기본 입력기 자동 전환: 앱이 앞으로 오면 그 앱에 정해 둔 입력기로 바꾼다.
/// 앱이 활성화될 때 그 앱에 지정된 입력기로 전환한다. '지정 안 함'이면 그대로 둔다.
@MainActor
public final class InputSourceFeature: IsletFeature {
    public let id = "inputSource"
    public let title = "입력기"
    public let systemImage = "globe"

    public let store: InputSourceStore
    private let switcher = InputSourceSwitcher()
    private var observer: NSObjectProtocol?

    public init(store: InputSourceStore? = nil) {
        self.store = store ?? InputSourceStore()
    }

    public func start() {
        guard observer == nil else { return }
        observer = NSWorkspace.shared.notificationCenter.addObserver(
            forName: NSWorkspace.didActivateApplicationNotification, object: nil, queue: .main
        ) { [weak self] note in
            guard let app = note.userInfo?[NSWorkspace.applicationUserInfoKey] as? NSRunningApplication else { return }
            MainActor.assumeIsolated { self?.applicationDidActivate(app) }
        }
    }

    public func stop() {
        if let observer { NSWorkspace.shared.notificationCenter.removeObserver(observer) }
        observer = nil
    }

    public func makeSettingsView() -> AnyView {
        AnyView(InputSourceSettingsView(store: store))
    }

    private func applicationDidActivate(_ app: NSRunningApplication) {
        // Islet 자신(설정 창, 강화 모드의 포커스 패널)은 무시.
        guard app.processIdentifier != ProcessInfo.processInfo.processIdentifier else { return }
        guard let targetID = store.inputSourceID(bundleIdentifier: app.bundleIdentifier, appPath: app.bundleURL?.path) else { return }
        switcher.switchTo(targetID, enhanced: store.enhancedMode(bundleIdentifier: app.bundleIdentifier, appPath: app.bundleURL?.path), for: app)
    }
}
