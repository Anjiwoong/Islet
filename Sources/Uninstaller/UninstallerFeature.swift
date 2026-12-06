import SwiftUI
import UniformTypeIdentifiers
import IsletCore

/// 앱 삭제: 앱과 ~/Library 의 관련 파일을 찾아 휴지통으로 옮긴다.
@MainActor
public final class UninstallerFeature: IsletFeature {
    public let id = "uninstaller"
    public let title = "앱 삭제"
    public let systemImage = "trash"

    private let model = UninstallerModel()
    private let appList = AppListModel()

    public init() {}

    public func makeSettingsView() -> AnyView {
        AnyView(UninstallerView(model: model, appList: appList))
    }
}

struct UninstallerView: View {
    @ObservedObject var model: UninstallerModel
    @ObservedObject var appList: AppListModel
    @State private var isDropTargeted = false
    @State private var confirming = false

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text("앱과 ~/Library 에 남는 관련 파일(설정·캐시·컨테이너 등)을 찾아 체크한 항목만 휴지통으로 옮깁니다. 영구 삭제하지 않습니다.")
                .foregroundStyle(.secondary)

            if let app = model.app {
                header(app)
                content
            } else {
                AppListView(list: appList, isDropTargeted: isDropTargeted,
                            onSelect: { model.load(appURL: $0) }, onChooseOther: chooseApp)
            }
        }
        .padding(20)
        .onDrop(of: [.fileURL], isTargeted: $isDropTargeted, perform: handleDrop)
        .confirmationDialog("체크한 \(model.selected.count)개 항목을 휴지통으로 옮길까요?", isPresented: $confirming) {
            Button("휴지통으로 이동", role: .destructive) { model.moveSelectedToTrash() }
        } message: {
            Text(confirmationMessage)
        }
    }

    private func header(_ app: AppIdentity) -> some View {
        HStack(spacing: 12) {
            Image(nsImage: NSWorkspace.shared.icon(forFile: app.url.path)).resizable().frame(width: 48, height: 48)
            VStack(alignment: .leading, spacing: 2) {
                Text(app.names.first ?? app.url.lastPathComponent).font(.headline)
                Text(app.bundleIdentifier ?? "번들 ID 없음").font(.caption).foregroundStyle(.secondary)
                Text(app.url.path).font(.caption).foregroundStyle(.tertiary).lineLimit(1).truncationMode(.middle)
                if let link = app.linkURL {
                    Text("링크 \(displayPath(link)) 가 가리키는 앱입니다.")
                        .font(.caption).foregroundStyle(.tertiary).lineLimit(1).truncationMode(.middle)
                }
            }
            Spacer()
            Button("다른 앱…") { chooseApp() }
            Button("목록으로") { model.clear() }
        }
    }

    @ViewBuilder
    private var content: some View {
        if let refusal = model.refusal {
            Label(refusal.message, systemImage: "nosign")
                .foregroundStyle(.red)
                .frame(maxWidth: .infinity, maxHeight: .infinity)
        } else {
            List {
                if model.isScanning {
                    ProgressView("관련 파일을 찾는 중…")
                }
                ForEach(model.leftovers) { item in
                    Toggle(isOn: Binding(
                        get: { model.selected.contains(item.url) },
                        set: { on in if on { model.selected.insert(item.url) } else { model.selected.remove(item.url) } }
                    )) {
                        HStack {
                            Image(nsImage: NSWorkspace.shared.icon(forFile: item.url.path)).resizable().frame(width: 16, height: 16)
                            VStack(alignment: .leading, spacing: 1) {
                                Text(displayPath(item.url)).lineLimit(1).truncationMode(.middle)
                                if item.reason.mayBelongToOtherApp {
                                    Label("\(item.reason.rawValue) · 다른 앱 데이터일 수 있음 — 확인 후 체크하세요", systemImage: "exclamationmark.triangle.fill")
                                        .font(.caption2).foregroundStyle(.orange)
                                } else {
                                    Text(item.reason.rawValue).font(.caption2).foregroundStyle(.secondary)
                                }
                            }
                            Spacer()
                            Text(item.size.map(format) ?? "…").monospacedDigit().foregroundStyle(.secondary)
                            Button {
                                NSWorkspace.shared.activateFileViewerSelecting([item.url])
                            } label: { Image(systemName: "magnifyingglass") }
                                .buttonStyle(.borderless)
                                .help("Finder 에서 보기")
                        }
                    }
                }
            }
            .listStyle(.inset(alternatesRowBackgrounds: true))

            if let message = model.message {
                Text(message).font(.callout).foregroundStyle(.secondary)
            }
            HStack {
                if let running = model.runningApp {
                    Label("\(running.localizedName ?? "앱")이(가) 실행 중입니다", systemImage: "exclamationmark.triangle")
                        .foregroundStyle(.orange)
                    Button("종료") { model.quitRunningApp() }
                }
                Spacer()
                Text("선택 \(model.selected.count)개 · \(format(model.selectedSize))").monospacedDigit().foregroundStyle(.secondary)
                Button("휴지통으로 이동", role: .destructive) { confirming = true }
                    .disabled(model.selected.isEmpty || model.isScanning || model.isTrashing || model.runningApp != nil)
            }
        }
    }

    /// 확인 창 문구: 합계와 함께, 실제로 지울 앱 본체·링크 경로를 보여 준다.
    private var confirmationMessage: String {
        var lines = ["합계 \(format(model.selectedSize)). 휴지통에서 되살릴 수 있습니다."]
        if let app = model.app {
            if model.selected.contains(app.url) { lines.append("앱 본체: \(displayPath(app.url))") }
            if let link = app.linkURL, model.selected.contains(link) { lines.append("링크: \(displayPath(link))") }
        }
        return lines.joined(separator: "\n")
    }

    private func chooseApp() {
        if let url = AppBundle.chooseApplications(prompt: "선택").first { model.load(appURL: url) }
    }

    private func handleDrop(_ providers: [NSItemProvider]) -> Bool {
        guard let provider = providers.first(where: { $0.hasItemConformingToTypeIdentifier(UTType.fileURL.identifier) }) else { return false }
        _ = provider.loadObject(ofClass: URL.self) { url, _ in
            guard let url else { return }
            DispatchQueue.main.async { model.load(appURL: url) }
        }
        return true
    }

    private func displayPath(_ url: URL) -> String {
        let home = FileManager.default.homeDirectoryForCurrentUser.path
        return url.path.hasPrefix(home) ? "~" + url.path.dropFirst(home.count) : url.path
    }

    private func format(_ bytes: Int64) -> String {
        ByteCountFormatter.string(fromByteCount: bytes, countStyle: .file)
    }
}

