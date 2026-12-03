import AppKit
import SwiftUI
import IsletCore

/// 설정 '스크린샷' 페이지. 스크린샷 감시·표시는 아일랜드 기능이 하고, 이 페이지는 그 설정을 바꾼다.
@MainActor
public final class ScreenshotsFeature: IsletFeature {
    public let id = "screenshots"
    public let title = "스크린샷"
    public let systemImage = "camera.viewfinder"
    private let island: IslandFeature

    public init(island: IslandFeature) {
        self.island = island
    }

    public func makeSettingsView() -> AnyView {
        AnyView(ScreenshotsSettingsView(settings: island.settings, store: island.screenshots))
    }
}

struct ScreenshotsSettingsView: View {
    @ObservedObject var settings: IslandSettings
    @ObservedObject var store: ScreenshotStore

    var body: some View {
        Form {
            Section {
                Toggle(isOn: $settings.values.screenshotsEnabled) {
                    Text("새 스크린샷을 노치에 미리보기")
                    Text("⇧⌘3 · ⇧⌘4 · ⇧⌘5 로 찍으면 노치 양옆 날개에 썸네일이 잠깐 보입니다. 누르면 펼쳐져 크게 보기·복사·Finder 에서 보기·삭제를 할 수 있고, 미리보기를 끌어 다른 앱에 바로 놓을 수 있습니다.")
                        .font(.caption).foregroundStyle(.secondary)
                }
                if settings.values.screenshotsEnabled {
                    LabeledContent("감시하는 폴더") {
                        HStack {
                            Text(displayPath(store.folder ?? ScreenshotStore.systemLocation()))
                                .foregroundStyle(.secondary).lineLimit(1).truncationMode(.middle)
                            Button("열기") { NSWorkspace.shared.open(store.folder ?? ScreenshotStore.systemLocation()) }
                        }
                    }
                    if !store.folderAccessible {
                        VStack(alignment: .leading, spacing: 6) {
                            Label("스크린샷 폴더에 접근할 수 없습니다.", systemImage: "exclamationmark.triangle.fill")
                                .foregroundStyle(.orange)
                            Text("시스템 설정 › 개인정보 보호 및 보안 › 파일 및 폴더 에서 Islet 의 '데스크탑 폴더'(또는 저장 위치의 폴더)를 켜세요. 30초 안에 다시 시도합니다.")
                                .font(.caption).foregroundStyle(.secondary)
                            Button("시스템 설정 열기") {
                                if let url = URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_FilesAndFolders") {
                                    NSWorkspace.shared.open(url)
                                }
                            }
                        }
                    }
                    Picker("펼친 아일랜드에 모아 둘 개수", selection: $settings.values.screenshotKeepCount) {
                        ForEach(IslandSettings.Values.screenshotKeepChoices, id: \.self) { Text("최근 \($0)장").tag($0) }
                    }
                    LabeledContent("모아 둔 스크린샷") {
                        HStack {
                            Text("\(store.shots.count)장").monospacedDigit()
                            Button("목록 비우기") { store.clear() }.disabled(store.shots.isEmpty)
                        }
                    }
                }
            } footer: {
                Text("저장 위치는 시스템 스크린샷 설정(⇧⌘5 › 옵션 › 저장 위치)을 그대로 따릅니다. 파일은 옮기거나 고치지 않으며, 목록에서 비워도 파일은 남습니다. '삭제'는 휴지통으로 옮깁니다. 클립보드로만 찍은 스크린샷은 파일이 없어 표시되지 않습니다.")
                    .font(.caption).foregroundStyle(.secondary)
            }
            if !store.shots.isEmpty {
                Section("최근 스크린샷") {
                    ScrollView(.horizontal, showsIndicators: false) {
                        HStack(spacing: 8) {
                            ForEach(store.shots) { shot in
                                Button { ScreenshotViewer.shared.show(shot, store: store) } label: {
                                    Group {
                                        if let image = ScreenshotStore.thumbnail(for: shot.path) {
                                            Image(nsImage: image).resizable().aspectRatio(contentMode: .fill)
                                        } else {
                                            Image(systemName: "photo")
                                        }
                                    }
                                    .frame(width: 112, height: 70)
                                    .clipShape(RoundedRectangle(cornerRadius: 8, style: .continuous))
                                    .overlay(RoundedRectangle(cornerRadius: 8, style: .continuous).strokeBorder(.separator, lineWidth: 0.5))
                                }
                                .buttonStyle(.plain)
                                .help(shot.name)
                            }
                        }
                    }
                }
            }
        }
        .formStyle(.grouped)
    }

    private func displayPath(_ url: URL) -> String {
        url.path.replacingOccurrences(of: FileManager.default.homeDirectoryForCurrentUser.path, with: "~")
    }
}
