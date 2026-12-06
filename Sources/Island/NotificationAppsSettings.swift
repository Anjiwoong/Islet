import AppKit
import SwiftUI
import UniformTypeIdentifiers
import IsletCore

/// 설정 › 아일랜드 › 다른 앱 알림: 알림을 받을 앱 (모든 앱·제외 목록 / 고른 앱만·허용 목록).
struct NotificationAppRows: View {
    @ObservedObject var settings: IslandSettings
    @ObservedObject var inbox: NotificationInbox
    @State private var showsPicker = false

    private var mode: NotificationAppFilterMode { settings.values.notificationAppFilter }
    private var list: [String] {
        mode == .all ? settings.values.excludedNotificationApps : settings.values.allowedNotificationApps
    }

    var body: some View {
        Group {
            Picker(selection: $settings.values.notificationAppFilter) {
                ForEach(NotificationAppFilterMode.allCases, id: \.self) { Text($0.title).tag($0) }
            } label: {
                Text("알림을 받을 앱")
                Text(mode == .all
                     ? "모든 앱의 알림을 받고, 고른 앱만 뺍니다."
                     : "고른 앱의 알림만 받습니다. 보낸 앱을 알 수 없는 알림도 띄우지 않습니다.")
                    .font(.caption).foregroundStyle(.secondary)
            }
            LabeledContent(mode == .all ? "알림을 받지 않는 앱" : "알림을 받는 앱") {
                HStack {
                    Text("\(list.count)개").monospacedDigit().foregroundStyle(.secondary)
                    Button("앱 고르기…") { showsPicker = true }
                }
            }
            if NotificationAppFilter.blocksEverything(settings.values) {
                Label("고른 앱이 없어 지금은 아무 알림도 아일랜드에 뜨지 않습니다. '앱 고르기…' 에서 알림을 받을 앱을 체크하세요.",
                      systemImage: "exclamationmark.triangle.fill")
                    .font(.callout)
                    .foregroundStyle(.orange)
            }
            ForEach(list, id: \.self) { bid in
                HStack {
                    NotificationAppLabel(bundleIdentifier: bid, name: nil, path: nil)
                    Spacer()
                    Button {
                        setListed(bid, false)
                    } label: { Image(systemName: "minus.circle") }
                        .buttonStyle(.borderless)
                        .help("목록에서 빼기")
                }
            }
        }
        .sheet(isPresented: $showsPicker) {
            NotificationAppPickerSheet(settings: settings, inbox: inbox)
        }
    }

    private func setListed(_ bid: String, _ on: Bool) {
        if mode == .all {
            settings.values.excludedNotificationApps = NotificationAppPicker.toggled(settings.values.excludedNotificationApps, bid, on: on)
        } else {
            settings.values.allowedNotificationApps = NotificationAppPicker.toggled(settings.values.allowedNotificationApps, bid, on: on)
        }
    }
}

/// 앱 아이콘과 이름 한 줄.
struct NotificationAppLabel: View {
    let bundleIdentifier: String
    let name: String?
    let path: String?

    var body: some View {
        let url = path.map { URL(fileURLWithPath: $0) } ?? NSWorkspace.shared.urlForApplication(withBundleIdentifier: bundleIdentifier)
        HStack(spacing: 8) {
            Image(nsImage: url.map { NSWorkspace.shared.icon(forFile: $0.path) } ?? NSWorkspace.shared.icon(for: .application))
                .resizable().frame(width: 18, height: 18)
            Text(name ?? url.map(AppCatalog.displayName) ?? bundleIdentifier).lineLimit(1)
            if url == nil {
                Text("설치돼 있지 않음").font(.caption).foregroundStyle(.secondary)
            }
        }
        .help(bundleIdentifier)
    }
}

/// 체크해서 알림 받을 앱을 고르는 창. 체크한 앱 = 알림을 받는 앱 (두 방식 모두 같은 뜻).
struct NotificationAppPickerSheet: View {
    @ObservedObject var settings: IslandSettings
    @ObservedObject var inbox: NotificationInbox
    @Environment(\.dismiss) private var dismiss
    @State private var installed: [InstalledApp] = []
    @State private var loaded = false
    @State private var observation: AppCatalogObservation?
    @State private var query = ""

    private var mode: NotificationAppFilterMode { settings.values.notificationAppFilter }

