import AppKit
import SwiftUI
import IsletCore

/// 설정 '받은 파일' 페이지. 다운로드 폴더 감시·표시는 아일랜드 기능이 하고, 이 페이지는 그 설정을 바꾼다.
@MainActor
public final class DownloadsFeature: IsletFeature {
    public let id = "downloads"
    public let title = "받은 파일"
    public let systemImage = "arrow.down.circle"
    private let island: IslandFeature

    public init(island: IslandFeature) {
        self.island = island
    }

    public func makeSettingsView() -> AnyView {
        AnyView(DownloadsSettingsView(settings: island.settings, store: island.downloads))
    }
}

struct DownloadsSettingsView: View {
    @ObservedObject var settings: IslandSettings
    @ObservedObject var store: DownloadsStore

    var body: some View {
        Form {
            Section {
                Toggle(isOn: $settings.values.downloadsEnabled) {
                    Text("새로 받은 파일을 노치에서 바로 집기")
                    Text("다운로드 폴더에 파일을 다 받으면 노치 날개에 아이콘과 이름이 잠깐 보입니다. 아이콘을 끌어 메신저·메일 등 다른 앱에 바로 놓거나, 눌러서 펼친 '받은 파일' 화면에서 보관함에 담을 수 있습니다.")
                        .font(.caption).foregroundStyle(.secondary)
                }
                if settings.values.downloadsEnabled {
                    LabeledContent("감시하는 폴더") {
                        HStack {
                            Text(displayPath(store.folder ?? DownloadsStore.defaultFolder))
                                .foregroundStyle(.secondary).lineLimit(1).truncationMode(.middle)
                            Button("열기") { store.openFolder() }
                        }
                    }
                    if !store.folderAccessible {
                        VStack(alignment: .leading, spacing: 6) {
                            Label("다운로드 폴더에 접근할 수 없습니다.", systemImage: "exclamationmark.triangle.fill")
                                .foregroundStyle(.orange)
                            Text("시스템 설정 › 개인정보 보호 및 보안 › 파일 및 폴더 에서 Islet 의 '다운로드 폴더'를 켠 뒤, 이 설정을 껐다 켜세요.")
                                .font(.caption).foregroundStyle(.secondary)
                            Button("시스템 설정 열기") {
                                if let url = URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_FilesAndFolders") {
                                    NSWorkspace.shared.open(url)
                                }
                            }
                        }
                    }
                    Picker("펼친 아일랜드에 모아 둘 개수", selection: $settings.values.downloadsKeepCount) {
                        ForEach(IslandSettings.Values.downloadsKeepChoices, id: \.self) { Text("최근 \($0)개").tag($0) }
                    }
                    LabeledContent("모아 둔 파일") {
                        HStack {
                            Text("\(store.items.count)개").monospacedDigit()
                            Button("목록 비우기") { store.clear() }.disabled(store.items.isEmpty)
                        }
                    }
                }
            } footer: {
                Text("처음 켜면 macOS 가 'Islet 이 다운로드 폴더의 파일에 접근하려고 합니다' 라고 한 번 묻습니다. 허용해야 동작하며, 파일 이름만 보고 내용은 읽지 않습니다. 받는 중인 임시 파일(.download · .crdownload · .part)은 다 받을 때까지 기다리고, 압축을 풀어 여러 개가 한꺼번에 생기면 묶어서 한 번만 알립니다. 파일은 옮기거나 고치지 않으며 목록에서 비워도 파일은 남습니다.")
                    .font(.caption).foregroundStyle(.secondary)
            }
        }
        .formStyle(.grouped)
    }

    private func displayPath(_ url: URL) -> String {
        url.path.replacingOccurrences(of: FileManager.default.homeDirectoryForCurrentUser.path, with: "~")
    }
}
