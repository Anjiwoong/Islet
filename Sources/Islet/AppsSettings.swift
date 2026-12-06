import AppKit
import Carbon
import SwiftUI
import IsletCore
import Launcher
import InputSource

/// 설정 창 '앱' 페이지: 설치된 앱 전체 목록에서 앱을 고르고, 그 앱의 실행 단축키·기본 입력기·강화 모드를 한곳에서 지정한다.
/// 저장은 기존 LauncherStore / InputSourceStore 를 그대로 쓴다 (저장 형식 변경 없음).
@MainActor
final class AppsFeature: IsletFeature {
    let id = "apps"
    let title = "앱"
    let systemImage = "square.grid.2x2"

    let model: AppsModel

    init(launcher: LauncherStore, inputSource: InputSourceStore) {
        model = AppsModel(launcher: launcher, inputSource: inputSource)
    }

    func makeSettingsView() -> AnyView {
        AnyView(AppsSettingsView(model: model, launcher: model.launcher, inputSource: model.inputSource))
    }
}

@MainActor
final class AppsModel: ObservableObject {
    let launcher: LauncherStore
    let inputSource: InputSourceStore

    @Published private(set) var installed: [InstalledApp] = []
    @Published private(set) var isLoading = false
    @Published var query = ""
    @Published var onlyConfigured = false
    @Published var order: AppCatalog.SortOrder = .name
    @Published var selection: String?
    /// 밖에서 앱을 골랐을 때 목록을 그 줄까지 스크롤하기 위한 요청.
    @Published var scrollRequest: String?
    private var observation: AppCatalogObservation?

    init(launcher: LauncherStore, inputSource: InputSourceStore) {
        self.launcher = launcher
        self.inputSource = inputSource
    }

    /// 처음 보일 때 공용 앱 목록을 받기 시작한다 (앱을 설치·삭제하면 알아서 다시 받음).
    /// 이미 받고 있으면 한 번 다시 훑어 달라고만 한다 (설정 창이 다시 보일 때).
    func loadIfNeeded() {
        guard observation == nil else {
            AppCatalogMonitor.shared.refresh()
            return
        }
        isLoading = true
        observation = AppCatalogMonitor.shared.observe { [weak self] apps in
            self?.installed = apps
            self?.isLoading = false
        }
    }

    /// 경로로 앱을 미리 고른다 (목록에 없으면 설정 대상으로 추가된다).
    func select(path: String) {
        query = ""
        onlyConfigured = false
        selection = URL(fileURLWithPath: path).standardizedFileURL.path
        scrollRequest = selection
    }

    /// 설치 목록 + 설정은 있지만 목록 폴더 밖에 있는 앱.
    var allApps: [InstalledApp] {
        var apps = installed
        let stored: [(String, String?, String)] =
            launcher.bindings.map { ($0.appPath, $0.bundleIdentifier, $0.displayName) }
            + inputSource.rules.map { ($0.appPath, $0.bundleIdentifier, $0.displayName) }
        for (path, bid, name) in stored where !apps.contains(where: { $0.matches(path: path, bundleIdentifier: bid) }) {
            apps.append(InstalledApp(path: path, name: name, bundleIdentifier: bid))
        }
        if let selection, !apps.contains(where: { $0.path == selection }) {
            let url = URL(fileURLWithPath: selection)
            apps.append(InstalledApp(path: selection, name: AppCatalog.displayName(url), bundleIdentifier: AppBundle.bundleIdentifier(at: url)))
        }
        return apps
    }

    var visibleApps: [InstalledApp] {
        AppCatalog.filter(allApps, query: query, onlyConfigured: onlyConfigured, isConfigured: isConfigured, order: order)
    }

    func combo(_ app: InstalledApp) -> KeyCombo? {
        launcher.binding(forAppPath: app.path, bundleIdentifier: app.bundleIdentifier)?.combo
    }

    func rule(_ app: InstalledApp) -> InputSourceRule? {
        inputSource.rule(forAppPath: app.path, bundleIdentifier: app.bundleIdentifier)
    }

    func isConfigured(_ app: InstalledApp) -> Bool {
        combo(app) != nil || !(rule(app)?.isEmpty ?? true)
    }

    var configuredCount: Int { allApps.filter(isConfigured).count }
}

// MARK: - 화면

struct AppsSettingsView: View {
    @ObservedObject var model: AppsModel
    // 저장소가 바뀌면 목록 배지도 다시 그리도록 함께 관찰한다.
    @ObservedObject var launcher: LauncherStore
    @ObservedObject var inputSource: InputSourceStore
    @State private var sources: [InputSourceItem] = []

