import AppKit
import Carbon.HIToolbox
import Foundation
import IsletCore

/// 클립보드 기록 설정. 변경 즉시 저장된다.
@MainActor
public final class ClipboardSettings: ObservableObject {
    public struct Values: Codable, Equatable, Sendable {
        /// 기본 꺼짐: 첫 실행 안내나 설정에서 직접 켠다.
        public var enabled = false
        /// 최근 몇 개까지 (고정 항목 제외).
        public var limit = 100
        /// 며칠 지난 기록을 지울지 (고정 항목 제외). 0 = 기간 제한 없음.
        public var retentionDays = ClipboardSettings.defaultRetentionDays
        /// 비밀번호·키처럼 보이는 글은 기록하지 않기.
        public var skipSecrets = true
        public var recordImages = true
        /// 서식 있는 글(굵게·표·링크 등)을 서식째 기록. 끄면 일반 글만.
        public var recordRichText = true
        public var hotKey: KeyCombo? = ClipboardSettings.defaultHotKey
        /// 기록하지 않을 앱 (번들 ID).
        public var excludedApps: [String] = ClipboardPrivacy.defaultExcludedApps

        public init() {}

        public init(from decoder: Decoder) throws {
            let c = try decoder.container(keyedBy: CodingKeys.self)
            let d = Values()
            // 1.1.0 까지 저장된 설정(retentionDays 없음)은 그때 기본값(켜짐·기간 제한 없음)으로 읽는다:
            // 이미 쓰던 사람의 기록과 동작을 그대로 두기 위해서.
            let legacy = !c.contains(.retentionDays)
            enabled = try c.decodeIfPresent(Bool.self, forKey: .enabled) ?? (legacy ? true : d.enabled)
            limit = try c.decodeIfPresent(Int.self, forKey: .limit) ?? d.limit
            retentionDays = try c.decodeIfPresent(Int.self, forKey: .retentionDays) ?? (legacy ? 0 : d.retentionDays)
            skipSecrets = try c.decodeIfPresent(Bool.self, forKey: .skipSecrets) ?? d.skipSecrets
            recordImages = try c.decodeIfPresent(Bool.self, forKey: .recordImages) ?? d.recordImages
            recordRichText = try c.decodeIfPresent(Bool.self, forKey: .recordRichText) ?? d.recordRichText
            hotKey = c.contains(.hotKey) ? try c.decodeIfPresent(KeyCombo.self, forKey: .hotKey) : d.hotKey
            excludedApps = try c.decodeIfPresent([String].self, forKey: .excludedApps) ?? d.excludedApps
        }

        /// 기간 제한 (초). nil = 없음.
        public var maxAge: TimeInterval? { retentionDays > 0 ? TimeInterval(retentionDays) * 86_400 : nil }
    }

    /// 기본 단축키 ⌃⌘V. 예전 기본값 ⇧⌘V 는 여러 앱의 '서식 없이 붙여넣기'를 가로채므로 새로 설치하면 이것을 쓴다
    /// (이미 저장된 단축키는 그대로 두고, 설정에서 겹친다는 경고를 보여 준다).
    public nonisolated static let defaultHotKey = KeyCombo(keyCode: UInt32(kVK_ANSI_V), carbonModifiers: UInt32(cmdKey | controlKey))
    /// 1.2 까지의 기본 단축키.
    public nonisolated static let legacyHotKey = KeyCombo(keyCode: UInt32(kVK_ANSI_V), carbonModifiers: UInt32(cmdKey | shiftKey))
    public static let limitChoices = [20, 50, 100, 200, 500]
    public nonisolated static let defaultRetentionDays = 7
    /// 0 = 기간 제한 없음.
    public static let retentionChoices = [1, 7, 30, 0]

    @Published public var values: Values {
        didSet {
            guard values != oldValue else { return }
            storage.save(values)
            onChange?()
        }
    }
    public var onChange: (() -> Void)?
    private let storage: CodableDefaults<Values>

    /// - Parameter legacyHistoryExists: 설정을 한 번도 바꾸지 않고 1.1.0 을 쓰던 사람(설정은 없고 기록 파일만 있음)인지.
    ///   그런 사람은 예전 동작(켜짐·기간 제한 없음)을 그대로 이어 간다. 기본: 표준 UserDefaults 일 때만 실제 기록 파일을 확인.
    public init(defaults: UserDefaults = .standard, key: String = "clipboard.settings", legacyHistoryExists: Bool? = nil) {
        storage = CodableDefaults(key: key, defaults: defaults)
        if let stored = storage.load() {
            values = stored
        } else {
            var fresh = Values()
            let legacy = legacyHistoryExists ?? (defaults == .standard && FileManager.default.fileExists(
                atPath: ClipboardHistory.defaultDirectory.appendingPathComponent("history.json").path))
            if legacy {
                fresh.enabled = true
                fresh.retentionDays = 0
            }
            values = fresh
        }
        // 새 형식으로 한 번 저장해 둔다 (다음부터는 저장된 값만 본다).
        storage.save(values)
    }
}

