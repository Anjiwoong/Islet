import AppKit
import Combine
import ServiceManagement
import SwiftUI

/// SMAppService 추상화 (테스트에서 가짜로 바꿔 끼우기 위함).
public protocol LoginItemService: AnyObject {
    var status: SMAppService.Status { get }
    func register() throws
    func unregister() throws
}

extension SMAppService: LoginItemService {}

/// 로그인 시 자동 실행 관리.
///
/// 기본값은 켜짐: 처음 실행할 때(이 기능이 들어간 업데이트 후 첫 실행 포함) 한 번만 자동 등록한다.
/// 사용자가 끄면 그 뒤로는 다시 켜지 않는다.
@MainActor
public final class LoginItemController: ObservableObject {
    @Published public private(set) var status: SMAppService.Status
    @Published public private(set) var lastError: String?

    /// 자동 등록을 이미 한 번 시도했는지 기록하는 키.
    public static let defaultAppliedKey = "general.loginItem.defaultApplied.v1"

    private let service: LoginItemService
    private let defaults: UserDefaults

    public init(service: LoginItemService = SMAppService.mainApp, defaults: UserDefaults = .standard) {
        self.service = service
        self.defaults = defaults
        status = service.status
    }

    public var isEnabled: Bool { status == .enabled || status == .requiresApproval }
    public var requiresApproval: Bool { status == .requiresApproval }

    /// 기본값(켜짐)을 한 번만 적용한다. `eligible` 이 false 면(예: /Applications 밖의 개발 빌드) 아무것도 하지 않는다.
    public func applyDefaultIfNeeded(eligible: Bool) {
        guard eligible, !defaults.bool(forKey: Self.defaultAppliedKey) else { refresh(); return }
        defaults.set(true, forKey: Self.defaultAppliedKey)
        if service.status != .enabled { setEnabled(true) } else { refresh() }
    }

    public func setEnabled(_ enabled: Bool) {
        do {
            if enabled { try service.register() } else { try service.unregister() }
            lastError = nil
        } catch {
            lastError = error.localizedDescription
        }
        // 사용자가 직접 바꿨으면 이후 자동 등록하지 않는다.
        defaults.set(true, forKey: Self.defaultAppliedKey)
        refresh()
    }

    public func refresh() {
        status = service.status
    }

    public func openSystemSettings() {
        SMAppService.openSystemSettingsLoginItems()
    }

    /// 자동 등록 대상인지: /Applications 에 설치된 번들일 때만 (개발 중 빌드 폴더의 앱이 등록되지 않게).
    public static var isInstalledInApplications: Bool {
        Bundle.main.bundleURL.standardizedFileURL.path.hasPrefix("/Applications/")
    }
}

/// '일반' 설정 탭: 로그인 시 자동 실행 등.
@MainActor
public final class GeneralFeature: NSObject, IsletFeature {
    public let id = "general"
    public let title = "일반"
    public let systemImage = "gearshape"

    public let loginItem: LoginItemController
    /// 권한 → 그 권한을 쓰는 기능 이름 (설정 '일반' 페이지의 권한 표). 앱이 채운다.
    public var permissionUsage: [Permission: [String]] = [:]
    /// 자동 업데이트 (앱이 Sparkle 을 연결).
    public let updates = UpdateControls()
    /// '첫 실행 안내 다시 보기' (앱이 연결).
    public var onShowOnboarding: () -> Void = {}

    public init(loginItem: LoginItemController? = nil) {
        self.loginItem = loginItem ?? LoginItemController()
        super.init()
    }

    public func start() {
        loginItem.applyDefaultIfNeeded(eligible: LoginItemController.isInstalledInApplications)
    }

    public func makeSettingsView() -> AnyView {
        AnyView(GeneralSettingsView(loginItem: loginItem, updates: updates, permissionUsage: permissionUsage,
                                    showOnboarding: { [weak self] in self?.onShowOnboarding() }))
    }

    public func makeMenuItems() -> [NSMenuItem] {
        loginItem.refresh()
        let item = NSMenuItem(title: "로그인 시 자동 실행", action: #selector(toggleLoginItem), keyEquivalent: "")
        item.target = self
        item.state = loginItem.isEnabled ? .on : .off
        return [item]
    }

    @objc private func toggleLoginItem() {
        loginItem.setEnabled(!loginItem.isEnabled)
        if loginItem.requiresApproval { loginItem.openSystemSettings() }
    }
}

struct GeneralSettingsView: View {
    @ObservedObject var loginItem: LoginItemController
    @ObservedObject var updates: UpdateControls
    let permissionUsage: [Permission: [String]]
    let showOnboarding: () -> Void
    @ObservedObject private var permissions = PermissionMonitor.shared
    private let timer = Timer.publish(every: 2, on: .main, in: .common).autoconnect()

