import AppKit
import Carbon.HIToolbox
import SwiftUI
import IsletCore

// MARK: - 색 코드 (순수 — 테스트 대상)

/// 복사할 색 코드 형식.
public enum ColorCodeFormat: String, Codable, CaseIterable, Sendable {
    case hex, rgb, hsl, swiftUI, css

    public var title: String {
        switch self {
        case .hex: "HEX"
        case .rgb: "RGB"
        case .hsl: "HSL"
        case .swiftUI: "SwiftUI"
        case .css: "CSS"
        }
    }

    /// 예시 (설정 화면).
    public var example: String { format(PickedColor(red: 1, green: 128.0 / 255, blue: 0)) }

    public func format(_ c: PickedColor) -> String {
        let (r, g, b) = c.bytes
        switch self {
        case .hex: return c.hex
        case .rgb: return "\(r), \(g), \(b)"
        case .hsl:
            let (h, s, l) = c.hsl
            return "hsl(\(h), \(s)%, \(l)%)"
        case .swiftUI:
            return String(format: "Color(red: %.3f, green: %.3f, blue: %.3f)", c.red, c.green, c.blue)
        case .css: return "rgb(\(r) \(g) \(b))"
        }
    }
}

/// 고른 색 (sRGB 0...1).
public struct PickedColor: Codable, Equatable, Hashable, Sendable {
    public var red: Double
    public var green: Double
    public var blue: Double

    public init(red: Double, green: Double, blue: Double) {
        self.red = min(1, max(0, red))
        self.green = min(1, max(0, green))
        self.blue = min(1, max(0, blue))
    }

    public var bytes: (Int, Int, Int) {
        (Int((red * 255).rounded()), Int((green * 255).rounded()), Int((blue * 255).rounded()))
    }

    public var hex: String {
        let (r, g, b) = bytes
        return String(format: "#%02X%02X%02X", r, g, b)
    }

    /// (색상 0~359, 채도 %, 밝기 %).
    public var hsl: (Int, Int, Int) {
        let maxV = max(red, green, blue), minV = min(red, green, blue)
        let l = (maxV + minV) / 2
        let d = maxV - minV
        guard d > 0.000_01 else { return (0, 0, Int((l * 100).rounded())) }
        let s = l > 0.5 ? d / (2 - maxV - minV) : d / (maxV + minV)
        var h: Double
        switch maxV {
        case red: h = (green - blue) / d + (green < blue ? 6 : 0)
        case green: h = (blue - red) / d + 2
        default: h = (red - green) / d + 4
        }
        h *= 60
        return (Int(h.rounded()) % 360, Int((s * 100).rounded()), Int((l * 100).rounded()))
    }

    public init?(_ color: NSColor) {
        guard let c = color.usingColorSpace(.sRGB) else { return nil }
        self.init(red: Double(c.redComponent), green: Double(c.greenComponent), blue: Double(c.blueComponent))
    }

    public var swiftUIColor: Color { Color(.sRGB, red: red, green: green, blue: blue) }
}

// MARK: - 설정

@MainActor
public final class ColorPickerSettings: ObservableObject {
    public struct Values: Codable, Equatable, Sendable {
        public var enabled = true
        public var hotKey: KeyCombo? = ColorPickerSettings.defaultHotKey
        public var format: ColorCodeFormat = .hex
        /// 노치 날개에 색 견본과 코드를 잠깐 보여 주기.
        public var showInIsland = true
        public var recent: [PickedColor] = []

        public init() {}

        public init(from decoder: Decoder) throws {
            let c = try decoder.container(keyedBy: CodingKeys.self)
            let d = Values()
            enabled = try c.decodeIfPresent(Bool.self, forKey: .enabled) ?? d.enabled
            hotKey = c.contains(.hotKey) ? try c.decodeIfPresent(KeyCombo.self, forKey: .hotKey) : d.hotKey
            format = (try? c.decodeIfPresent(ColorCodeFormat.self, forKey: .format)) ?? d.format
            showInIsland = try c.decodeIfPresent(Bool.self, forKey: .showInIsland) ?? d.showInIsland
            recent = try c.decodeIfPresent([PickedColor].self, forKey: .recent) ?? d.recent
        }
    }