/// 일반 붙여넣기 보드를 주기적으로 살펴 새로 복사된 것을 기록한다 (macOS 는 변경 알림을 주지 않음).
@MainActor
final class ClipboardMonitor {
    private let history: ClipboardHistory
    private let settings: ClipboardSettings
    private let pasteboard: NSPasteboard
    private var timer: Timer?
    private var activityObserver: NSObjectProtocol?
    private var lastChangeCount: Int
    /// 이미지가 이보다 크면 기록하지 않는다.
    static let maximumImageBytes = 15 * 1024 * 1024

    init(history: ClipboardHistory, settings: ClipboardSettings, pasteboard: NSPasteboard = .general) {
        self.history = history
        self.settings = settings
        self.pasteboard = pasteboard
        lastChangeCount = pasteboard.changeCount
    }

    func start() {
        guard activityObserver == nil else { return }
        // 켜기 전에 복사해 둔 것은 기록하지 않는다.
        lastChangeCount = pasteboard.changeCount
        // 잠자기·화면 꺼짐·화면 잠금 동안에는 확인을 멈추고, 돌아오면 바로 한 번 확인한 뒤 다시 돈다.
        activityObserver = SystemActivity.shared.observe { [weak self] active in
            if active { self?.poll(); self?.startTimer() } else { self?.stopTimer() }
        }
        if SystemActivity.shared.isActive { startTimer() }
    }

    func stop() {
        if let activityObserver { NotificationCenter.default.removeObserver(activityObserver) }
        activityObserver = nil
        stopTimer()
    }

    private func startTimer() {
        guard timer == nil else { return }
        timer = Timer.scheduledTimer(withTimeInterval: 0.4, repeats: true) { [weak self] _ in
            MainActor.assumeIsolated { self?.poll() }
        }
        timer?.tolerance = 0.2
    }

    private func stopTimer() {
        timer?.invalidate()
        timer = nil
    }

    func poll() {
        let count = pasteboard.changeCount
        guard count != lastChangeCount else { return }
        lastChangeCount = count
        let types = pasteboard.types?.map(\.rawValue) ?? []
        let source = NSWorkspace.shared.frontmostApplication?.bundleIdentifier
        guard ClipboardPrivacy.shouldRecord(types: types, sourceBundleID: source, excludedApps: Set(settings.values.excludedApps)) else { return }
        if let urls = pasteboard.readObjects(forClasses: [NSURL.self], options: [.urlReadingFileURLsOnly: true]) as? [URL], !urls.isEmpty {
            history.add(.files(urls.map(\.path), source: source))
            return
        }
        if let string = pasteboard.string(forType: .string), !string.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            if settings.values.skipSecrets, ClipboardPrivacy.looksLikeSecret(string) { return }
            // 아주 긴 글(로그 등)은 기록 파일을 복사할 때마다 다시 써야 하므로 건너뛴다.
            guard ClipboardLimits.acceptsText(string) else {
                IsletLog.clipboard.info("글이 너무 커서 기록하지 않음: \(string.utf8.count, privacy: .public) 바이트")
                return
            }
            let pasteboard = pasteboard
            let rich = settings.values.recordRichText
                ? ClipboardLimits.richPayload(available: types) { pasteboard.data(forType: NSPasteboard.PasteboardType($0)) }
                : [:]
            history.add(history.makeTextItem(string, rich: rich, source: source))
            return
        }
        guard settings.values.recordImages else { return }
        let data = pasteboard.data(forType: .png) ?? pasteboard.data(forType: .tiff)
        guard let data, data.count <= Self.maximumImageBytes else { return }
        // 이미지 해석·PNG 변환(최대 15MB)은 메인 밖에서 하고, 기록에 넣는 것만 메인에서.
        let history = history
        Self.convertQueue.async {
            guard let converted = Self.pngImage(from: data) else { return }
            DispatchQueue.main.async {
                MainActor.assumeIsolated {
                    if let item = history.makeImageItem(png: converted.png, size: converted.size, source: source) { history.add(item) }
                }
            }
        }
    }

    private static let convertQueue = DispatchQueue(label: "Islet.ClipboardImage", qos: .utility)

    /// 붙여넣기 보드 이미지 데이터 → PNG (어느 스레드에서나).
    nonisolated static func pngImage(from data: Data) -> (png: Data, size: CGSize)? {
        guard let rep = NSBitmapImageRep(data: data), let png = rep.representation(using: .png, properties: [:]) else { return nil }
        return (png, CGSize(width: rep.pixelsWide, height: rep.pixelsHigh))
    }
}