    var body: some View {
        Form {
            Section {
                HStack(spacing: 14) {
                    Image(nsImage: NSApp.applicationIconImage).resizable().frame(width: 52, height: 52)
                    VStack(alignment: .leading, spacing: 2) {
                        Text("Islet").font(.headline)
                        Text("버전 \(version) · macOS \(ProcessInfo.processInfo.operatingSystemVersionString)")
                            .font(.caption).foregroundStyle(.secondary)
                        Text(Bundle.main.bundlePath).font(.caption2).foregroundStyle(.tertiary).lineLimit(1).truncationMode(.middle)
                    }
                }
                .padding(.vertical, 4)
            }
            Section {
                Toggle("로그인 시 자동 실행", isOn: Binding(get: { loginItem.isEnabled }, set: { loginItem.setEnabled($0) }))
                if loginItem.requiresApproval {
                    VStack(alignment: .leading, spacing: 6) {
                        Label("시스템 설정에서 승인이 필요합니다", systemImage: "exclamationmark.triangle.fill")
                            .foregroundStyle(.orange)
                        Text("시스템 설정 › 일반 › 로그인 항목 및 확장 프로그램에서 Islet 을 허용해야 로그인 시 실행됩니다.")
                            .font(.callout).foregroundStyle(.secondary)
                        Button("로그인 항목 설정 열기") { loginItem.openSystemSettings() }
                    }
                }
                if let error = loginItem.lastError {
                    Label(error, systemImage: "xmark.octagon").foregroundStyle(.red)
                }
                if !LoginItemController.isInstalledInApplications {
                    Text("지금 실행 중인 Islet 은 /Applications 밖에 있습니다. scripts/install.sh 로 설치한 /Applications/Islet.app 에서 설정하세요.")
                        .font(.caption).foregroundStyle(.secondary)
                }
            }
            Section("업데이트") {
                Toggle(isOn: Binding(get: { updates.automaticallyChecks }, set: { updates.setAutomaticallyChecks($0) })) {
                    Text("자동으로 업데이트 확인")
                    Text("하루 한 번 새 버전이 있는지 확인하고, 있으면 설치할지 묻습니다.").font(.caption).foregroundStyle(.secondary)
                }
                .disabled(!updates.isAvailable)
                LabeledContent {
                    Button("지금 확인") { updates.checkNow() }
                        .disabled(!updates.isAvailable || !updates.canCheck)
                } label: {
                    Text("새 버전 확인")
                    Text(updateStatus).font(.caption).foregroundStyle(.secondary)
                }
            }
            Section {
                LabeledContent {
                    Button("다시 보기", action: showOnboarding)
                } label: {
                    Text("첫 실행 안내")
                    Text("기능 소개와 권한 설정을 처음부터 다시 봅니다.").font(.caption).foregroundStyle(.secondary)
                }
            }
            Section("권한") {
                ForEach(Permission.allCases, id: \.self) { permission in
                    HStack(spacing: 10) {
                        Image(systemName: permission.symbol).frame(width: 22).foregroundStyle(.secondary)
                        VStack(alignment: .leading, spacing: 2) {
                            Text(permission.title)
                            Text((permissionUsage[permission] ?? []).joined(separator: " · "))
                                .font(.caption).foregroundStyle(.secondary)
                        }
                        Spacer()
                        if permissions.isGranted(permission) {
                            Image(systemName: "checkmark.circle.fill").foregroundStyle(.green).help("허용됨")
                        } else {
                            Button("허용…") {
                                permission.request()
                                permission.openSystemSettings()
                            }
                            .buttonStyle(.borderedProminent)
                        }
                    }
                }
            }
        }
        .formStyle(.grouped)
        .onAppear { loginItem.refresh() }
        .onReceive(timer) { _ in loginItem.refresh() }
    }

    private var updateStatus: String {
        guard updates.isAvailable else { return "/Applications 에 설치한 Islet 에서 사용할 수 있습니다." }
        guard let date = updates.lastCheckDate else { return "아직 확인하지 않았습니다." }
        return "마지막 확인: \(date.formatted(date: .abbreviated, time: .shortened))"
    }

    private var version: String {
        let short = Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String
        let build = Bundle.main.object(forInfoDictionaryKey: "CFBundleVersion") as? String
        guard let short else { return "개발 빌드" }
        return build.map { "\(short) (\($0))" } ?? short
    }
}
