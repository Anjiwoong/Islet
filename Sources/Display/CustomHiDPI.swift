import AppKit
import CoreGraphics
import VirtualDisplayBridge

public struct HiDPIRequest: Equatable, Codable, Sendable {
    public var width: Int
    public var height: Int
    public var refreshRate: Double
    public init(width: Int = 1920, height: Int = 1080, refreshRate: Double = 144) {
        self.width = width; self.height = height; self.refreshRate = refreshRate
    }
    public var isValid: Bool {
        (640...3840).contains(width) && (480...2160).contains(height) &&
        refreshRate.isFinite && (24...144).contains(refreshRate)
    }
    public func matches(_ mode: DisplayMode) -> Bool {
        isValid && mode.width == width && mode.height == height && mode.pixelWidth == width * 2 && mode.pixelHeight == height * 2
    }
    public func directMode(in modes: [DisplayMode]) -> DisplayMode? {
        modes.filter { matches($0) && $0.isUsableForDesktopGUI && $0.refreshRate <= refreshRate + 0.01 }
            .max { $0.refreshRate < $1.refreshRate }
    }
}

@MainActor
protocol HiDPIBackend: AnyObject {
    var availability: String? { get }
    func begin(_ request: HiDPIRequest, display: CGDirectDisplayID) async throws -> HiDPIResult
    func restore() -> Bool
    func isConnected() -> Bool
}

struct HiDPIResult {
    var summary: String
    var mode: DisplayMode
}

enum HiDPIError: LocalizedError {
    case unavailable(String)
    var errorDescription: String? { if case .unavailable(let text) = self { return text }; return nil }
}

/// One reversible transaction at a time. Cancellation invalidates async continuations;
/// the backend is retained until rollback succeeds, allowing a manual retry.
@MainActor
public final class CustomHiDPIController: ObservableObject {
    @Published public private(set) var activeDisplay: CGDirectDisplayID?
    @Published public private(set) var pending: PendingModeChange?
    @Published public private(set) var isWorking = false
    @Published public private(set) var status: String?
    @Published public var reapplyOnLaunch = false
    public var onPendingChange: ((PendingModeChange?) -> Void)?
    private let backend: HiDPIBackend
    private var task: Task<Void, Never>?
    private var timer: Timer?
    private var generation = UUID()
    private let defaults: UserDefaults?
    private let confirmTimeout: TimeInterval
    private var currentRequest: HiDPIRequest?
    private var targetUUID: String?
    private struct Profile: Codable { var uuid: String; var request: HiDPIRequest }
    public var availability: String? { backend.availability }

    public convenience init() { self.init(backend: CGHiDPIBackend(), defaults: .standard) }
    init(backend: HiDPIBackend, defaults: UserDefaults? = nil, confirmTimeout: TimeInterval = 15) {
        self.backend = backend; self.defaults = defaults; self.confirmTimeout = confirmTimeout
    }

    private func uuid(_ id: CGDirectDisplayID) -> String? {
        CGDisplayCreateUUIDFromDisplayID(id).map { CFUUIDCreateString(nil, $0.takeRetainedValue()) as String }
    }
    func resumeOnce(displays: [DisplayInfo]) {
        guard let data = defaults?.data(forKey: "display.customHiDPI.v1"),
              let profile = try? JSONDecoder().decode(Profile.self, from: data),
              let target = displays.first(where: { !$0.isBuiltin && uuid($0.id) == profile.uuid }) else { return }
        // Consume first so a crash/failure cannot create an automatic retry loop.
        defaults?.removeObject(forKey: "display.customHiDPI.v1")
        reapplyOnLaunch = true
        apply(profile.request, to: target)
    }

