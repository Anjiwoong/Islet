import SwiftUI
import UniformTypeIdentifiers
import IsletCore

/// 앱 삭제 (AppCleaner 대체): 앱과 ~/Library 의 관련 파일을 찾아 휴지통으로 옮긴다.
@MainActor
public final class UninstallerFeature: IsletFeature {
    public let id = "uninstaller"
    public let title = "앱 삭제"
    public let systemImage = "trash"

    private let model = UninstallerModel()

    public init() {}

    public func makeSettingsView() -> AnyView {
        AnyView(UninstallerView(model: model))
    }
}

struct UninstallerView: View {
    @ObservedObject var model: UninstallerModel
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
                dropZone
            }
        }
        .padding(20)
        .onDrop(of: [.fileURL], isTargeted: $isDropTargeted, perform: handleDrop)
        .confirmationDialog("체크한 \(model.selected.count)개 항목을 휴지통으로 옮길까요?", isPresented: $confirming) {
            Button("휴지통으로 이동", role: .destructive) { model.moveSelectedToTrash() }
        } message: {
            Text("합계 \(format(model.selectedSize)). 휴지통에서 되살릴 수 있습니다.")
        }
    }

    private var dropZone: some View {
        VStack(spacing: 12) {
            Image(systemName: "arrow.down.app").font(.system(size: 40)).foregroundStyle(.secondary)
            Text("삭제할 앱(.app)을 여기에 끌어다 놓거나").foregroundStyle(.secondary)
            Button("앱 선택…") { chooseApp() }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(RoundedRectangle(cornerRadius: 12)
            .strokeBorder(style: StrokeStyle(lineWidth: 2, dash: [6]))
            .foregroundStyle(isDropTargeted ? Color.accentColor : .secondary.opacity(0.4)))
    }

    private func header(_ app: AppIdentity) -> some View {
        HStack(spacing: 12) {
            Image(nsImage: NSWorkspace.shared.icon(forFile: app.url.path)).resizable().frame(width: 48, height: 48)
            VStack(alignment: .leading, spacing: 2) {
                Text(app.names.first ?? app.url.lastPathComponent).font(.headline)
                Text(app.bundleIdentifier ?? "번들 ID 없음").font(.caption).foregroundStyle(.secondary)
                Text(app.url.path).font(.caption).foregroundStyle(.tertiary).lineLimit(1).truncationMode(.middle)
            }
            Spacer()
            Button("다른 앱…") { chooseApp() }
            Button("닫기") { model.clear() }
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
