import AppKit
import Combine
import SwiftUI
import IsletCore

/// 다이내믹 아일랜드: 화면 상단 가운데(노치 없는 외장 모니터 포함)에 음악 컨트롤과 이벤트를 띄운다.
@MainActor
public final class IslandFeature: IsletFeature {
    public let id = "island"
    public let title = "아일랜드"
    public let systemImage = "capsule"

    public let settings: IslandSettings
    public let nowPlaying = NowPlayingCenter()
    private lazy var manager = IslandManager(settings: settings, nowPlaying: nowPlaying)
    private let power = PowerMonitor()
    private let bluetooth = BluetoothMonitor()
    private let volume = VolumeMonitor()
    private let brightness = BrightnessMonitor()
    private var eventObserver: NSObjectProtocol?
    private var cancellables: Set<AnyCancellable> = []

    public init(settings: IslandSettings? = nil) {
        self.settings = settings ?? IslandSettings()
    }

    public func start() {
        manager.start()
        settings.onChange = { [weak self] in self?.applySettings() }
        eventObserver = NotificationCenter.default.addObserver(forName: IsletEvents.notification, object: nil, queue: .main) { [weak self] note in
            guard let event = IsletEvents.event(from: note) else { return }
            MainActor.assumeIsolated { self?.manager.show(event) }
        }
        nowPlaying.onTrackChange = { info in
            IsletEvents.post(IsletEvent(kind: .music, symbol: "music.note", title: info.title, detail: info.artist))
        }
        nowPlaying.$info
            .map { $0?.isPlaying == true }
            .removeDuplicates()
            .receive(on: DispatchQueue.main)
            .sink { [weak self] _ in self?.manager.nowPlayingChanged() }
            .store(in: &cancellables)
        let post: (IsletEvent) -> Void = { IsletEvents.post($0) }
        power.onEvent = post
        bluetooth.onEvent = post
        volume.onEvent = post
        brightness.onEvent = post
        applySettings()
        power.start()
        bluetooth.start()
        volume.start()
    }

    public func stop() {
        manager.stop()
        nowPlaying.stop()
        power.stop(); bluetooth.stop(); volume.stop(); brightness.stop()
        if let eventObserver { NotificationCenter.default.removeObserver(eventObserver) }
        eventObserver = nil
        cancellables.removeAll()
    }

    public func makeSettingsView() -> AnyView {
        AnyView(IslandSettingsView(settings: settings, nowPlaying: nowPlaying))
    }

    private func applySettings() {
        if settings.values.showMusic { nowPlaying.start() } else { nowPlaying.stop() }
        // 밝기는 폴링이므로 표시할 때만 돌린다.
        if settings.shows(.brightness) { brightness.start() } else { brightness.stop() }
        manager.rebuild()
    }
}

struct IslandSettingsView: View {
    @ObservedObject var settings: IslandSettings
    @ObservedObject var nowPlaying: NowPlayingCenter
    @State private var screens: [(id: String, name: String, hasNotch: Bool)] = []

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text("맥북 내장(노치) 화면 상단 가운데에 노치를 감싸는 아일랜드를 띄웁니다. 마우스를 올리거나 클릭하면 음악 컨트롤이 펼쳐집니다. 외장 모니터는 기본으로 꺼져 있으며 아래에서 화면별로 켤 수 있습니다.")
                .foregroundStyle(.secondary)

            Form {
                Section("화면") {
                    ForEach(screens, id: \.id) { screen in
                        Toggle(isOn: Binding(get: { settings.isEnabled(screen: screen.id, hasNotch: screen.hasNotch) },
                                             set: { settings.setEnabled($0, screen: screen.id, hasNotch: screen.hasNotch) })) {
                            Label(screen.name, systemImage: screen.hasNotch ? "laptopcomputer" : "display")
                            Text(screen.hasNotch ? "노치 화면" : "노치 없음").font(.caption).foregroundStyle(.secondary)
                        }
                    }
                    Toggle(isOn: $settings.values.eventsOnMainScreenWithoutNotch) {
                        Text("노치 화면이 없을 때 이벤트만 주 모니터에 잠깐 표시")
                        Text("뚜껑을 닫고 외장 모니터만 쓸 때 볼륨·입력기 등 이벤트를 주 모니터 상단에 2초 정도 띄웁니다.")
                            .font(.caption).foregroundStyle(.secondary)
                    }
                    Picker("노치 없는 화면에서 위치", selection: $settings.values.placement) {
                        ForEach(IslandPlacement.allCases, id: \.self) { Text($0.title).tag($0) }
                    }
                    Toggle("전체화면 앱에서는 숨기기", isOn: $settings.values.hideInFullscreen)
                    Toggle("마우스를 올리면 펼치기 (끄면 클릭으로만)", isOn: $settings.values.expandOnHover)
                }
                Section("음악") {
                    Toggle("지금 재생 중 표시 · 컨트롤", isOn: $settings.values.showMusic)
                    LabeledContent("정보 출처", value: nowPlaying.backend.description)
                    if let info = nowPlaying.info {
                        LabeledContent("지금 재생 중", value: [info.title, info.artist].compactMap { $0 }.joined(separator: " — "))
                    }
                }
                Section("잠깐 표시할 이벤트") {
                    ForEach(IsletEvent.Kind.allCases.filter { $0 != .general }, id: \.self) { kind in
                        Toggle(kind.title, isOn: Binding(get: { settings.shows(kind) }, set: { settings.setShows($0, kind) }))
                    }
                    Button("테스트 이벤트 보내기") {
                        IsletEvents.post(IsletEvent(kind: .general, symbol: "sparkles", title: "Islet 아일랜드", detail: "이벤트가 이렇게 표시됩니다"))
                    }
                }
                Section {
                    Text("다른 앱의 시스템 알림(메시지·메일 등)은 macOS 가 가로채는 공개 API 를 제공하지 않아 표시하지 않습니다. Islet 자체 이벤트와 시스템 상태 변화만 표시합니다.")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
            }
            .formStyle(.grouped)
        }
        .padding(20)
        .onAppear(perform: reloadScreens)
        .onReceive(NotificationCenter.default.publisher(for: NSApplication.didChangeScreenParametersNotification)) { _ in reloadScreens() }
    }

    private func reloadScreens() {
        screens = IslandScreen.all().map { ($0.id, $0.name, $0.notchSize != nil) }
    }
}

#if DEBUG
public extension IslandFeature {
    /// 개발용 스냅샷: 노치 화면에서 펼친 아일랜드(지정한 탭)를 데스크톱 배경 위에 그린 뷰.
    func snapshotView(tab: IslandTab) -> AnyView {
        let geometry = IslandGeometry(screenFrame: CGRect(x: 0, y: 0, width: 1512, height: 982),
                                      notch: CGSize(width: 185, height: 32), menuBarHeight: 32, placement: .overMenuBar)
        let model = IslandViewModel(geometry: geometry, nowPlaying: nowPlaying)
        model.mode = .expanded
        model.tab = tab
        return AnyView(ZStack(alignment: .top) {
            LinearGradient(colors: [Color(nsColor: .controlAccentColor).opacity(0.35), Color(nsColor: .windowBackgroundColor)],
                           startPoint: .top, endPoint: .bottom)
            Rectangle().fill(.bar).frame(height: 32)
            IslandView(model: model).frame(height: geometry.size(for: .expanded).height + 10)
        })
    }
}
#endif
