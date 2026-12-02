import AppKit
import Carbon
import CoreGraphics
import IsletCore

/// 입력 중 약어를 알아보고 확장 문장으로 바꾼다.
///
/// - 입력 모니터링: 키 입력을 듣기만 하는 이벤트 탭(listenOnly)으로 최근 친 키를 물리 키 기준(US 배열)으로 모은다.
/// - 손쉬운 사용: 약어를 지우는 ⌫ 와 붙여넣기 ⌘V 키 입력을 보낸다.
/// - 한글 입력 중: 화면에는 두벌식으로 조합된 글자가 있으므로, 먼저 영문 입력기로 잠깐 바꿔 조합을 끝내고
///   조합된 글자 수(HangulTwoSet)만큼 지운 뒤 붙여넣고 원래 입력기로 돌아간다.
/// - 암호 입력 칸(보안 입력)과 제외한 앱에서는 동작하지 않는다. 붙여넣은 뒤 클립보드는 원래대로 돌린다.
@MainActor
final class SnippetEngine {
    private let store: SnippetStore
    private var tap: CFMachPort?
    private var source: CFRunLoopSource?
    private var buffer = SnippetKeyBuffer()
    private var observers: [NSObjectProtocol] = []
    private var busy = false
    /// 우리가 보낸 키 입력 표시 (탭에서 다시 읽지 않게).
    nonisolated static let marker: Int64 = 0x1515_7E7
    /// 마지막으로 바꾼 약어 (테스트·로그).
    private(set) var lastExpanded: String?

    init(store: SnippetStore) {
        self.store = store
    }

    var isRunning: Bool { tap != nil }

    func start() {
        guard tap == nil else { return }
        let mask = (1 << CGEventType.keyDown.rawValue) | (1 << CGEventType.leftMouseDown.rawValue) | (1 << CGEventType.rightMouseDown.rawValue)
        let refcon = Unmanaged.passUnretained(self).toOpaque()
        guard let tap = CGEvent.tapCreate(tap: .cgSessionEventTap, place: .tailAppendEventTap, options: .listenOnly,
                                          eventsOfInterest: CGEventMask(mask), callback: { _, type, event, refcon in
            guard let refcon else { return Unmanaged.passUnretained(event) }
            let engine = Unmanaged<SnippetEngine>.fromOpaque(refcon).takeUnretainedValue()
            if type == .tapDisabledByTimeout || type == .tapDisabledByUserInput {
                MainActor.assumeIsolated { engine.reenable() }
                return Unmanaged.passUnretained(event)
            }
            guard event.getIntegerValueField(.eventSourceUserData) != SnippetEngine.marker else { return Unmanaged.passUnretained(event) }
            let keyCode = UInt16(event.getIntegerValueField(.keyboardEventKeycode))
            let flags = event.flags
            MainActor.assumeIsolated { engine.handle(type: type, keyCode: keyCode, flags: flags) }
            return Unmanaged.passUnretained(event)
        }, userInfo: refcon) else {
            IsletLog.snippets.error("이벤트 탭을 만들지 못함 (입력 모니터링 권한 확인)")
            return
        }
        let source = CFMachPortCreateRunLoopSource(nil, tap, 0)
        CFRunLoopAddSource(CFRunLoopGetMain(), source, .commonModes)
        CGEvent.tapEnable(tap: tap, enable: true)
        self.tap = tap
        self.source = source
        observers.append(NSWorkspace.shared.notificationCenter.addObserver(forName: NSWorkspace.didActivateApplicationNotification,
                                                                           object: nil, queue: .main) { [weak self] _ in
            MainActor.assumeIsolated { self?.buffer.reset() }
        })
        IsletLog.snippets.info("시작")
    }

    func stop() {
        if let tap { CGEvent.tapEnable(tap: tap, enable: false) }
        if let source { CFRunLoopRemoveSource(CFRunLoopGetMain(), source, .commonModes) }
        tap = nil
        source = nil
        observers.forEach(NSWorkspace.shared.notificationCenter.removeObserver)
        observers.removeAll()
        buffer.reset()
    }

    private func reenable() {
        if let tap { CGEvent.tapEnable(tap: tap, enable: true) }
    }