    public func apply(_ request: HiDPIRequest, to display: DisplayInfo) {
        guard request.isValid, !display.isBuiltin, activeDisplay == nil else {
            status = "외장 화면에서 유효한 크기·주사율을 입력하고 기존 커스텀 모드를 먼저 복원하세요."
            return
        }
        guard let previous = display.current else { status = "현재 모드를 읽지 못했습니다."; return }
        generation = UUID()
        currentRequest = request
        targetUUID = uuid(display.id)
        let token = generation
        activeDisplay = display.id
        isWorking = true
        status = "목표 모드를 준비하고 있습니다…"
        task = Task { [weak self] in
            guard let self else { return }
            do {
                let result = try await backend.begin(request, display: display.id)
                guard token == generation, !Task.isCancelled else { return }
                isWorking = false
                status = result.summary
                let change = PendingModeChange(displayID: display.id, displayName: display.name,
                                               previous: previous, applied: result.mode, deadline: Date().addingTimeInterval(confirmTimeout))
                pending = change
                onPendingChange?(change)
                let timer = Timer(timeInterval: confirmTimeout, repeats: false) { [weak self] _ in
                    MainActor.assumeIsolated { self?.restore() }
                }
                RunLoop.main.add(timer, forMode: .common)
                self.timer = timer
            } catch {
                guard token == generation else { return }
                restore()
                status = "\(error.localizedDescription)\n\(status ?? "")"
            }
        }
    }

    public func keep() {
        guard pending != nil else { return }
        timer?.invalidate(); timer = nil
        pending = nil; onPendingChange?(nil)
        if reapplyOnLaunch, let uuid = targetUUID, let request = currentRequest,
           let data = try? JSONEncoder().encode(Profile(uuid: uuid, request: request)) {
            defaults?.set(data, forKey: "display.customHiDPI.v1")
        }
        status = (status ?? "") + "\n앱 실행 중 유지됩니다. 종료·잠자기·분리 시 복원합니다."
    }

    public func restore(clearSaved: Bool = true) {
        if clearSaved { defaults?.removeObject(forKey: "display.customHiDPI.v1") }
        guard activeDisplay != nil else { return }
        generation = UUID()
        task?.cancel(); task = nil
        timer?.invalidate(); timer = nil
        pending = nil; onPendingChange?(nil)
        isWorking = false
        if backend.restore() {
            activeDisplay = nil
            status = "원래 디스플레이 구성을 복원했습니다."
        } else {
            status = "구성 복원이 완료되지 않았습니다. 원래대로 버튼으로 다시 시도하세요. 로그아웃하면 임시 구성이 해제됩니다."
        }
    }

    func checkConnection() {
        if activeDisplay != nil, !isWorking, !backend.isConnected() { restore() }
    }
}