    var body: some View {
        let apps = model.visibleApps
        HStack(spacing: 0) {
            VStack(spacing: 8) {
                HStack(spacing: 6) {
                    Image(systemName: "magnifyingglass").foregroundStyle(.secondary)
                    TextField("앱 검색", text: $model.query).textFieldStyle(.plain)
                    if !model.query.isEmpty {
                        Button { model.query = "" } label: { Image(systemName: "xmark.circle.fill") }
                            .buttonStyle(.borderless).foregroundStyle(.secondary)
                    }
                }
                .padding(.horizontal, 8).padding(.vertical, 5)
                .background(.quaternary.opacity(0.6), in: RoundedRectangle(cornerRadius: 7))
                HStack {
                    Toggle("설정된 앱만 (\(model.configuredCount))", isOn: $model.onlyConfigured)
                        .toggleStyle(.checkbox).font(.caption)
                    Spacer()
                    Picker("정렬", selection: $model.order) {
                        ForEach(AppCatalog.SortOrder.allCases, id: \.self) { Text($0.title).tag($0) }
                    }
                    .labelsHidden().pickerStyle(.menu).controlSize(.small).fixedSize()
                }
                ScrollViewReader { proxy in
                List(selection: $model.selection) {
                    if model.isLoading && apps.isEmpty {
                        ProgressView("앱 목록을 읽는 중…").frame(maxWidth: .infinity)
                    } else if apps.isEmpty {
                        Text(model.onlyConfigured ? "설정한 앱이 없습니다." : "찾는 앱이 없습니다.").foregroundStyle(.secondary)
                    }
                    ForEach(apps) { app in
                        AppRow(app: app, combo: model.combo(app), rule: model.rule(app), sources: sources).tag(app.path)
                    }
                }
                .listStyle(.inset)
                .onChange(of: model.scrollRequest) { scrollToRequest(proxy) }
                .onChange(of: model.installed) { scrollToRequest(proxy) }
                .onAppear { scrollToRequest(proxy) }
                }
                .clipShape(RoundedRectangle(cornerRadius: 8))
                .overlay(RoundedRectangle(cornerRadius: 8).strokeBorder(.separator))
            }
            .frame(width: 270)
            .padding(.leading, 20).padding(.vertical, 12)

            Group {
                if let path = model.selection, let app = model.allApps.first(where: { $0.path == path }) {
                    AppDetail(app: app, model: model, sources: sources).id(app.path)
                } else {
                    VStack(spacing: 8) {
                        Image(systemName: "square.grid.2x2").font(.system(size: 34)).foregroundStyle(.tertiary)
                        Text("왼쪽 목록에서 앱을 고르세요").foregroundStyle(.secondary)
                        Text("실행 단축키 · 기본 입력기 · 강화 모드를 앱마다 지정합니다.").font(.caption).foregroundStyle(.tertiary)
                    }
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
        }
        .onAppear {
            model.loadIfNeeded()
            sources = InputSourceCatalog.available()
        }
        .onReceive(DistributedNotificationCenter.default().publisher(
            for: Notification.Name(kTISNotifyEnabledKeyboardInputSourcesChanged as String))) { _ in
            sources = InputSourceCatalog.available()
        }
    }

    private func scrollToRequest(_ proxy: ScrollViewProxy) {
        guard let target = model.scrollRequest, model.visibleApps.contains(where: { $0.path == target }) else { return }
        DispatchQueue.main.async { proxy.scrollTo(target, anchor: .center) }
    }
}

/// 목록 한 줄: 아이콘 + 이름 + 설정 배지(단축키, 입력기, 강화 모드).
private struct AppRow: View {
    let app: InstalledApp
    let combo: KeyCombo?
    let rule: InputSourceRule?
    let sources: [InputSourceItem]

    var body: some View {
        HStack(spacing: 8) {
            Image(nsImage: NSWorkspace.shared.icon(forFile: app.path)).resizable().frame(width: 22, height: 22)
            Text(app.name).lineLimit(1)
            Spacer(minLength: 4)
            if let combo {
                Text(combo.displayString).font(.caption2.monospaced()).padding(.horizontal, 5).padding(.vertical, 1)
                    .background(.quaternary, in: RoundedRectangle(cornerRadius: 4))
            }
            if let id = rule?.inputSourceID {
                Text(InputSourceCatalog.shortLabel(id: id, name: sources.first { $0.id == id }?.name))
                    .font(.caption2.bold()).foregroundStyle(.white)
                    .frame(width: 17, height: 17)
                    .background(Color.indigo, in: RoundedRectangle(cornerRadius: 4))
            }
            if rule?.enhancedMode != nil {
                Image(systemName: "bolt.fill").font(.caption2).foregroundStyle(.orange).help("강화 모드 개별 지정")
            }
        }
        .padding(.vertical, 1)
    }
}

/// 오른쪽 상세: 고른 앱의 설정을 한곳에서.
private struct AppDetail: View {
    let app: InstalledApp
    @ObservedObject var model: AppsModel
    let sources: [InputSourceItem]
    @ObservedObject private var launcher: LauncherStore
    @ObservedObject private var inputSource: InputSourceStore

    init(app: InstalledApp, model: AppsModel, sources: [InputSourceItem]) {
        self.app = app
        self.model = model
        self.sources = sources
        launcher = model.launcher
        inputSource = model.inputSource
    }

    private enum InputChoice: Hashable { case none, korean, english, other(String) }

    var body: some View {
        let rule = model.rule(app)
        VStack(alignment: .leading, spacing: 0) {
            HStack(spacing: 12) {
                Image(nsImage: NSWorkspace.shared.icon(forFile: app.path)).resizable().frame(width: 52, height: 52)
                VStack(alignment: .leading, spacing: 2) {
                    Text(app.name).font(.headline)
                    Text(app.bundleIdentifier ?? "번들 ID 없음").font(.caption).foregroundStyle(.secondary)
                    Text(app.path).font(.caption2).foregroundStyle(.tertiary).lineLimit(1).truncationMode(.middle)
                }
                Spacer()
                Button {
                    NSWorkspace.shared.activateFileViewerSelecting([app.url])
                } label: { Image(systemName: "folder") }
                .help("Finder 에서 보기")
            }
            .padding(.horizontal, 20).padding(.top, 14)

            Form {
                Section {
                    LabeledContent {
                        ShortcutRecorder(combo: model.combo(app), owner: LauncherBinding.ownerName(app.name)) { combo in
                            model.launcher.setCombo(combo, forAppPath: app.path, bundleIdentifier: app.bundleIdentifier, displayName: app.name)
                        }
                    } label: {
                        VStack(alignment: .leading, spacing: 2) {
                            Text("실행 단축키")
                            Text("누르면 실행하거나 앞으로 가져오고, 이미 앞에 있으면 숨깁니다.").font(.caption).foregroundStyle(.secondary)
                            if let binding = model.launcher.binding(forAppPath: app.path, bundleIdentifier: app.bundleIdentifier),
                               let error = model.launcher.registrationErrors[binding.id] {
                                Text(error).font(.caption).foregroundStyle(.red)
                            }
                        }
                    }
                } footer: {
                    Text("⌘·⌥·⌃ 중 하나 이상 포함 (F키는 단독 가능) · 녹화 중 Esc 취소, ⌫ 지우기")
                        .font(.caption2).foregroundStyle(.tertiary)
                }

                Section("입력기") {
                    Picker(selection: inputBinding(rule)) {
                        Text("지정 안 함").tag(InputChoice.none)
                        Text("한").tag(InputChoice.korean)
                        Text("영").tag(InputChoice.english)
                        if case .other(let id) = choice(for: rule?.inputSourceID) {
                            Text(sources.first { $0.id == id }?.name ?? "\(id) (사용 불가)").tag(InputChoice.other(id))
                        }
                    } label: {
                        VStack(alignment: .leading, spacing: 2) {
                            Text("기본 입력기")
                            Text("이 앱이 앞으로 오면 이 입력기로 바꿉니다.").font(.caption).foregroundStyle(.secondary)
                        }
                    }
                    .pickerStyle(.segmented)
                    if sources.count > 2 {
                        Menu("다른 입력기 고르기") {
                            ForEach(sources) { source in
                                Button(source.name) { setInput(source.id) }
                            }
                        }
                        .fixedSize()
                    }
                    Picker(selection: Binding(
                        get: { rule?.enhancedMode },
                        set: { model.inputSource.setEnhancedMode($0, forAppPath: app.path, bundleIdentifier: app.bundleIdentifier, displayName: app.name) }
                    )) {
                        Text("기본값 (\(model.inputSource.enhancedMode ? "켬" : "끔"))").tag(Bool?.none)
                        Text("켬").tag(Bool?.some(true))
                        Text("끔").tag(Bool?.some(false))
                    } label: {
                        VStack(alignment: .leading, spacing: 2) {
                            Text("강화 모드")
                            Text("한글로 바뀌지 않을 때 켜세요. 전환 순간 포커스를 잠깐 가져왔다 돌려줍니다.").font(.caption).foregroundStyle(.secondary)
                        }
                    }
                    .pickerStyle(.segmented)
                }

                if model.isConfigured(app) {
                    Section {
                        Button("이 앱의 설정 모두 지우기", role: .destructive) {
                            model.launcher.setCombo(nil, forAppPath: app.path, bundleIdentifier: app.bundleIdentifier, displayName: app.name)
                            model.inputSource.setInputSource(nil, forAppPath: app.path, bundleIdentifier: app.bundleIdentifier, displayName: app.name)
                            model.inputSource.setEnhancedMode(nil, forAppPath: app.path, bundleIdentifier: app.bundleIdentifier, displayName: app.name)
                        }
                    }
                }
            }
            .formStyle(.grouped)
        }
    }

    private func choice(for id: String?) -> InputChoice {
        guard let id else { return .none }
        if id == InputSourceCatalog.koreanID(in: sources) { return .korean }
        if id == InputSourceCatalog.englishID(in: sources) { return .english }
        return .other(id)
    }

    private func inputBinding(_ rule: InputSourceRule?) -> Binding<InputChoice> {
        Binding(get: { choice(for: rule?.inputSourceID) }, set: { new in
            switch new {
            case .none: setInput(nil)
            case .korean: setInput(InputSourceCatalog.koreanID(in: sources))
            case .english: setInput(InputSourceCatalog.englishID(in: sources))
            case .other(let id): setInput(id)
            }
        })
    }

    private func setInput(_ id: String?) {
        model.inputSource.setInputSource(id, forAppPath: app.path, bundleIdentifier: app.bundleIdentifier, displayName: app.name)
    }
}
