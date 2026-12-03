import AppKit
import ApplicationServices
import IsletCore

/// 스위처 항목 하나 (화면 표시 + 전환용 정보).
struct SwitcherItem: Identifiable {
    let id: String
    let candidate: SwitcherCandidate
    let app: NSRunningApplication
    let icon: NSImage
    let axWindow: AXUIElement?

    var title: String { candidate.title }

    /// 종류만 바꾼 항목 (스위처 안에서 최소화·되돌리기 직후).
    func with(kind: SwitcherCandidate.Kind) -> SwitcherItem {
        var candidate = candidate
        candidate.kind = kind
        return SwitcherItem(id: id, candidate: candidate, app: app, icon: icon, axWindow: axWindow)
    }
    var appName: String { app.localizedName ?? "" }
}

/// 창 목록 수집. 다른 앱에 동기 접근성 호출을 하므로(앱당 최대 0.2초) 메인 스레드 밖에서 부른다.
enum WindowEnumerator {
    /// - Parameter trusted: 손쉬운 사용 권한 여부 (메인에서 확인해 넘긴다).
    static func items(trusted: Bool) -> [SwitcherItem] {
        let myPID = ProcessInfo.processInfo.processIdentifier
        let apps = NSWorkspace.shared.runningApplications.filter {
            $0.activationPolicy == .regular && $0.processIdentifier != myPID && !$0.isTerminated
        }
        // 맨 앞 앱이 먼저 오도록.
        let front = NSWorkspace.shared.frontmostApplication?.processIdentifier
        let ordered = apps.sorted { ($0.processIdentifier == front ? 0 : 1) < ($1.processIdentifier == front ? 0 : 1) }
        let appsByPID = Dictionary(uniqueKeysWithValues: ordered.map { ($0.processIdentifier, $0) })

        var axElements: [CGWindowID: AXUIElement] = [:]
        var axRecords: [CGWindowID: AXWindowRecord] = [:]
        if trusted {
            for app in ordered {
                for (wid, element, record) in axWindows(pid: app.processIdentifier) {
                    axElements[wid] = element
                    axRecords[wid] = record
                }
            }
        }

        let candidates = SwitcherItemBuilder.build(
            cgWindows: cgWindows(),
            axWindows: axRecords,
            regularApps: ordered.map(\.processIdentifier),
            appNames: appsByPID.mapValues { $0.localizedName ?? "" },
            axTrusted: trusted,
            isInUserSpace: SpaceInfo.isInUserSpace
        )

        return candidates.compactMap { c in
            guard let app = appsByPID[c.pid] else { return nil }
            let icon = app.icon ?? NSWorkspace.shared.icon(for: .application)
            return SwitcherItem(id: c.windowID.map { "w\($0)" } ?? "a\(c.pid)", candidate: c, app: app,
                                icon: icon, axWindow: c.windowID.flatMap { axElements[$0] })
        }
    }

    static func cgWindows() -> [CGWindowRecord] {
        let options: CGWindowListOption = [.optionAll, .excludeDesktopElements]
        guard let list = CGWindowListCopyWindowInfo(options, kCGNullWindowID) as? [[String: Any]] else { return [] }
        return list.compactMap { info in
            guard let id = info[kCGWindowNumber as String] as? CGWindowID,
                  let pid = info[kCGWindowOwnerPID as String] as? pid_t,
                  let boundsDict = info[kCGWindowBounds as String] as? NSDictionary,
                  let bounds = CGRect(dictionaryRepresentation: boundsDict) else { return nil }
            return CGWindowRecord(
                id: id, pid: pid,
                layer: info[kCGWindowLayer as String] as? Int ?? 0,
                bounds: bounds,
                isOnScreen: info[kCGWindowIsOnscreen as String] as? Bool ?? false,
                title: info[kCGWindowName as String] as? String,
                alpha: info[kCGWindowAlpha as String] as? Double ?? 1)
        }
    }

    static func axWindows(pid: pid_t) -> [(CGWindowID, AXUIElement, AXWindowRecord)] {
        let app = AXUIElementCreateApplication(pid)
        AXUIElementSetMessagingTimeout(app, 0.2) // 응답 없는 앱 때문에 스위처가 멈추지 않도록.
        var value: CFTypeRef?
        guard AXUIElementCopyAttributeValue(app, kAXWindowsAttribute as CFString, &value) == .success,
              let windows = value as? [AXUIElement] else { return [] }
        return windows.compactMap { window in
            guard let wid = AXWindow.windowID(of: window) else { return nil }
            let subrole = attribute(window, kAXSubroleAttribute) as? String
            let record = AXWindowRecord(
                title: attribute(window, kAXTitleAttribute) as? String ?? "",
                isMinimized: attribute(window, kAXMinimizedAttribute) as? Bool ?? false,
                isStandard: subrole == nil || subrole == kAXStandardWindowSubrole || subrole == kAXDialogSubrole)
            return (wid, window, record)
        }
    }

    static func axWindow(pid: pid_t, windowID: CGWindowID) -> AXUIElement? {
        axWindows(pid: pid).first { $0.0 == windowID }?.1
    }

    private static func attribute(_ element: AXUIElement, _ name: String) -> CFTypeRef? {
        var value: CFTypeRef?
        return AXUIElementCopyAttributeValue(element, name as CFString, &value) == .success ? value : nil
    }
}

/// 창이 어느 Space 에 속하는지 (SkyLight 비공개 API, 없으면 보수적으로 판단).
enum SpaceInfo {
    private typealias MainConnectionFn = @convention(c) () -> Int32
    private typealias CopySpacesFn = @convention(c) (Int32, Int32, CFArray) -> Unmanaged<CFArray>?

    private static let handle = dlopen(nil, RTLD_NOW)
    private static let mainConnection: MainConnectionFn? = symbol("CGSMainConnectionID")
    private static let copySpaces: CopySpacesFn? = symbol("CGSCopySpacesForWindows")

    private static func symbol<T>(_ name: String) -> T? {
        guard let ptr = dlsym(handle, name) else { return nil }
        return unsafeBitCast(ptr, to: T.self)
    }

    static var isAvailable: Bool { mainConnection != nil && copySpaces != nil }

    /// 화면 밖 창이 사용자 Space 에 속하면 true (= 다른 Space 의 실제 창).
    /// API 를 못 찾으면 false — 숨은 보조 창을 잘못 보여 주는 것보다 빠뜨리는 편이 낫다.
    static func isInUserSpace(_ windowID: CGWindowID) -> Bool {
        guard let mainConnection, let copySpaces else { return false }
        let allSpacesMask: Int32 = 0x7
        guard let spaces = copySpaces(mainConnection(), allSpacesMask, [windowID] as CFArray)?.takeRetainedValue() as? [Any] else {
            return false
        }
        return !spaces.isEmpty
    }
}