    private func handle(type: CGEventType, keyCode: UInt16, flags: CGEventFlags) {
        guard type == .keyDown else { buffer.reset(); return }
        guard !busy else { return }
        if flags.contains(.maskCommand) || flags.contains(.maskControl) || flags.contains(.maskAlternate) { buffer.reset(); return }
        if keyCode == SnippetKeyMap.deleteKey { buffer.deleteLast(); return }
        if SnippetKeyMap.resetKeys.contains(keyCode) { buffer.reset(); return }
        guard let c = SnippetKeyMap.character(keyCode: keyCode, shift: flags.contains(.maskShift)) else {
            if keyCode == SnippetKeyMap.space { buffer.append(" ") } else { buffer.reset() }
            return
        }
        buffer.append(c)
        let active = store.active
        guard let abbr = buffer.match(Array(active.keys)), let snippet = active[abbr] else { return }
        buffer.reset()
        guard !IsSecureEventInputEnabled() else { return }
        if let bid = NSWorkspace.shared.frontmostApplication?.bundleIdentifier, store.values.excludedApps.contains(bid) { return }
        busy = true
        // 마지막 키가 앱에 먼저 들어가도록 조금 뒤에 바꾼다.
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.05) { [weak self] in
            self?.replace(abbreviation: abbr, with: snippet)
        }
    }

    // MARK: 바꾸기

    private func replace(abbreviation: String, with snippet: Snippet) {
        let original = Self.currentInputSource()
        let korean = original.map(Self.isKorean) ?? false
        let count = korean ? HangulTwoSet.visibleLength(of: abbreviation) : abbreviation.count
        if korean, let ascii = TISCopyCurrentASCIICapableKeyboardInputSource()?.takeRetainedValue() {
            // 조합 중인 글자를 끝내기 위해 영문 입력기로 잠깐 바꾼다.
            TISSelectInputSource(ascii)
        }
        let text = SnippetTemplate.expand(snippet.expansion, clipboard: NSPasteboard.general.string(forType: .string))
        DispatchQueue.main.asyncAfter(deadline: .now() + (korean ? 0.08 : 0.0)) { [weak self] in
            Self.post(key: 51, count: count)
            let saved = Self.savePasteboard()
            let pb = NSPasteboard.general
            pb.clearContents()
            pb.setString(text, forType: .string)
            // 클립보드 기록에 남지 않도록 '잠깐 쓰는 내용' 표시.
            pb.setData(Data(), forType: NSPasteboard.PasteboardType("org.nspasteboard.TransientType"))
            let ourChange = pb.changeCount
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.03) {
                Self.post(key: 9, count: 1, flags: .maskCommand)
                DispatchQueue.main.asyncAfter(deadline: .now() + 0.35) {
                    // 그사이 사용자가(또는 다른 앱이) 새로 복사했으면 덮어쓰지 않는다.
                    if NSPasteboard.general.changeCount == ourChange { Self.restorePasteboard(saved) }
                    if korean, let original { TISSelectInputSource(original) }
                    self?.lastExpanded = snippet.abbreviation
                    self?.busy = false
                    IsletLog.snippets.debug("\(snippet.abbreviation, privacy: .private) → \(text.count)자 (지움 \(count), 한글 \(korean))")
                }
            }
        }
    }

    private static func post(key: CGKeyCode, count: Int, flags: CGEventFlags = []) {
        guard count > 0, let source = CGEventSource(stateID: .privateState) else { return }
        source.userData = marker
        for _ in 0..<count {
            let down = CGEvent(keyboardEventSource: source, virtualKey: key, keyDown: true)
            down?.flags = flags
            down?.post(tap: .cgSessionEventTap)
            let up = CGEvent(keyboardEventSource: source, virtualKey: key, keyDown: false)
            up?.flags = flags
            up?.post(tap: .cgSessionEventTap)
        }
    }

    private static func savePasteboard() -> [[NSPasteboard.PasteboardType: Data]] {
        (NSPasteboard.general.pasteboardItems ?? []).map { item in
            Dictionary(uniqueKeysWithValues: item.types.compactMap { type in item.data(forType: type).map { (type, $0) } })
        }
    }

    private static func restorePasteboard(_ items: [[NSPasteboard.PasteboardType: Data]]) {
        let pb = NSPasteboard.general
        pb.clearContents()
        let restored = items.map { dict -> NSPasteboardItem in
            let item = NSPasteboardItem()
            for (type, data) in dict { item.setData(data, forType: type) }
            return item
        }
        if !restored.isEmpty { pb.writeObjects(restored) }
    }

    private static func currentInputSource() -> TISInputSource? {
        TISCopyCurrentKeyboardInputSource()?.takeRetainedValue()
    }

    static func isKorean(_ source: TISInputSource) -> Bool {
        guard let raw = TISGetInputSourceProperty(source, kTISPropertyInputSourceID) else { return false }
        let id = Unmanaged<CFString>.fromOpaque(raw).takeUnretainedValue() as String
        return id.localizedCaseInsensitiveContains("korean") || id.localizedCaseInsensitiveContains("hangul")
    }
}