    /// ⌃⌥⌘C — 기존 단축키(⌃⌘V 클립보드, ⌥+글자 앱 실행 등)와 겹치지 않게.
    public nonisolated static let defaultHotKey = KeyCombo(keyCode: UInt32(kVK_ANSI_C), carbonModifiers: UInt32(cmdKey | optionKey | controlKey))
    public static let recentLimit = 12

    @Published public var values: Values {
        didSet {
            guard values != oldValue else { return }
            storage.save(values)
            onChange?()
        }
    }
    public var onChange: (() -> Void)?
    private let storage: CodableDefaults<Values>

    public init(defaults: UserDefaults = .standard, key: String = "colorPicker.v1") {
        storage = CodableDefaults(key: key, defaults: defaults)
        values = storage.load() ?? Values()
    }

    /// 최근 색 맨 앞에 넣기 (같은 색은 앞으로 옮김).
    public func remember(_ color: PickedColor) {
        var list = values.recent.filter { $0.hex != color.hex }
        list.insert(color, at: 0)
        values.recent = Array(list.prefix(Self.recentLimit))
    }
}

// MARK: - 기능

/// 색상 추출: 단축키(기본 ⌃⌥⌘C)를 누르면 화면 돋보기 커서가 나오고, 클릭한 곳의 색을 고른 형식으로 복사한다.
/// 노치 날개에 색 견본과 코드를 잠깐 보여 주고, 최근 색을 모아 둔다. 시스템 색 추출기(NSColorSampler)를 쓴다.
@MainActor
public final class ColorPickerFeature: IsletFeature, ObservableObject {
    public let id = "colorPicker"
    public let title = "색상 추출"
    public let systemImage = "eyedropper"
    public let settings = ColorPickerSettings()
    private var hotKeyToken: HotKeyCenter.Token?
    @Published private(set) var hotKeyError: String?
    private var sampler: NSColorSampler?
    private var started = false

    public init() {}

    public func start() {
        started = true
        settings.onChange = { [weak self] in self?.registerHotKey() }
        QuickTools.shared.onPickColor = { [weak self] in self?.pick() }
        registerHotKey()
    }

    public func stop() {
        started = false
        if let hotKeyToken { HotKeyCenter.shared.unregister(hotKeyToken) }
        hotKeyToken = nil
    }

    public func makeSettingsView() -> AnyView {
        AnyView(ColorPickerSettingsView(feature: self, settings: settings))
    }

    /// 돋보기 커서로 색 고르기 → 복사 · 노치 표시 · 최근 색.
    public func pick() {
        guard sampler == nil else { return }
        QuickTools.shared.onWillNavigate()
        let sampler = NSColorSampler()
        self.sampler = sampler
        sampler.show { [weak self] color in
            MainActor.assumeIsolated {
                self?.sampler = nil
                guard let self, let color, let picked = PickedColor(color) else { return }
                self.use(picked)
            }
        }
    }

    /// 고른 색 처리 (최근 색을 눌렀을 때도).
    func use(_ color: PickedColor) {
        let code = settings.values.format.format(color)
        let pb = NSPasteboard.general
        pb.clearContents()
        pb.setString(code, forType: .string)
        settings.remember(color)
        if settings.values.showInIsland {
            IsletEvents.post(IsletEvent(kind: .color, symbol: "eyedropper", title: "복사됨", detail: code, duration: 2.6, colorHex: color.hex))
        }
        IsletLog.color.debug("\(code, privacy: .private)")
    }

