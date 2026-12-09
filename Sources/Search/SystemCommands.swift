import AppKit
import Carbon.HIToolbox
import CoreWLAN
import IsletCore

/// 검색창의 시스템 명령. 공개 API 로 할 수 있는 것만 둔다.
///
/// - 화면 잠금: 시스템 단축키 ⌃⌘Q 를 보낸다 (손쉬운 사용 권한 필요).
/// - 잠자기: `pmset sleepnow`.
/// - 휴지통 비우기: 확인한 뒤 Finder 에 요청 (처음 한 번 Finder 제어 허용을 묻는다).
/// - 다크 모드 전환: 시스템 이벤트에 요청 (처음 한 번 제어 허용을 묻는다).
/// - Wi‑Fi 켜기·끄기: CoreWLAN.
/// - 블루투스는 켜고 끄는 공개 API 가 없어 설정 화면만 연다.
@MainActor
public enum SystemCommands {
    public static func all() -> [SearchCommand] {
        [
            SearchCommand(id: "system.lock", title: "화면 잠금", subtitle: "⌃⌘Q 와 같음", symbol: "lock.fill", isSystem: true,
                          keywords: ["lock screen", "lock", "잠그기"]) { lockScreen() },
            SearchCommand(id: "system.sleep", title: "잠자기", subtitle: "Mac 을 바로 잠재우기", symbol: "moon.zzz.fill", isSystem: true,
                          keywords: ["sleep", "슬립"]) { sleep() },
            SearchCommand(id: "system.emptyTrash", title: "휴지통 비우기", subtitle: "확인한 뒤 비웁니다", symbol: "trash.slash.fill", isSystem: true,
                          keywords: ["empty trash", "trash"]) { emptyTrash() },
            SearchCommand(id: "system.darkMode", title: "다크 모드 전환", subtitle: "밝은 모드 ↔ 어두운 모드", symbol: "circle.lefthalf.filled", isSystem: true,
                          keywords: ["dark mode", "light mode", "appearance", "라이트 모드", "어두운 모드", "밝은 모드"]) { toggleDarkMode() },
            SearchCommand(id: "system.wifiOn", title: "Wi‑Fi 켜기", subtitle: "무선 네트워크 켜기", symbol: "wifi", isSystem: true,
                          keywords: ["wifi on", "wi-fi on", "와이파이 켜기", "무선 켜기"]) { setWiFi(true) },
            SearchCommand(id: "system.wifiOff", title: "Wi‑Fi 끄기", subtitle: "무선 네트워크 끄기", symbol: "wifi.slash", isSystem: true,
                          keywords: ["wifi off", "wi-fi off", "와이파이 끄기", "무선 끄기"]) { setWiFi(false) },
            SearchCommand(id: "system.bluetoothSettings", title: "블루투스 설정 열기", subtitle: "켜고 끄기는 설정에서", symbol: "dot.radiowaves.left.and.right",
                          isSystem: true, keywords: ["bluetooth", "블루투스"]) { openSettingsPane("com.apple.BluetoothSettings") },
        ]
    }

    // MARK: - 동작

    static func lockScreen() {
        guard PermissionPromptThrottle.shared.ensure(.accessibility) else {
            notify("화면 잠금", detail: "손쉬운 사용 권한이 필요합니다", symbol: "lock.fill")
            return
        }
        // 검색창이 닫히고 키 입력이 원래 앱으로 돌아간 뒤에 보낸다.
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.15) {
            let source = CGEventSource(stateID: .hidSystemState)
            let flags: CGEventFlags = [.maskCommand, .maskControl]
            let down = CGEvent(keyboardEventSource: source, virtualKey: CGKeyCode(kVK_ANSI_Q), keyDown: true)
            let up = CGEvent(keyboardEventSource: source, virtualKey: CGKeyCode(kVK_ANSI_Q), keyDown: false)
            down?.flags = flags
            up?.flags = flags
            down?.post(tap: .cghidEventTap)
            up?.post(tap: .cghidEventTap)
        }
    }

    static func sleep() {
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.2) {
            let process = Process()
            process.executableURL = URL(fileURLWithPath: "/usr/bin/pmset")
            process.arguments = ["sleepnow"]
            process.standardOutput = FileHandle.nullDevice
            process.standardError = FileHandle.nullDevice
            do { try process.run() } catch { NSSound.beep() }
        }
    }

    static func emptyTrash() {
        let alert = NSAlert()
        alert.messageText = "휴지통을 비울까요?"
        alert.informativeText = "휴지통에 있는 항목을 영구히 지웁니다. 되돌릴 수 없습니다."
        alert.addButton(withTitle: "비우기")
        alert.addButton(withTitle: "취소")
        alert.buttons.first?.hasDestructiveAction = true
        NSApp.activate(ignoringOtherApps: true)
        guard alert.runModal() == .alertFirstButtonReturn else { return }
        runScript("tell application \"Finder\" to empty trash", failure: "휴지통을 비우지 못했습니다")
    }

    static func toggleDarkMode() {
        runScript("tell application \"System Events\" to tell appearance preferences to set dark mode to not dark mode",
                  failure: "모드를 바꾸지 못했습니다")
    }

    static func setWiFi(_ on: Bool) {
        guard let interface = CWWiFiClient.shared().interface() else {
            notify("Wi‑Fi", detail: "무선 장치를 찾지 못했습니다", symbol: "wifi.exclamationmark")
            return
        }
        do {
            try interface.setPower(on)
            notify(on ? "Wi‑Fi 켬" : "Wi‑Fi 끔", detail: nil, symbol: on ? "wifi" : "wifi.slash")
        } catch {
            notify("Wi‑Fi", detail: "바꾸지 못했습니다", symbol: "wifi.exclamationmark")
        }
    }

    static func openSettingsPane(_ id: String) {
        guard let url = URL(string: "x-apple.systempreferences:\(id)") else { return }
        NSWorkspace.shared.open(url)
    }

    /// AppleScript 실행 (처음 한 번 '제어 허용' 을 묻는다). 실패하면 아일랜드로 알린다.
    private static func runScript(_ source: String, failure: String) {
        var error: NSDictionary?
        NSAppleScript(source: source)?.executeAndReturnError(&error)
        if let error {
            let code = (error[NSAppleScript.errorNumber] as? Int) ?? 0
            // -1743: 사용자가 제어를 허용하지 않음 · -128: 취소
            guard code != -128 else { return }
            let detail = code == -1743 ? "시스템 설정 › 개인정보 보호 및 보안 › 자동화에서 Islet 을 허용하세요" : nil
            notify(failure, detail: detail, symbol: "exclamationmark.triangle.fill")
        }
    }

    private static func notify(_ title: String, detail: String?, symbol: String) {
        IsletEvents.post(IsletEvent(kind: .general, symbol: symbol, title: title, detail: detail))
    }
}