    private var sections: NotificationAppPicker.Sections {
        let listed = mode == .all ? settings.values.excludedNotificationApps : settings.values.allowedNotificationApps
        return NotificationAppPicker.sections(installed: installed, recent: inbox.items, listed: listed, query: query,
                                              hidden: Set([Bundle.main.bundleIdentifier].compactMap { $0 }))
    }

    var body: some View {
        let sections = sections
        VStack(alignment: .leading, spacing: 10) {
            Text("알림을 받을 앱").font(.headline)
            Picker("방식", selection: $settings.values.notificationAppFilter) {
                ForEach(NotificationAppFilterMode.allCases, id: \.self) { Text($0.title).tag($0) }
            }
            .pickerStyle(.segmented)
            .labelsHidden()
            Text(mode == .all
                 ? "체크를 끈 앱의 알림은 아일랜드에 뜨지 않습니다. 새로 설치한 앱은 자동으로 체크돼 있습니다."
                 : "체크한 앱의 알림만 아일랜드에 뜹니다. 새로 설치한 앱은 체크해야 알림이 뜹니다.")
                .font(.callout).foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)
            if NotificationAppFilter.blocksEverything(settings.values) {
                Label("체크한 앱이 없어 지금은 아무 알림도 뜨지 않습니다.", systemImage: "exclamationmark.triangle.fill")
                    .font(.callout).foregroundStyle(.orange)
            }
            HStack(spacing: 8) {
                TextField("앱 이름 검색", text: $query).textFieldStyle(.roundedBorder)
                Button {
                    AppCatalogMonitor.shared.refresh()
                } label: { Image(systemName: "arrow.clockwise") }
                    .help("목록 새로 고침")
            }
            ZStack {
                List {
                    if !sections.recent.isEmpty {
                        Section("최근 알림") {
                            ForEach(sections.recent) { row($0) }
                        }
                    }
                    if !sections.others.isEmpty {
                        Section(sections.recent.isEmpty ? "모든 앱" : "다른 앱") {
                            ForEach(sections.others) { row($0) }
                        }
                    }
                }
                .listStyle(.inset(alternatesRowBackgrounds: true))
                if !loaded && installed.isEmpty {
                    ProgressView("앱 목록을 불러오는 중…")
                } else if sections.recent.isEmpty && sections.others.isEmpty {
                    Text("검색 결과가 없습니다.").foregroundStyle(.secondary)
                }
            }
            HStack {
                Button("목록에 없는 앱 직접 고르기…") { chooseOther() }
                Spacer()
                Button("완료") { dismiss() }
                    .keyboardShortcut(.defaultAction)
            }
        }
        .padding(16)
        .frame(width: 460, height: 560)
        .onAppear {
            guard observation == nil else { return }
            observation = AppCatalogMonitor.shared.observe { apps in
                installed = apps
                loaded = true
            }
        }
        .onDisappear {
            observation?.cancel()
            observation = nil
        }
    }

    private func row(_ entry: NotificationAppPicker.Entry) -> some View {
        Toggle(isOn: Binding(get: { receives(entry.bundleIdentifier) },
                             set: { setReceives(entry.bundleIdentifier, $0) })) {
            NotificationAppLabel(bundleIdentifier: entry.bundleIdentifier, name: entry.name, path: entry.path)
        }
        .toggleStyle(.checkbox)
    }

    private func receives(_ bid: String) -> Bool {
        NotificationAppFilter.allows(bundleIdentifier: bid, settings: settings.values)
    }

    private func setReceives(_ bid: String, _ on: Bool) {
        if mode == .all {
            settings.values.excludedNotificationApps = NotificationAppPicker.toggled(settings.values.excludedNotificationApps, bid, on: !on)
        } else {
            settings.values.allowedNotificationApps = NotificationAppPicker.toggled(settings.values.allowedNotificationApps, bid, on: on)
        }
    }

    /// 파일 패널로 고른 앱: '모든 앱' 이면 알림을 받지 않을 앱으로, '고른 앱만' 이면 받을 앱으로 넣는다.
    private func chooseOther() {
        for url in AppBundle.chooseApplications(prompt: mode == .all ? "제외" : "추가") {
            guard let bid = AppBundle.bundleIdentifier(at: url) else { continue }
            setReceives(bid, mode != .all)
        }
    }
}