    private func registerHotKey() {
        if let hotKeyToken { HotKeyCenter.shared.unregister(hotKeyToken) }
        hotKeyToken = nil
        hotKeyError = nil
        guard started, settings.values.enabled, let combo = settings.values.hotKey else { return }
        switch HotKeyCenter.shared.register(combo, owner: title, handler: { [weak self] in self?.pick() }) {
        case .success(let token): hotKeyToken = token
        case .failure(.alreadyTaken): hotKeyError = "\(combo.displayString) 는 다른 곳에서 쓰고 있습니다."
        case .failure: hotKeyError = "단축키를 등록하지 못했습니다."
        }
    }
}

struct ColorPickerSettingsView: View {
    @ObservedObject var feature: ColorPickerFeature
    @ObservedObject var settings: ColorPickerSettings

    var body: some View {
        Form {
            Section {
                Toggle(isOn: $settings.values.enabled) {
                    Text("단축키로 화면에서 색 고르기")
                    Text("단축키를 누르면 돋보기 커서가 나옵니다. 원하는 곳을 클릭하면 그 색 코드가 클립보드에 복사되고, esc 로 취소합니다.")
                        .font(.caption).foregroundStyle(.secondary)
                }
                if settings.values.enabled {
                    LabeledContent("단축키") {
                        HStack {
                            ShortcutRecorder(combo: settings.values.hotKey, owner: feature.title) { settings.values.hotKey = $0 }
                            if settings.values.hotKey != ColorPickerSettings.defaultHotKey {
                                Button("기본값") { settings.values.hotKey = ColorPickerSettings.defaultHotKey }
                            }
                        }
                    }
                    if let error = feature.hotKeyError {
                        Label(error, systemImage: "exclamationmark.triangle.fill").foregroundStyle(.orange).font(.caption)
                    }
                    Picker("복사 형식", selection: $settings.values.format) {
                        ForEach(ColorCodeFormat.allCases, id: \.self) { f in
                            Text("\(f.title)  ·  \(f.example)").tag(f)
                        }
                    }
                    Toggle("노치에 색 견본과 코드를 잠깐 표시", isOn: $settings.values.showInIsland)
                    Button("지금 색 고르기") { feature.pick() }
                }
            } footer: {
                Text("시스템 색 추출기를 쓰므로 따로 권한이 필요 없습니다. 메뉴바 패널·아일랜드 도구 탭에 '색상 추출' 타일을 켜 두면 눌러서도 고를 수 있습니다.")
                    .font(.caption).foregroundStyle(.secondary)
            }
            Section {
                if settings.values.recent.isEmpty {
                    Text("아직 고른 색이 없습니다").foregroundStyle(.secondary)
                } else {
                    LazyVGrid(columns: Array(repeating: GridItem(.fixed(64), spacing: 10), count: 6), alignment: .leading, spacing: 10) {
                        ForEach(settings.values.recent, id: \.hex) { color in
                            Button { feature.use(color) } label: {
                                VStack(spacing: 3) {
                                    RoundedRectangle(cornerRadius: 8, style: .continuous).fill(color.swiftUIColor)
                                        .frame(width: 64, height: 40)
                                        .overlay(RoundedRectangle(cornerRadius: 8, style: .continuous).strokeBorder(.separator, lineWidth: 0.5))
                                    Text(color.hex).font(.system(size: 10, design: .monospaced)).foregroundStyle(.secondary)
                                }
                            }
                            .buttonStyle(.plain)
                            .help("눌러서 \(settings.values.format.format(color)) 복사")
                        }
                    }
                    HStack {
                        Spacer()
                        Button("최근 색 지우기") { settings.values.recent.removeAll() }
                    }
                }
            } header: {
                Text("최근 색")
            } footer: {
                Text("누르면 지금 고른 형식으로 다시 복사합니다. 최근 \(ColorPickerSettings.recentLimit)개까지 이 Mac 에 저장됩니다.")
                    .font(.caption).foregroundStyle(.secondary)
            }
        }
        .formStyle(.grouped)
    }
}