/// 삭제할 수 있는 앱 목록 (앱 삭제 화면의 첫 화면).
struct AppListView: View {
    @ObservedObject var list: AppListModel
    var isDropTargeted: Bool
    var onSelect: (URL) -> Void
    var onChooseOther: () -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 8) {
                TextField("앱 이름 검색", text: $list.query)
                    .textFieldStyle(.roundedBorder)
                Picker("정렬", selection: $list.order) {
                    ForEach(UninstallableApps.SortOrder.allCases, id: \.self) { Text($0.title).tag($0) }
                }
                .pickerStyle(.segmented)
                .labelsHidden()
                .fixedSize()
                Button {
                    list.reload()
                } label: { Image(systemName: "arrow.clockwise") }
                    .help("목록 새로 고침")
            }

            ZStack {
                List {
                    ForEach(list.visibleApps) { app in
                        Button { onSelect(app.url) } label: { row(app) }
                            .buttonStyle(.plain)
                    }
                }
                .listStyle(.inset(alternatesRowBackgrounds: true))

                if list.isLoading {
                    ProgressView("앱 목록을 불러오는 중…")
                } else if list.visibleApps.isEmpty {
                    Text(list.query.trimmingCharacters(in: .whitespaces).isEmpty ? "삭제할 수 있는 앱이 없습니다." : "검색 결과가 없습니다.")
                        .foregroundStyle(.secondary)
                }
            }
            .overlay(RoundedRectangle(cornerRadius: 8)
                .strokeBorder(Color.accentColor, lineWidth: 2)
                .opacity(isDropTargeted ? 1 : 0))

            HStack {
                Image(systemName: "arrow.down.app").foregroundStyle(.secondary)
                Text("목록에 없는 앱은 여기에 끌어다 놓거나 직접 고르세요.").font(.callout).foregroundStyle(.secondary)
                Button("앱 선택…", action: onChooseOther)
                Spacer()
                Text(summary).font(.callout).monospacedDigit().foregroundStyle(.secondary)
            }
        }
        .onAppear { list.activate() }
        .onDisappear { list.deactivate() }
    }

    private func row(_ app: UninstallableApp) -> some View {
        HStack(spacing: 10) {
            Image(nsImage: NSWorkspace.shared.icon(forFile: app.path)).resizable().frame(width: 32, height: 32)
            VStack(alignment: .leading, spacing: 1) {
                Text(app.name).lineLimit(1)
                Text((app.version.map { "버전 \($0)" } ?? "버전 정보 없음") + (app.isLink ? " · 다른 위치를 가리키는 링크" : ""))
                    .font(.caption).foregroundStyle(.secondary)
            }
            Spacer()
            Text(app.size.map { ByteCountFormatter.string(fromByteCount: $0, countStyle: .file) } ?? "…")
                .monospacedDigit().foregroundStyle(.secondary)
            Image(systemName: "chevron.right").font(.caption).foregroundStyle(.tertiary)
        }
        .padding(.vertical, 2)
        .contentShape(Rectangle())
        .help(app.isLink ? "\(app.path)\n→ \(app.resolvedPath)" : app.path)
    }

    private var summary: String {
        let count = list.apps.count
        guard let total = list.totalSize else { return "앱 \(count)개" }
        return "앱 \(count)개 · \(ByteCountFormatter.string(fromByteCount: total, countStyle: .file))"
    }
}
