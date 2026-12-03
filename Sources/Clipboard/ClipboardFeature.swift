import AppKit
import SwiftUI
import IsletCore

/// 클립보드 기록: 글(서식 포함)·이미지·파일 복사 기록, 단축키(기본 ⌃⌘V) 검색 팝업, 고정·삭제, 민감 항목·앱 제외. 기록은 이 Mac 에만 저장한다.
@MainActor
public final class ClipboardFeature: IsletFeature, ObservableObject {
    public let id = "clipboard"
    public let title = "클립보드 기록"
    public let systemImage = "doc.on.clipboard"

    public let settings: ClipboardSettings
    public let history: ClipboardHistory
    private lazy var monitor = ClipboardMonitor(history: history, settings: settings)
    private lazy var popup = ClipboardPopupController(history: history)
    private var hotKeyToken: HotKeyCenter.Token?
    @Published private(set) var hotKeyError: String?
    private var started = false

    public init(settings: ClipboardSettings? = nil, history: ClipboardHistory? = nil) {
        let settings = settings ?? ClipboardSettings()
        self.settings = settings
        self.history = history ?? ClipboardHistory(limit: settings.values.limit, maxAge: settings.values.maxAge)
    }

    /// ↩ 로 바로 붙여넣으려면 ⌘V 키 입력을 보내야 하므로 손쉬운 사용 권한이 필요하다 (없으면 복사만).
    public var requiredPermissions: [Permission] { settings.values.enabled ? [.accessibility] : [] }

    public func start() {
        started = true
        settings.onChange = { [weak self] in self?.apply() }
        history.startAutoPrune()
        apply()
    }

    public func stop() {
        started = false
        history.stopAutoPrune()
        monitor.stop()
        popup.close()
        unregisterHotKey()
        history.save()
    }

    /// 기록 팝업 열기 (메뉴바 패널·아일랜드 도구에서도).
    public func showPopup() {
        guard settings.values.enabled else {
            IsletSettingsNavigation.open(page: id)
            return
        }
        popup.toggle()
    }

    public func makeSettingsView() -> AnyView {
        AnyView(ClipboardSettingsView(feature: self, settings: settings, history: history))
    }

    private func apply() {
        history.limit = settings.values.limit
        history.maxAge = settings.values.maxAge
        if settings.values.enabled { monitor.start() } else { monitor.stop(); popup.close() }
        registerHotKey()
    }

    private func registerHotKey() {
        unregisterHotKey()
        hotKeyError = nil
        guard started, settings.values.enabled, let combo = settings.values.hotKey else { return }
        switch HotKeyCenter.shared.register(combo, owner: title, handler: { [weak self] in self?.showPopup() }) {
        case .success(let token): hotKeyToken = token
        case .failure(.alreadyTaken): hotKeyError = "\(combo.displayString) 는 다른 곳에서 쓰고 있습니다."
        case .failure: hotKeyError = "단축키를 등록하지 못했습니다."
        }
    }

    private func unregisterHotKey() {
        if let hotKeyToken { HotKeyCenter.shared.unregister(hotKeyToken) }
        hotKeyToken = nil
    }
}

struct ClipboardSettingsView: View {
    @ObservedObject var feature: ClipboardFeature
    @ObservedObject var settings: ClipboardSettings
    @ObservedObject var history: ClipboardHistory