@MainActor
final class CGHiDPIBackend: HiDPIBackend {
    struct Snapshot {
        let id: CGDirectDisplayID
        let mode: CGDisplayMode
        let origin: CGPoint
        let uuid: String
    }
    private var saved: Snapshot?
    private var virtual: IsletVirtualDisplay?
    private var builtinModes: [CGDirectDisplayID: DisplayMode.Key] = [:]
    private var builtinOrigins: [CGDirectDisplayID: CGPoint] = [:]
    private var originalMain: CGDirectDisplayID = 0
    private var lastFailure = ""
    private var usesSession = false
    private let modesBackend = CGDisplayBackend()
    var availability: String? {
        IsletVirtualDisplay.isAvailable() ? nil : "이 macOS에서는 비공개 가상 화면 API가 호환되지 않습니다. 제공된 직접 모드만 사용할 수 있습니다."
    }
    private func uuid(_ id: CGDirectDisplayID) -> String {
        CGDisplayCreateUUIDFromDisplayID(id).map { CFUUIDCreateString(nil, $0.takeRetainedValue()) as String } ?? ""
    }
    private func online() -> [CGDirectDisplayID] {
        var count: UInt32 = 0
        guard CGGetOnlineDisplayList(0, nil, &count) == .success else { return [] }
        var ids = [CGDirectDisplayID](repeating: 0, count: Int(count))
        guard CGGetOnlineDisplayList(count, &ids, &count) == .success else { return [] }
        return Array(ids.prefix(Int(count)))
    }
    private func fail(_ message: String) -> HiDPIError { .unavailable(message) }
    private func validTarget(_ id: CGDirectDisplayID) -> Bool {
        guard let saved else { return false }
        return online().contains(id) && CGDisplayIsBuiltin(id) == 0 && uuid(id) == saved.uuid
    }
    func isConnected() -> Bool {
        guard let saved, validTarget(saved.id) else { return false }
        do { try protectBuiltin() } catch { return false }
        if let virtual { return online().contains(virtual.displayID) && CGDisplayMirrorsDisplay(saved.id) == virtual.displayID }
        return true
    }
    private func configure(_ body: (CGDisplayConfigRef) -> Bool) -> Bool {
        var config: CGDisplayConfigRef?
        guard check(CGBeginDisplayConfiguration(&config), "구성 시작"), let config else { return false }
        guard body(config) else { CGCancelDisplayConfiguration(config); return false }
        return check(CGCompleteDisplayConfiguration(config, usesSession ? .forSession : .forAppOnly),
                     usesSession ? "로그인 세션 구성 완료" : "앱 전용 구성 완료")
    }
    private func check(_ error: CGError, _ stage: String) -> Bool {
        if error != .success { lastFailure = "\(stage): CoreGraphics 오류 \(error.rawValue)" }
        return error == .success
    }
    func begin(_ request: HiDPIRequest, display id: CGDirectDisplayID) async throws -> HiDPIResult {
        guard saved == nil, request.isValid, online().contains(id), CGDisplayIsBuiltin(id) == 0,
              let original = CGDisplayCopyDisplayMode(id) else { throw fail("외장 화면을 확인하지 못했습니다.") }
        usesSession = false
        lastFailure = ""
        guard online().filter({ CGDisplayIsBuiltin($0) == 0 }).count == 1 else {
            throw fail("배치 보호를 위해 외장 화면이 한 대인 구성에서만 커스텀 HiDPI를 시험할 수 있습니다.")
        }
        // Existing mirror groups are not modified, including a built-in mirror source.
        guard online().allSatisfy({ CGDisplayMirrorsDisplay($0) == kCGNullDirectDisplay }) else {
            throw fail("기존 미러링을 먼저 해제하세요. 내장 화면과 기존 미러 그룹은 변경하지 않습니다.")
        }
        saved = Snapshot(id: id, mode: original, origin: CGDisplayBounds(id).origin, uuid: uuid(id))
        builtinModes = Dictionary(uniqueKeysWithValues: online().filter { CGDisplayIsBuiltin($0) != 0 }.compactMap { id in
            CGDisplayCopyDisplayMode(id).map { (id, CGDisplayBackend.value($0).key) }
        })
        builtinOrigins = Dictionary(uniqueKeysWithValues: builtinModes.keys.map { ($0, CGDisplayBounds($0).origin) })
        originalMain = CGMainDisplayID()
        let direct = request.directMode(in: modesBackend.modes(for: id))
        if let direct {
            guard let target = cgModes(id).first(where: { CGDisplayBackend.value($0).key == direct.key }),
                  configure({ CGConfigureDisplayWithDisplayMode($0, id, target, nil) == .success }),
                  let actual = CGDisplayCopyDisplayMode(id), request.matches(CGDisplayBackend.value(actual)) else {
                throw fail("직접 HiDPI 모드 적용 검증에 실패했습니다.")
            }
            try protectBuiltin()
            return HiDPIResult(summary: "직접 모드 · 논리 \(direct.resolutionText) · 렌더 \(direct.pixelWidth) × \(direct.pixelHeight) · \(direct.refreshText ?? "주사율 미상")", mode: direct)
        }
        guard availability == nil else { throw fail(availability!) }
        // Try the requested source rate first, then lower standard rates.
        // The physical output keeps its original timing where macOS permits it.
        let rates = [request.refreshRate] + [120.0, 100, 60].filter { $0 < request.refreshRate }
        for rate in rates {
            try Task.checkCancellation()
            guard validTarget(id) else { throw fail("대상 화면이 분리되었습니다.") }
            virtual = IsletVirtualDisplay(logicalWidth: UInt(request.width), height: UInt(request.height), refreshRate: rate)
            guard let source = virtual?.displayID else { continue }
            var target: CGDisplayMode?
            for _ in 0..<20 {
                try await Task.sleep(for: .milliseconds(100))
                guard validTarget(id) else { throw fail("대상 화면이 분리되었습니다.") }
                target = online().contains(source) ? cgModes(source).first { request.matches(CGDisplayBackend.value($0)) } : nil
                if target != nil { break }
            }
            guard let target else { virtual = nil; continue }
            let alreadyTarget = CGDisplayCopyDisplayMode(source).map { request.matches(CGDisplayBackend.value($0)) } ?? false
            guard alreadyTarget || configure({ check(CGConfigureDisplayWithDisplayMode($0, source, target, nil), "가상 모드") }) else {
                virtual = nil; continue
            }
            // Keep mode, mirror membership and origin changes in separate transactions:
            // some window servers reject a combined request with invalidOperation.
            var mirrored = configure({ check(CGConfigureDisplayMirrorOfDisplay($0, id, source), "외장 미러링") })
            if !mirrored {
                // Compatibility fallback only; never write the permanent configuration.
                usesSession = true
                mirrored = configure({ check(CGConfigureDisplayMirrorOfDisplay($0, id, source), "외장 미러링") })
            }
            guard mirrored else {
                virtual = nil; continue
            }
            guard let saved, configure({
                check(CGConfigureDisplayOrigin($0, source, Int32(saved.origin.x), Int32(saved.origin.y)), "가상 위치")
            }) else { throw fail("미러링 화면의 원래 배치를 복원하지 못했습니다. \(lastFailure)") }
            try await Task.sleep(for: .milliseconds(500))
            guard let actual = CGDisplayCopyDisplayMode(source), request.matches(CGDisplayBackend.value(actual)),
                  CGDisplayMirrorsDisplay(id) == source else { throw fail("가상 화면의 2× 렌더링 또는 외장 미러링 검증에 실패했습니다.") }
            try protectBuiltin()
            let output = CGDisplayCopyDisplayMode(id).map { CGDisplayBackend.value($0).refreshText ?? "미상" } ?? "미상"
            let scope = usesSession ? "로그인 세션 임시 구성 · 강제 종료 후 문제 시 로그아웃으로 복구" : "앱 전용 임시 구성"
            return HiDPIResult(summary: "가상 화면 → 외장 축소 미러링 · 논리 \(request.width) × \(request.height) · 렌더 \(request.width * 2) × \(request.height * 2)\n소스 보고 \(CGDisplayBackend.value(actual).refreshText ?? "미상") · 물리 화면 CG 보고 \(output) · 실제 전달 fps 미측정\n\(scope)", mode: CGDisplayBackend.value(actual))
        }
        throw fail("요청한 가상 HiDPI 구성을 적용하지 못했습니다. \(lastFailure) 이 OS·연결에서 지원되지 않을 수 있습니다.")
    }
    private func cgModes(_ id: CGDirectDisplayID) -> [CGDisplayMode] {
        CGDisplayCopyAllDisplayModes(id, [kCGDisplayShowDuplicateLowResolutionModes: true] as CFDictionary) as? [CGDisplayMode] ?? []
    }
    private func protectBuiltin() throws {
        guard CGMainDisplayID() == originalMain else { throw fail("주 화면이 변경되어 커스텀 적용을 취소합니다.") }
        for (id, key) in builtinModes {
            guard let actual = CGDisplayCopyDisplayMode(id), CGDisplayBackend.value(actual).key == key,
                  CGDisplayBounds(id).origin == builtinOrigins[id],
                  CGDisplayMirrorsDisplay(id) == kCGNullDirectDisplay else {
                throw fail("내장 화면 보호 검사에 실패하여 변경을 취소합니다.")
            }
        }
    }
    func restore() -> Bool {
        guard let saved else { virtual = nil; return true }
        // A disconnected display, or reused ID, must never receive stale settings.
        guard validTarget(saved.id) else { virtual = nil; self.saved = nil; return true }
        if CGDisplayMirrorsDisplay(saved.id) == kCGNullDirectDisplay,
           let current = CGDisplayCopyDisplayMode(saved.id),
           CGDisplayBackend.value(current).key == CGDisplayBackend.value(saved.mode).key,
           CGDisplayBounds(saved.id).origin == saved.origin {
            virtual = nil; self.saved = nil; return true
        }
        let result = configure { config in
            (CGDisplayMirrorsDisplay(saved.id) == kCGNullDirectDisplay ||
             check(CGConfigureDisplayMirrorOfDisplay(config, saved.id, kCGNullDirectDisplay), "미러링 해제")) &&
            CGConfigureDisplayWithDisplayMode(config, saved.id, saved.mode, nil) == .success &&
            CGConfigureDisplayOrigin(config, saved.id, Int32(saved.origin.x), Int32(saved.origin.y)) == .success
        }
        if result { virtual = nil; self.saved = nil }
        return result
    }
}
