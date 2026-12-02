import AppKit
import Combine
import Sparkle
import IsletCore

/// Sparkle 2 로 GitHub 릴리스의 appcast.xml 을 보고 새 버전을 설치한다.
///
/// - 피드 주소·공개키(EdDSA)는 Info.plist 의 SUFeedURL·SUPublicEDKey. 개인키는 릴리스하는 사람의 키체인에만 있다.
/// - 시험용으로 피드를 바꾸려면: `defaults write com.islet.app IsletUpdateFeedURL http://127.0.0.1:8000/appcast.xml`
///   (이 Mac 안 주소만 허용 — `UpdateFeedPolicy`)
@MainActor
final class AppUpdater: NSObject, SPUUpdaterDelegate {
    nonisolated static let feedOverrideKey = "IsletUpdateFeedURL"

    private let controls: UpdateControls
    private var controller: SPUStandardUpdaterController?
    private var cancellables: Set<AnyCancellable> = []

    init(controls: UpdateControls) {
        self.controls = controls
        super.init()
    }

    /// 앱 번들(.app)로 실행할 때만 켠다. `swift run`·스냅샷 모드에서는 쓰지 않는다.
    func start() {
        guard Bundle.main.bundleURL.pathExtension == "app",
              Bundle.main.object(forInfoDictionaryKey: "SUPublicEDKey") != nil else { return }
        let controller = SPUStandardUpdaterController(startingUpdater: true, updaterDelegate: self, userDriverDelegate: nil)
        self.controller = controller
        let updater = controller.updater
        controls.isAvailable = true
        controls.automaticallyChecks = updater.automaticallyChecksForUpdates
        controls.lastCheckDate = updater.lastUpdateCheckDate
        controls.onSetAutomaticallyChecks = { updater.automaticallyChecksForUpdates = $0 }
        controls.onCheckNow = { [weak self] in self?.checkForUpdates() }
        updater.publisher(for: \.canCheckForUpdates)
            .receive(on: DispatchQueue.main)
            .sink { [controls] in controls.canCheck = $0 }
            .store(in: &cancellables)
        updater.publisher(for: \.lastUpdateCheckDate)
            .receive(on: DispatchQueue.main)
            .sink { [controls] in controls.lastCheckDate = $0 }
            .store(in: &cancellables)
    }

    /// '지금 확인' — 결과(최신 버전입니다 / 새 버전 설치)를 창으로 보여 준다.
    func checkForUpdates() {
        guard let controller else { return }
        NSApp.activate()
        controller.checkForUpdates(nil)
    }

    // MARK: SPUUpdaterDelegate

    nonisolated func feedURLString(for updater: SPUUpdater) -> String? {
        UpdateFeedPolicy.allowedOverride(UserDefaults.standard.string(forKey: Self.feedOverrideKey))
    }

}
