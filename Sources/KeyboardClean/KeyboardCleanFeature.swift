import AppKit
import SwiftUI
import IsletCore

/// 키보드 청소 모드: 정해진 시간 동안 모든 키 입력을 막고 화면에 안내 오버레이를 띄운다.
@MainActor
public final class KeyboardCleanFeature: NSObject, IsletFeature, ObservableObject {
    public let id = "keyboardClean"
    public let title = "키보드 청소"
    public let systemImage = "keyboard"
    public var requiredPermissions: [Permission] { [.accessibility] }

    public let settings: KeyboardCleanSettings
    @Published public private(set) var isActive = false
    @Published public private(set) var lastError: String?

    private let blocker = KeyboardBlocker()
    private let overlay = CleanOverlay()
    private var countdown: KeyboardCleanCountdown?
    private var timer: Timer?

    public init(settings: KeyboardCleanSettings? = nil) {
        self.settings = settings ?? KeyboardCleanSettings()
        super.init()
        overlay.model.onUnlock = { [weak self] in self?.finish() }
    }

    public func stop() { finish() }

    public var statusSymbol: String? { isActive ? "keyboard.badge.ellipsis" : nil }

    public func makeSettingsView() -> AnyView {
        AnyView(KeyboardCleanSettingsView(feature: self, settings: settings))
    }

    public func makeMenuItems() -> [NSMenuItem] {
        let item = NSMenuItem(title: isActive ? "키보드 청소 모드 해제" : "키보드 청소 모드 시작 (\(KeyboardCleanCountdown.format(settings.durationSeconds)))",
                              action: #selector(toggleFromMenu), keyEquivalent: "")
        item.target = self
        item.image = NSImage(systemSymbolName: "keyboard", accessibilityDescription: nil)
        return [item]
    }

    @objc private func toggleFromMenu() { toggle() }

    /// 켜져 있으면 해제, 아니면 시작 (실패하면 이유를 알림 창으로).
    public func toggle() {
        if isActive { finish() } else { begin(showAlertOnFailure: true) }
    }

    /// 시작. 실패하면 이유를 `lastError` 에 남기고 false.
    @discardableResult
    public func begin(showAlertOnFailure: Bool = false) -> Bool {
        guard !isActive else { return true }
        do {
            try blocker.start(accessibilityGranted: Permission.accessibility.isGranted)
        } catch {
            lastError = error.message
            if showAlertOnFailure { presentFailure(error) }
            return false
        }
        lastError = nil
        isActive = true
        countdown = KeyboardCleanCountdown(startDate: Date(), duration: TimeInterval(settings.durationSeconds))
        overlay.model.remaining = settings.durationSeconds
        overlay.model.blockedCount = 0
        overlay.show()
        timer = Timer.scheduledTimer(withTimeInterval: 0.25, repeats: true) { [weak self] _ in
            MainActor.assumeIsolated { self?.tick() }
        }
        IsletFeatureStatus.post()
        IsletEvents.post(IsletEvent(kind: .keyboardClean, symbol: "keyboard.badge.ellipsis", title: "키보드 청소 시작",
                                    detail: "\(KeyboardCleanCountdown.format(settings.durationSeconds)) 후 자동 해제"))
        return true
    }

    public func finish() {
        timer?.invalidate()
        timer = nil
        blocker.stop()
        overlay.hide()
        countdown = nil
        guard isActive else { return }
        isActive = false
        IsletFeatureStatus.post()
        IsletEvents.post(IsletEvent(kind: .keyboardClean, symbol: "keyboard", title: "키보드 청소 끝", detail: "키 입력이 다시 동작합니다"))
    }

    private func tick() {
        guard let countdown else { return finish() }
        let now = Date()
        overlay.model.remaining = countdown.remainingSeconds(at: now)
        overlay.model.blockedCount = blocker.blockedCount
        if countdown.isFinished(at: now) { finish() }
    }

    private func presentFailure(_ error: KeyboardBlocker.StartError) {
        let alert = NSAlert()
        alert.messageText = "키보드 청소 모드를 시작할 수 없습니다"
        alert.informativeText = error.message
        alert.addButton(withTitle: "시스템 설정 열기")
        alert.addButton(withTitle: "닫기")
        NSApp.activate()
        if alert.runModal() == .alertFirstButtonReturn {
            Permission.accessibility.request()
            Permission.accessibility.openSystemSettings()
        }
    }
}

struct KeyboardCleanSettingsView: View {
    @ObservedObject var feature: KeyboardCleanFeature
    @ObservedObject var settings: KeyboardCleanSettings

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text("키보드를 닦는 동안 모든 키 입력(일반·수정키·미디어·밝기 키)을 막습니다. 마우스·트랙패드는 그대로 쓸 수 있어 화면의 '해제' 버튼으로 언제든 끝낼 수 있고, 정한 시간이 지나면 자동으로 해제됩니다.")
                .foregroundStyle(.secondary)


            Form {
                Stepper(value: $settings.durationSeconds, in: KeyboardCleanSettings.durationRange, step: 10) {
                    LabeledContent("자동 해제 시간", value: KeyboardCleanCountdown.format(settings.durationSeconds))
                }
                LabeledContent("상태") {
                    Text(feature.isActive ? "청소 중" : "꺼짐").foregroundStyle(feature.isActive ? .orange : .secondary)
                }
            }
            .formStyle(.grouped)

            HStack {
                Button(feature.isActive ? "해제" : "지금 시작") {
                    if feature.isActive { feature.finish() } else { feature.begin() }
                }
                .buttonStyle(.borderedProminent)
                Text("메뉴바 메뉴에서도 시작할 수 있습니다.").font(.footnote).foregroundStyle(.secondary)
            }
            if let error = feature.lastError {
                Label(error, systemImage: "xmark.octagon").foregroundStyle(.red)
            }
            Text("참고: 전원 버튼·Touch ID 와 일부 내장 키보드 하드웨어 키(밝기 등, 기종에 따라)는 시스템이 먼저 처리해 막히지 않을 수 있습니다. 안전을 위해 최대 10분까지만 설정할 수 있습니다.")
                .font(.footnote)
                .foregroundStyle(.secondary)
            Spacer()
        }
        .padding(20)
    }
}
