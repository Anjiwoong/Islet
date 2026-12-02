import AppKit
import ApplicationServices
import Combine
import CoreBluetooth
import CoreGraphics
import SwiftUI

/// 시스템 권한(TCC) 확인·요청 도우미.
public enum Permission: String, CaseIterable, Sendable {
    /// 손쉬운 사용 — 다른 앱의 창 조작(AXUIElement).
    case accessibility
    /// 화면 기록 — 창 썸네일, 다른 앱 창 제목(CGWindowList).
    case screenRecording
    /// 입력 모니터링 — 키 입력 감지(CGEventTap listen).
    case inputMonitoring
    /// 블루투스 — 기기 연결·해제 알림.
    case bluetooth

    public var title: String {
        switch self {
        case .accessibility: "손쉬운 사용"
        case .screenRecording: "화면 및 시스템 오디오 녹음"
        case .inputMonitoring: "입력 모니터링"
        case .bluetooth: "블루투스"
        }
    }

    /// SF Symbol.
    public var symbol: String {
        switch self {
        case .accessibility: "hand.raised"
        case .screenRecording: "rectangle.dashed.badge.record"
        case .inputMonitoring: "keyboard"
        case .bluetooth: "dot.radiowaves.left.and.right"
        }
    }

    @MainActor
    public var isGranted: Bool {
        switch self {
        case .accessibility: AXIsProcessTrusted()
        case .screenRecording: CGPreflightScreenCaptureAccess()
        case .inputMonitoring: CGPreflightListenEventAccess()
        case .bluetooth: CBManager.authorization == .allowedAlways
        }
    }

    /// 시스템 권한 요청 대화상자를 띄운다 (보통 처음 한 번만 뜸).
    @MainActor
    @discardableResult
    public func request() -> Bool {
        switch self {
        case .accessibility:
            let options = [kAXTrustedCheckOptionPrompt.takeUnretainedValue() as String: true] as CFDictionary
            return AXIsProcessTrustedWithOptions(options)
        case .screenRecording:
            return CGRequestScreenCaptureAccess()
        case .inputMonitoring:
            return CGRequestListenEventAccess()
        case .bluetooth:
            BluetoothAuthorizationRequester.shared.request()
            return CBManager.authorization == .allowedAlways
        }
    }

    @MainActor
    public func openSystemSettings() {
        let anchor = switch self {
        case .accessibility: "Privacy_Accessibility"
        case .screenRecording: "Privacy_ScreenCapture"
        case .inputMonitoring: "Privacy_ListenEvent"
        case .bluetooth: "Privacy_Bluetooth"
        }
        if let url = URL(string: "x-apple.systempreferences:com.apple.preference.security?\(anchor)") {
            NSWorkspace.shared.open(url)
        }
    }
}

/// 블루투스 권한 대화상자 띄우기: CBCentralManager 를 만들면 (아직 결정 전일 때) 시스템이 묻는다.
/// 메인 스레드를 막지 않도록 IOBluetooth 대신 CoreBluetooth 를 쓰고, 결과가 나올 때까지 관리자를 붙잡아 둔다.
@MainActor
final class BluetoothAuthorizationRequester: NSObject, CBCentralManagerDelegate {
    static let shared = BluetoothAuthorizationRequester()
    private var manager: CBCentralManager?

    func request() {
        guard CBManager.authorization == .notDetermined, manager == nil else { return }
        manager = CBCentralManager(delegate: self, queue: .main, options: [CBCentralManagerOptionShowPowerAlertKey: false])
    }

    nonisolated func centralManagerDidUpdateState(_ central: CBCentralManager) {
        MainActor.assumeIsolated {
            if CBManager.authorization != .notDetermined { manager = nil }
        }
    }
}

/// 권한이 없을 때 설정 화면에 보여 주는 안내 상자. 권한이 생기면 자동으로 사라진다.
public struct PermissionNotice: View {
    let permission: Permission
    let reason: String
    @State private var granted: Bool
    private let timer = Timer.publish(every: 1, on: .main, in: .common).autoconnect()

    @MainActor
    public init(_ permission: Permission, reason: String) {
        self.permission = permission
        self.reason = reason
        _granted = State(initialValue: permission.isGranted)
    }

    public var body: some View {
        Group {
            if !granted {
                HStack(alignment: .top, spacing: 12) {
                    Image(systemName: "exclamationmark.triangle.fill")
                        .foregroundStyle(.yellow)
                        .font(.title2)
                    VStack(alignment: .leading, spacing: 6) {
                        Text("\(permission.title) 권한이 필요합니다").font(.headline)
                        Text("\(reason) 시스템 설정 › 개인정보 보호 및 보안 › \(permission.title)에서 Islet 을 켜 주세요. 켜면 이 안내는 자동으로 사라집니다.")
                            .font(.callout)
                            .foregroundStyle(.secondary)
                            .fixedSize(horizontal: false, vertical: true)
                        HStack {
                            Button("권한 요청") { permission.request() }
                            Button("시스템 설정 열기") { permission.openSystemSettings() }
                        }
                    }
                }
                .padding(12)
                .frame(maxWidth: .infinity, alignment: .leading)
                .background(.yellow.opacity(0.12), in: RoundedRectangle(cornerRadius: 8))
            }
        }
        .onReceive(timer) { _ in granted = permission.isGranted }
    }
}
