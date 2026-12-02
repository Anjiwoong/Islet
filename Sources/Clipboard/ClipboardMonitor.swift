import AppKit
import Carbon.HIToolbox
import Foundation
import IsletCore

/// 클립보드 기록 설정. 변경 즉시 저장된다.
@MainActor
public final class ClipboardSettings: ObservableObject {
    public struct Values: Codable, Equatable, Sendable {
        public var enabled = true
        /// 최근 몇 개까지 (고정 항목 제외).
        public var limit = 100
        public var recordImages = true
        public var hotKey: KeyCombo? = ClipboardSettings.defaultHotKey
        /// 기록하지 않을 앱 (번들 ID).
        public var excludedApps: [String] = ClipboardPrivacy.defaultExcludedApps

        public init() {}

        public init(from decoder: Decoder) throws {
            let c = try decoder.container(keyedBy: CodingKeys.self)
            let d = Values()
            enabled = try c.decodeIfPresent(Bool.self, forKey: .enabled) ?? d.enabled
            limit = try c.decodeIfPresent(Int.self, forKey: .limit) ?? d.limit
            recordImages = try c.decodeIfPresent(Bool.self, forKey: .recordImages) ?? d.recordImages
            hotKey = c.contains(.hotKey) ? try c.decodeIfPresent(KeyCombo.self, forKey: .hotKey) : d.hotKey
            excludedApps = try c.decodeIfPresent([String].self, forKey: .excludedApps) ?? d.excludedApps
        }
    }

    /// 기본 단축키 ⌘⇧V.
    public nonisolated static let defaultHotKey = KeyCombo(keyCode: UInt32(kVK_ANSI_V), carbonModifiers: UInt32(cmdKey | shiftKey))
    public static let limitChoices = [20, 50, 100, 200, 500]

    @Published public var values: Values {
        didSet {
            guard values != oldValue else { return }
            storage.save(values)
            onChange?()
        }
    }
    public var onChange: (() -> Void)?
    private let storage: CodableDefaults<Values>

    public init(defaults: UserDefaults = .standard, key: String = "clipboard.settings") {
        storage = CodableDefaults(key: key, defaults: defaults)
        values = storage.load() ?? Values()
    }
}

/// 일반 붙여넣기 보드를 주기적으로 살펴 새로 복사된 것을 기록한다 (macOS 는 변경 알림을 주지 않음).
@MainActor
final class ClipboardMonitor {
    private let history: ClipboardHistory
    private let settings: ClipboardSettings
    private let pasteboard: NSPasteboard
    private var timer: Timer?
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
        guard timer == nil else { return }
        // 켜기 전에 복사해 둔 것은 기록하지 않는다.
        lastChangeCount = pasteboard.changeCount
        timer = Timer.scheduledTimer(withTimeInterval: 0.4, repeats: true) { [weak self] _ in
            MainActor.assumeIsolated { self?.poll() }
        }
        timer?.tolerance = 0.2
    }

    func stop() {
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
        if let item = readItem(source: source) { history.add(item) }
    }

    private func readItem(source: String?) -> ClipItem? {
        if let urls = pasteboard.readObjects(forClasses: [NSURL.self], options: [.urlReadingFileURLsOnly: true]) as? [URL], !urls.isEmpty {
            return .files(urls.map(\.path), source: source)
        }
        if let string = pasteboard.string(forType: .string), !string.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            return .text(string, source: source)
        }
        guard settings.values.recordImages else { return nil }
        let data = pasteboard.data(forType: .png) ?? pasteboard.data(forType: .tiff)
        guard let data, data.count <= Self.maximumImageBytes, let rep = NSBitmapImageRep(data: data),
              let png = rep.representation(using: .png, properties: [:]) else { return nil }
        return history.makeImageItem(png: png, size: CGSize(width: rep.pixelsWide, height: rep.pixelsHigh), source: source)
    }
}

/// 기록에서 고른 항목을 붙여넣기 보드에 다시 쓰고, (손쉬운 사용 권한이 있으면) 앞의 앱에 ⌘V 를 보낸다.
@MainActor
enum ClipboardPaster {
    static func write(_ item: ClipItem, history: ClipboardHistory, to pasteboard: NSPasteboard = .general) {
        pasteboard.clearContents()
        switch item.kind {
        case .text:
            pasteboard.setString(item.text ?? "", forType: .string)
        case .files:
            pasteboard.writeObjects((item.paths ?? []).map { URL(fileURLWithPath: $0) as NSURL })
        case .image:
            if let url = history.imageURL(for: item), let data = try? Data(contentsOf: url) {
                pasteboard.setData(data, forType: .png)
                if let tiff = NSImage(data: data)?.tiffRepresentation { pasteboard.setData(tiff, forType: .tiff) }
            }
        }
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