    var body: some View {
        Form {
            Section {
                Toggle(isOn: $settings.values.enabled) {
                    Text("클립보드 기록 사용")
                    Text("복사한 글·이미지·파일을 기록해 두고, 단축키로 찾아 다시 붙여넣습니다.").font(.caption).foregroundStyle(.secondary)
                }
                if settings.values.enabled {
                    LabeledContent("기록 열기") {
                        HStack {
                            ShortcutRecorder(combo: settings.values.hotKey, owner: feature.title) { settings.values.hotKey = $0 }
                            if settings.values.hotKey != ClipboardSettings.defaultHotKey {
                                Button("기본값") { settings.values.hotKey = ClipboardSettings.defaultHotKey }
                            }
                        }
                    }
                    if let error = feature.hotKeyError {
                        Label(error, systemImage: "exclamationmark.triangle.fill").foregroundStyle(.orange).font(.caption)
                    }
                    Picker("최근 기록 개수", selection: $settings.values.limit) {
                        ForEach(ClipboardSettings.limitChoices, id: \.self) { Text("\($0)개").tag($0) }
                    }
                    Picker("보관 기간", selection: $settings.values.retentionDays) {
                        ForEach(ClipboardSettings.retentionChoices, id: \.self) { days in
                            Text(days == 0 ? "제한 없음" : (days == 1 ? "하루" : "\(days)일")).tag(days)
                        }
                    }
                    Toggle("이미지도 기록", isOn: $settings.values.recordImages)
                    Toggle(isOn: $settings.values.recordRichText) {
                        Text("서식 있는 글은 서식째 기록")
                        Text("굵게·표·링크 같은 서식을 함께 기록해 ↩ 로 서식째, ⇧↩ 로 글만 붙여넣습니다. 서식 데이터는 항목당 5MB 까지 기록 폴더에 따로 둡니다.")
                            .font(.caption).foregroundStyle(.secondary)
                    }
                    Button("기록 열기") { feature.showPopup() }
                }
            } footer: {
                Text("팝업에서 ↑↓ 로 고르고 ↩ 로 붙여넣습니다 (⇧↩ 서식 없이 · ⇥ 또는 ⌘클릭으로 여러 개를 골라 ↩ 로 고른 순서대로 이어 붙이기 · ⌥↩ 복사만 · ⌘P 고정 · ⌘⌫ 삭제 · ⌘1~9 바로 붙여넣기). 고정한 항목은 개수 제한과 상관없이 남습니다. 1MB 가 넘는 글은 기록하지 않습니다.")
                    .font(.caption).foregroundStyle(.secondary)
            }

            Section {
                Label("비밀번호 관리자 등이 '기록하지 말 것'으로 표시한 복사는 자동으로 건너뜁니다.", systemImage: "lock.shield")
                    .font(.callout)
                Toggle(isOn: $settings.values.skipSecrets) {
                    Text("비밀번호처럼 보이는 글 건너뛰기")
                    Text("공백 없이 대소문자·숫자·기호가 섞인 글, 개인키, 흔한 API 키 형식은 기록하지 않습니다. 브라우저 안에서 복사한 비밀번호처럼 '기록하지 말 것' 표시가 없는 경우를 위한 추측입니다.")
                        .font(.caption).foregroundStyle(.secondary)
                }
                LabeledContent("기록하지 않을 앱") {
                    Button("앱 추가…") {
                        for url in AppBundle.chooseApplications(prompt: "제외") {
                            if let bid = AppBundle.bundleIdentifier(at: url), !settings.values.excludedApps.contains(bid) {
                                settings.values.excludedApps.append(bid)
                            }
                        }
                    }
                }
                ForEach(settings.values.excludedApps, id: \.self) { bid in
                    HStack {
                        if let url = NSWorkspace.shared.urlForApplication(withBundleIdentifier: bid) {
                            Image(nsImage: NSWorkspace.shared.icon(forFile: url.path)).resizable().frame(width: 18, height: 18)
                            Text(AppCatalog.displayName(url))
                        } else {
                            Image(systemName: "app.dashed").frame(width: 18, height: 18).foregroundStyle(.secondary)
                            Text(bid).foregroundStyle(.secondary)
                        }
                        Spacer()
                        Button {
                            settings.values.excludedApps.removeAll { $0 == bid }
                        } label: { Image(systemName: "minus.circle") }
                        .buttonStyle(.borderless)
                    }
                }
            } header: {
                Text("개인정보")
            }

            Section {
                LabeledContent("저장된 기록") {
                    Text("\(history.items.count)개 · 고정 \(history.items.filter(\.pinned).count)개").monospacedDigit()
                }
                HStack {
                    Button("기록 지우기 (고정 항목은 남김)") { history.clear(keepPinned: true) }
                    Button("모두 지우기", role: .destructive) { history.clear(keepPinned: false) }
                }
                .disabled(history.items.isEmpty)
            } header: {
                Text("기록")
            } footer: {
                Text("기록은 이 Mac 에만, 본인만 읽을 수 있게 저장되며 어디로도 보내지 않습니다 (Time Machine 백업에서도 뺌): \(history.directory.path)")
                    .font(.caption).foregroundStyle(.secondary).textSelection(.enabled)
            }
        }
        .formStyle(.grouped)
    }
}

#if DEBUG
public extension ClipboardFeature {
    /// 개발용 스냅샷: 예시 기록이 담긴 팝업.
    static func snapshotView(history: ClipboardHistory) -> AnyView {
        let model = ClipboardPopupModel(history: history)
        model.selection = 1
        return AnyView(ClipboardPopupView(model: model))
    }
}
#endif
