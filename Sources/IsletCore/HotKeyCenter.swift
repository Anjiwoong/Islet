import AppKit
import Carbon.HIToolbox

/// Carbon `RegisterEventHotKey` 기반 전역 단축키 관리자.
/// 손쉬운 사용(Accessibility) 권한 없이도 동작한다.
@MainActor
public final class HotKeyCenter {
    public static let shared = HotKeyCenter()

    public enum RegistrationError: Error, Equatable {
        /// 다른 앱(또는 시스템)이 이미 같은 단축키를 사용 중.
        case alreadyTaken
        case failed(OSStatus)
    }

    public typealias Token = UInt32

    private struct Entry {
        let combo: KeyCombo
        /// 이 단축키를 쓰는 기능 이름 (겹칠 때 알려 주기용).
        let owner: String?
        let handler: () -> Void
        let allowsRepeat: Bool
        var ref: EventHotKeyRef?
    }

    private static let signature: OSType = 0x4953_4C54 // 'ISLT'
    private var entries: [Token: Entry] = [:]
    private var nextID: Token = 1
    private var eventHandler: EventHandlerRef?
    private var pressGate = HotKeyPressGate()
    /// true 이면 등록된 단축키를 모두 잠시 해제한다 (단축키 녹화 중 사용).
    public private(set) var isPaused = false

    private init() {}

    /// 단축키 등록. 반환된 토큰으로 해제한다.
    @discardableResult
    public func register(_ combo: KeyCombo, owner: String? = nil, allowsRepeat: Bool = true, handler: @escaping () -> Void) -> Result<Token, RegistrationError> {
        installEventHandlerIfNeeded()
        let id = nextID
        nextID += 1
        var entry = Entry(combo: combo, owner: owner, handler: handler, allowsRepeat: allowsRepeat, ref: nil)
        if !isPaused {
            switch registerCarbon(combo, id: id) {
            case .success(let ref): entry.ref = ref
            case .failure(let error): return .failure(error)
            }
        }
        entries[id] = entry
        return .success(id)
    }

    public func unregister(_ token: Token) {
        pressGate.release(token)
        guard let entry = entries.removeValue(forKey: token) else { return }
        if let ref = entry.ref { UnregisterEventHotKey(ref) }
    }

    /// 이 조합을 이미 쓰는 Islet 기능 이름들 (이름 없이 등록한 것은 "Islet 의 다른 기능").
    public func owners(of combo: KeyCombo) -> [String] {
        entries.values.filter { $0.combo == combo }.map { $0.owner ?? "Islet 의 다른 기능" }
    }

    public func unregisterAll() {
        for token in Array(entries.keys) { unregister(token) }
    }

    /// 단축키 녹화 중에는 기존 단축키가 가로채지 않도록 잠시 해제한다.
    public func setPaused(_ paused: Bool) {
        guard paused != isPaused else { return }
        isPaused = paused
        pressGate = HotKeyPressGate()
        for (id, var entry) in entries {
            if paused {
                if let ref = entry.ref { UnregisterEventHotKey(ref) }
                entry.ref = nil
            } else if case .success(let ref) = registerCarbon(entry.combo, id: id) {
                entry.ref = ref
            }
            entries[id] = entry
        }
    }

    // MARK: - Carbon

    private func registerCarbon(_ combo: KeyCombo, id: Token) -> Result<EventHotKeyRef, RegistrationError> {
        var ref: EventHotKeyRef?
        let hotKeyID = EventHotKeyID(signature: Self.signature, id: id)
        let status = RegisterEventHotKey(combo.keyCode, combo.carbonModifiers, hotKeyID,
                                         GetEventDispatcherTarget(), 0, &ref)
        if status == noErr, let ref { return .success(ref) }
        if status == eventHotKeyExistsErr { return .failure(.alreadyTaken) }
        return .failure(.failed(status))
    }

    private func installEventHandlerIfNeeded() {
        guard eventHandler == nil else { return }
        var specs = [EventTypeSpec(eventClass: OSType(kEventClassKeyboard), eventKind: UInt32(kEventHotKeyPressed)),
                     EventTypeSpec(eventClass: OSType(kEventClassKeyboard), eventKind: UInt32(kEventHotKeyReleased))]
        InstallEventHandler(GetEventDispatcherTarget(), { _, event, _ -> OSStatus in
            guard let event else { return OSStatus(eventNotHandledErr) }
            var hotKeyID = EventHotKeyID()
            let status = GetEventParameter(event, EventParamName(kEventParamDirectObject),
                                           EventParamType(typeEventHotKeyID), nil,
                                           MemoryLayout<EventHotKeyID>.size, nil, &hotKeyID)
            guard status == noErr, hotKeyID.signature == HotKeyCenter.signature else {
                return OSStatus(eventNotHandledErr)
            }
            let id = hotKeyID.id
            // Carbon 이벤트는 메인 스레드에서 전달된다.
            MainActor.assumeIsolated {
                let center = HotKeyCenter.shared
                let pressed = GetEventKind(event) == UInt32(kEventHotKeyPressed)
                if center.pressGate.shouldDeliver(id, pressed: pressed, allowsRepeat: center.entries[id]?.allowsRepeat ?? true) {
                    center.entries[id]?.handler()
                }
            }
            return noErr
        }, specs.count, &specs, nil, &eventHandler)
    }
}

/// Distinguishes physical presses from Carbon hot-key repeats without timing heuristics.
struct HotKeyPressGate {
    private var held: Set<UInt32> = []
    mutating func shouldDeliver(_ id: UInt32, pressed: Bool, allowsRepeat: Bool) -> Bool {
        guard pressed else { release(id); return false }
        let first = held.insert(id).inserted
        return first || allowsRepeat
    }
    mutating func release(_ id: UInt32) { held.remove(id) }
}