/// 기록에서 고른 항목을 붙여넣기 보드에 다시 쓰고, (손쉬운 사용 권한이 있으면) 앞의 앱에 ⌘V 를 보낸다.
@MainActor
enum ClipboardPaster {
    /// - Parameter plain: true 면 서식을 빼고 글만 쓴다 (⇧↩).
    static func write(_ item: ClipItem, history: ClipboardHistory, plain: Bool = false, to pasteboard: NSPasteboard = .general) {
        pasteboard.clearContents()
        switch item.kind {
        case .text:
            let entry = NSPasteboardItem()
            if !plain {
                for (type, data) in history.richData(for: item) { entry.setData(data, forType: NSPasteboard.PasteboardType(type)) }
            }
            entry.setString(item.text ?? "", forType: .string)
            pasteboard.writeObjects([entry])
        case .files:
            pasteboard.writeObjects((item.paths ?? []).map { URL(fileURLWithPath: $0) as NSURL })
        case .image:
            if let url = history.imageURL(for: item), let data = try? Data(contentsOf: url) {
                pasteboard.setData(data, forType: .png)
                if let tiff = NSImage(data: data)?.tiffRepresentation { pasteboard.setData(tiff, forType: .tiff) }
            }
        }
    }

    /// 여러 항목을 한 번에 붙일 수 있으면 이어서 쓰고 true. 섞여 있어(이미지 등) 하나씩 붙여야 하면 false.
    static func writeJoined(_ items: [ClipItem], history: ClipboardHistory, plain: Bool, to pasteboard: NSPasteboard = .general) -> Bool {
        switch ClipMerge.plan(items.map(\.kind)) {
        case .sequence:
            return false
        case .joinedFiles:
            pasteboard.clearContents()
            pasteboard.writeObjects(ClipMerge.joinedPaths(items.map { $0.paths ?? [] }).map { URL(fileURLWithPath: $0) as NSURL })
            return true
        case .joinedText:
            let text = ClipMerge.joinedText(items.map { $0.text ?? "" })
            pasteboard.clearContents()
            let entry = NSPasteboardItem()
            if !plain, items.contains(where: \.hasRichText), let rtf = joinedRTF(items, history: history) {
                entry.setData(rtf, forType: .rtf)
            }
            entry.setString(text, forType: .string)
            pasteboard.writeObjects([entry])
            return true
        }
    }

    /// 서식 있는 글을 이어 하나의 RTF 로 (서식이 없는 항목은 일반 글로).
    private static func joinedRTF(_ items: [ClipItem], history: ClipboardHistory) -> Data? {
        let result = NSMutableAttributedString()
        for (index, item) in items.enumerated() {
            if index > 0 { result.append(NSAttributedString(string: ClipMerge.separator)) }
            result.append(attributed(item, history: history))
        }
        return result.rtf(from: NSRange(location: 0, length: result.length), documentAttributes: [:])
    }

    private static func attributed(_ item: ClipItem, history: ClipboardHistory) -> NSAttributedString {
        let rich = history.richData(for: item)
        if let data = rich["com.apple.flat-rtfd"], let s = NSAttributedString(rtfd: data, documentAttributes: nil) { return s }
        if let data = rich["public.rtf"], let s = NSAttributedString(rtf: data, documentAttributes: nil) { return s }
        if let data = rich["public.html"], let s = NSAttributedString(html: data, documentAttributes: nil) { return s }
        return NSAttributedString(string: item.text ?? "")
    }

    /// ⌘V 키 입력을 시스템에 보낸다. 손쉬운 사용 권한이 없으면 false (붙여넣기 보드에만 들어감).
    @discardableResult
    static func sendPasteKeystroke() -> Bool {
        guard Permission.accessibility.isGranted else { return false }
        let source = CGEventSource(stateID: .combinedSessionState)
        let v = CGKeyCode(kVK_ANSI_V)
        let down = CGEvent(keyboardEventSource: source, virtualKey: v, keyDown: true)
        let up = CGEvent(keyboardEventSource: source, virtualKey: v, keyDown: false)
        down?.flags = .maskCommand
        up?.flags = .maskCommand
        down?.post(tap: .cgAnnotatedSessionEventTap)
        up?.post(tap: .cgAnnotatedSessionEventTap)
        return true
    }
}
