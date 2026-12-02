import AppKit
import SwiftUI
import IsletCore

/// 앱별 볼륨: 재생 중인 앱마다 볼륨 슬라이더와 음소거. 펼친 아일랜드 음악 화면 아래와 메뉴바 패널 타일에서 연다.
@MainActor
public final class AppVolumeFeature: IsletFeature {
    public let id = "appVolume"
    public let title = "앱별 볼륨"
    public let systemImage = "speaker.wave.2.circle"
    public let model = AppVolumeModel()

    public init() {}

    public func start() {
        // 메뉴바 패널·아일랜드는 이 뷰를 받아 그린다 (모듈끼리 서로 모르게).
        QuickTools.shared.makeAppVolumeView = { [model] dark in AnyView(AppVolumeView(model: model, dark: dark)) }
    }

    public func stop() {
        model.stopAll()
    }

    public func makeSettingsView() -> AnyView {
        AnyView(AppVolumeSettingsView(model: model))
    }

    /// 시스템 설정 › 개인정보 보호 및 보안 › 화면 및 시스템 오디오 녹음.
    static func openAudioCaptureSettings() {
        if let url = URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_AudioCapture") {
            NSWorkspace.shared.open(url)
        }
    }
}

/// 재생 중인 앱 목록: 아이콘 · 이름 · 볼륨 슬라이더 · 음소거. 보이는 동안만 목록을 새로 읽는다.
public struct AppVolumeView: View {
    @ObservedObject var model: AppVolumeModel
    /// 아일랜드(검은 바탕)인지.
    let dark: Bool

    public init(model: AppVolumeModel, dark: Bool) {
        self.model = model
        self.dark = dark
    }

    public var body: some View {
        VStack(alignment: .leading, spacing: dark ? 4 : 6) {
            if model.apps.isEmpty {
                HStack(spacing: 8) {
                    Image(systemName: "speaker.slash").opacity(0.6)
                    Text("소리를 내는 앱이 없습니다").font(.system(size: dark ? 11.5 : 12)).opacity(0.7)
                }
                .frame(maxWidth: .infinity, minHeight: dark ? 40 : 34)
            } else {
                ForEach(model.apps) { app in row(app) }
            }
            if let error = model.lastError {
                Label(error, systemImage: "exclamationmark.triangle.fill").font(.caption2).foregroundStyle(.orange).lineLimit(1)
            } else if !model.silentTaps.isEmpty {
                Label("소리가 들어오지 않습니다. 시스템 오디오 녹음 권한을 확인하세요.", systemImage: "exclamationmark.triangle.fill")
                    .font(.caption2).foregroundStyle(.orange).lineLimit(1)
            }
        }
        .onAppear { model.retain() }
        .onDisappear { model.release() }
    }

    private func row(_ app: AppVolumeModel.App) -> some View {
        let muted = model.isMuted(app.id)
        let volume = model.volume(of: app.id)
        return HStack(spacing: 8) {
            Image(nsImage: NSWorkspace.shared.icon(forFile: app.appPath)).resizable().frame(width: dark ? 18 : 20, height: dark ? 18 : 20)
            Text(app.name).font(.system(size: dark ? 11.5 : 12.5, weight: .medium)).lineLimit(1)
                .frame(width: dark ? 92 : 86, alignment: .leading)
                .opacity(app.isPlaying ? 1 : 0.55)
            Slider(value: Binding(get: { Double(volume) }, set: { model.setVolume(Float($0), for: app.id) }), in: 0...1)
                .controlSize(.mini)
                .disabled(muted)
                .tint(dark ? .white : .accentColor)
            Text(muted ? "끔" : "\(Int((volume * 100).rounded()))%")
                .font(.system(size: 10.5, weight: .medium).monospacedDigit()).opacity(0.7)
                .frame(width: 32, alignment: .trailing)
            Button { model.toggleMute(app.id) } label: {
                Image(systemName: muted ? "speaker.slash.fill" : "speaker.wave.2.fill")
                    .font(.system(size: 11, weight: .semibold))
                    .foregroundStyle(muted ? Color.red : (dark ? Color.white.opacity(0.8) : Color.secondary))
                    .frame(width: 22, height: 22)
                    .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .help(muted ? "음소거 해제" : "음소거")
        }
        .padding(.horizontal, dark ? 8 : 0)
        .padding(.vertical, dark ? 3 : 0)
        .background(dark ? Color.white.opacity(0.08) : .clear, in: RoundedRectangle(cornerRadius: 9, style: .continuous))
    }
}

struct AppVolumeSettingsView: View {
    @ObservedObject var model: AppVolumeModel

    var body: some View {
        Form {
            Section {
                AppVolumeView(model: model, dark: false)
                HStack {
                    Spacer()
                    Button("모두 100% 로") { model.resetAll() }
                        .disabled(!model.hasAdjustments && model.muted.isEmpty)
                }
            } header: {
                Text("지금 소리를 내는 앱")
            } footer: {
                Text("볼륨을 100% 가 아닌 값으로 바꾸거나 음소거한 앱만 소리를 가로채 조절하고, 100% 로 돌리면 원래대로 돌아갑니다. 시스템 전체 볼륨과는 따로이며, 정한 값은 Islet 을 다시 시작하면 100% 로 돌아갑니다.")
                    .font(.caption).foregroundStyle(.secondary)
            }
            Section {
                Label("앱의 소리를 받아 볼륨을 바꿔 다시 내보내므로 '시스템 오디오 녹음' 권한이 필요합니다. 처음 볼륨을 바꿀 때 macOS 가 허용할지 묻습니다.", systemImage: "waveform")
                    .font(.callout)
                HStack {
                    Spacer()
                    Button("시스템 설정 열기") { AppVolumeFeature.openAudioCaptureSettings() }
                }
            } header: {
                Text("권한")
            } footer: {
                Text("시스템 설정 › 개인정보 보호 및 보안 › 화면 및 시스템 오디오 녹음 › '시스템 오디오 녹음 전용'에서 Islet 을 켭니다. 받은 소리는 저장하거나 보내지 않고 바로 스피커로 내보냅니다. 펼친 아일랜드 음악 화면 오른쪽 아래 버튼이나 메뉴바 패널의 '앱별 볼륨' 타일에서도 열 수 있습니다.")
                    .font(.caption).foregroundStyle(.secondary)
            }
        }
        .formStyle(.grouped)
    }
}
