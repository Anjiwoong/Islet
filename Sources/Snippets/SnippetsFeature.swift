import AppKit
import SwiftUI
import IsletCore

/// 텍스트 스니펫: 입력 중 약어(예: ;mail)를 치면 확장 문장으로 바꾼다. 날짜·시각·클립보드 변수, 폴더 묶기, 앱별 제외.
@MainActor
public final class SnippetsFeature: IsletFeature {
    public let id = "snippets"
    public let title = "스니펫"
    public let systemImage = "text.badge.plus"
    public let store: SnippetStore
    private lazy var engine = SnippetEngine(store: store)
    private var permissionTimer: Timer?

    public init(store: SnippetStore? = nil) {
        self.store = store ?? SnippetStore()
    }

    /// 키 입력을 듣고(입력 모니터링) ⌫·⌘V 를 보내야(손쉬운 사용) 한다.
    public var requiredPermissions: [Permission] { store.values.enabled ? [.inputMonitoring, .accessibility] : [] }

    public func start() {
        store.onChange = { [weak self] in self?.apply() }
        apply()
    }

    public func stop() {
        engine.stop()
        permissionTimer?.invalidate(); permissionTimer = nil
    }

    public func makeSettingsView() -> AnyView {
        AnyView(SnippetsSettingsView(store: store))
    }

    private func apply() {
        if store.values.enabled {
            engine.start()
            // 권한을 나중에 주면 그때 붙는다.
            if !engine.isRunning, permissionTimer == nil {
                permissionTimer = Timer.scheduledTimer(withTimeInterval: 3, repeats: true) { [weak self] timer in
                    MainActor.assumeIsolated {
                        guard let self else { timer.invalidate(); return }
                        self.engine.start()
                        if self.engine.isRunning { timer.invalidate(); self.permissionTimer = nil }
                    }
                }
            }
        } else {
            engine.stop()
            permissionTimer?.invalidate(); permissionTimer = nil
        }
    }
}

struct SnippetsSettingsView: View {
    @ObservedObject var store: SnippetStore
    @State private var newFolder = ""

    var body: some View {
        Form {
            Section {
                Toggle(isOn: $store.values.enabled) {
                    Text("약어를 치면 자동으로 바꾸기")
                    Text("어느 앱에서든 약어(예: ;thx)를 치면 바로 확장 문장으로 바뀝니다. 한글 입력 중에도 같은 키를 치면 알아봅니다 (;thx → 화면에는 ;솥 으로 보여도 바뀜). 암호 입력 칸에서는 동작하지 않습니다.")
                        .font(.caption).foregroundStyle(.secondary)
                }
            } footer: {
                Text("키 입력을 듣는 데 입력 모니터링, 약어를 지우고 붙여넣는 데 손쉬운 사용 권한이 필요합니다. 친 글자는 약어를 찾는 데만 잠깐 쓰고 저장하지 않으며, 붙여넣은 뒤 클립보드는 원래대로 돌려 둡니다.")
                    .font(.caption).foregroundStyle(.secondary)
            }

            Section {
                HStack(spacing: 6) {
                    ForEach(SnippetTemplate.variables, id: \.token) { v in
                        Text(v.token).font(.system(.caption, design: .monospaced))
                            .padding(.horizontal, 6).padding(.vertical, 2)
                            .background(.quaternary, in: RoundedRectangle(cornerRadius: 5))
                            .help(v.title)
                    }
                }
            } header: {
                Text("확장 문장에 넣을 수 있는 변수")
            } footer: {
                Text("예: '오늘은 {date} ({weekday}) 입니다' → 오늘은 2026-12-02 (수요일) 입니다. {clipboard} 는 바꾸는 순간의 클립보드 글로 채웁니다.")
                    .font(.caption).foregroundStyle(.secondary)
            }

            ForEach(folderSections, id: \.self) { folder in
                Section {
                    let items = store.values.snippets.filter { $0.folder == folder }
                    if items.isEmpty {
                        Text("스니펫 없음").foregroundStyle(.secondary)
                    }
                    ForEach(items) { snippet in
                        SnippetRow(store: store, snippet: snippet)
                    }
                    HStack {
                        Button { store.add(folder: folder) } label: { Label("스니펫 추가", systemImage: "plus") }
                        Spacer()
                        if let folder {
                            Button(role: .destructive) { store.removeFolder(folder) } label: { Text("폴더 지우기") }
                                .help("폴더만 지우고 안의 스니펫은 '폴더 없음'으로 옮깁니다")
                        }
                    }
                    .buttonStyle(.borderless)
                } header: {
                    Label(folder ?? "폴더 없음", systemImage: folder == nil ? "tray" : "folder")
                }
            }

            Section {
                HStack {
                    TextField("새 폴더 이름", text: $newFolder)
                    Button("폴더 추가") { store.addFolder(newFolder); newFolder = "" }
                        .disabled(newFolder.trimmingCharacters(in: .whitespaces).isEmpty)
                }
            }

            Section {
                LabeledContent("바꾸지 않을 앱") {
                    Button("앱 추가…") {
                        for url in AppBundle.chooseApplications(prompt: "제외") {
                            if let bid = AppBundle.bundleIdentifier(at: url), !store.values.excludedApps.contains(bid) {
                                store.values.excludedApps.append(bid)
                            }
                        }
                    }
                }
                ForEach(store.values.excludedApps, id: \.self) { bid in
                    HStack {
                        if let url = NSWorkspace.shared.urlForApplication(withBundleIdentifier: bid) {
                            Image(nsImage: NSWorkspace.shared.icon(forFile: url.path)).resizable().frame(width: 18, height: 18)
                            Text(AppCatalog.displayName(url))
                        } else {
                            Text(bid).foregroundStyle(.secondary)
                        }
                        Spacer()
                        Button { store.values.excludedApps.removeAll { $0 == bid } } label: { Image(systemName: "minus.circle") }
                            .buttonStyle(.borderless)
                    }
                }
            } header: {
                Text("앱별 제외")
            } footer: {
                Text("터미널·게임처럼 약어가 우연히 바뀌면 곤란한 앱을 넣어 두세요.").font(.caption).foregroundStyle(.secondary)
            }
        }
        .formStyle(.grouped)
    }

    /// 폴더들 + 폴더 없음(스니펫이 있을 때만).
    private var folderSections: [String?] {
        let named: [String?] = store.values.folders.map { $0 }
        let loose = store.values.snippets.contains { $0.folder == nil || !store.values.folders.contains($0.folder!) }
        return named + (loose || named.isEmpty ? [nil] : [])
    }
}

/// 스니펫 한 줄: 약어 · 확장 문장 · 폴더 · 켜기 · 지우기.
private struct SnippetRow: View {
    @ObservedObject var store: SnippetStore
    let snippet: Snippet

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack(spacing: 8) {
                TextField("약어", text: binding(\.abbreviation))
                    .font(.system(.body, design: .monospaced))
                    .frame(width: 120)
                    .textFieldStyle(.roundedBorder)
                Image(systemName: "arrow.right").foregroundStyle(.tertiary)
                TextField("확장 문장", text: binding(\.expansion), axis: .vertical)
                    .lineLimit(1...4)
                    .textFieldStyle(.roundedBorder)
                Toggle("", isOn: binding(\.enabled)).labelsHidden().toggleStyle(.switch).controlSize(.mini)
                Menu {
                    Picker("폴더", selection: binding(\.folder)) {
                        Text("폴더 없음").tag(String?.none)
                        ForEach(store.values.folders, id: \.self) { Text($0).tag(String?.some($0)) }
                    }
                    Divider()
                    Button("지우기", role: .destructive) { store.remove(snippet.id) }
                } label: { Image(systemName: "ellipsis.circle") }
                .menuStyle(.borderlessButton).fixedSize()
            }
            if !SnippetStore.isValidAbbreviation(snippet.abbreviation) {
                Label("약어는 공백 없이 2~24자의 영문·숫자·기호로 정해 주세요.", systemImage: "exclamationmark.triangle.fill")
                    .font(.caption).foregroundStyle(.orange)
            } else if store.isDuplicate(snippet) {
                Label("같은 약어가 여럿입니다. 위쪽 것이 쓰입니다.", systemImage: "exclamationmark.triangle.fill")
                    .font(.caption).foregroundStyle(.orange)
            }
        }
        .opacity(snippet.enabled ? 1 : 0.6)
    }

    private func binding<T>(_ keyPath: WritableKeyPath<Snippet, T>) -> Binding<T> {
        Binding(get: { (store.values.snippets.first { $0.id == snippet.id } ?? snippet)[keyPath: keyPath] },
                set: { value in
                    var s = store.values.snippets.first { $0.id == snippet.id } ?? snippet
                    s[keyPath: keyPath] = value
                    store.update(s)
                })
    }
}
