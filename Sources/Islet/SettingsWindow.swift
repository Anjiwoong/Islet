import AppKit
import SwiftUI
import IsletCore

/// 설정 창이 지금 보여 줄 페이지 (메뉴바 패널·아일랜드에서 특정 페이지로 열 때도 쓴다).
@MainActor
final class SettingsRouter: ObservableObject {
    @Published var selection: String?
}

/// 설정 창. 메뉴바 앱(LSUIElement)은 일반 앱처럼 활성화되지 않으므로
/// 창을 띄울 때 명시적으로 앱을 활성화한다.
@MainActor
final class SettingsWindowController: NSWindowController, NSWindowDelegate {
    let router = SettingsRouter()
    private var observing = false

    init(features: [IsletFeature]) {
        let window = NSWindow(
            contentRect: NSRect(x: 0, y: 0, width: 880, height: 600),
            styleMask: [.titled, .closable, .miniaturizable, .resizable, .fullSizeContentView],
            backing: .buffered,
            defer: false
        )
        window.title = "Islet 설정"
        window.titlebarAppearsTransparent = true
        window.isReleasedWhenClosed = false
        window.contentMinSize = NSSize(width: 760, height: 480)
        window.contentView = NSHostingView(rootView: SettingsRootView(features: features, router: router))
        window.center()
        window.setFrameAutosaveName("IsletSettingsWindow.v2")
        super.init(window: window)
        window.delegate = self
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError() }

    func show(page: String? = nil) {
        if let page { router.selection = page }
        // 창이 닫혀 있는 동안 설치·삭제한 앱도 바로 보이게 (바뀐 게 없으면 화면은 그대로).
        AppCatalogMonitor.shared.refresh()
        if !observing {
            observing = true
            PermissionMonitor.shared.beginObserving()
        }
        NSApp.activate()
        showWindow(nil)
        window?.makeKeyAndOrderFront(nil)
    }

    func windowWillClose(_ notification: Notification) {
        if observing {
            observing = false
            PermissionMonitor.shared.endObserving()
        }
    }
}

// MARK: - 사이드바 구성

/// 사이드바 묶음 (시스템 설정처럼 성격별로 나눔). 목록에 없는 기능은 마지막 묶음 뒤에 붙는다.
@MainActor
enum SettingsLayout {
    static let groups: [[String]] = [
        ["general"],
        ["apps", "search", "inputSource", "window", "appSwitcher"],
        ["uninstaller", "keepAwake", "keyboardClean", "clipboard", "snippets", "colorPicker", "appVolume", "microphone", "display"],
        ["island", "notchLayout", "menuBarLayout", "menuBarOrganizer"],
        ["screenshots", "downloads"],
    ]

    /// 사이드바 아이콘 바탕색.
    static func tint(for id: String) -> Color {
        switch id {
        case "general": Color(nsColor: .systemGray)
        case "apps": .blue
        case "inputSource": .indigo
        case "window": .green
        case "appSwitcher": .orange
        case "uninstaller": .red
        case "keepAwake": .brown
        case "keyboardClean": .teal
        case "clipboard": .purple
        case "island": Color(white: 0.12)
        case "notchLayout": Color(white: 0.3)
        case "menuBarLayout": .mint
        case "screenshots": .pink
        case "downloads": .blue
        case "menuBarOrganizer": .cyan
        case "appVolume": .pink
        case "snippets": .orange
        case "colorPicker": .mint
        case "microphone": .red
        case "display": .blue
        case "search": .indigo
        default: .gray
        }
    }

    static func sections(of features: [IsletFeature]) -> [[IsletFeature]] {
        let visible = features.filter { $0.showsInSettings }
        var used = Set<String>()
        var result: [[IsletFeature]] = groups.map { ids in
            ids.compactMap { id in
                guard let f = visible.first(where: { $0.id == id }) else { return nil }
                used.insert(id)
                return f
            }
        }
        let rest = visible.filter { !used.contains($0.id) }
        if !rest.isEmpty { result.append(rest) }
        return result.filter { !$0.isEmpty }
    }
}

/// 시스템 설정 사이드바처럼 색 사각형 안의 흰 아이콘.
struct SettingsIcon: View {
    let symbol: String
    let tint: Color
    var size: CGFloat = 20

    var body: some View {
        RoundedRectangle(cornerRadius: size * 0.26, style: .continuous)
            .fill(tint.gradient)
            .frame(width: size, height: size)
            .overlay(Image(systemName: symbol).font(.system(size: size * 0.56, weight: .semibold)).foregroundStyle(.white))
    }
}

struct SettingsRootView: View {
    let features: [IsletFeature]
    @ObservedObject var router: SettingsRouter
    @ObservedObject private var permissions = PermissionMonitor.shared

    var body: some View {
        NavigationSplitView {
            List(selection: $router.selection) {
                ForEach(Array(SettingsLayout.sections(of: features).enumerated()), id: \.offset) { _, section in
                    Section {
                        ForEach(section, id: \.id) { feature in
                            sidebarRow(feature).tag(feature.id)
                        }
                    }
                }
            }
            .navigationSplitViewColumnWidth(min: 200, ideal: 215, max: 260)
        } detail: {
            if let feature = features.first(where: { $0.id == router.selection }) {
                SettingsPage(feature: feature)
                    .id(feature.id)
            } else {
                Text("왼쪽에서 기능을 선택하세요.").foregroundStyle(.secondary)
            }
        }
        .onAppear { if router.selection == nil { router.selection = features.first?.id } }
    }

    private func sidebarRow(_ feature: IsletFeature) -> some View {
        HStack(spacing: 8) {
            SettingsIcon(symbol: feature.systemImage, tint: SettingsLayout.tint(for: feature.id))
            Text(feature.title)
            Spacer(minLength: 4)
            if !permissions.missing(feature.requiredPermissions).isEmpty {
                Circle().fill(.orange).frame(width: 7, height: 7)
                    .help("필요한 권한이 없습니다")
            }
        }
    }
}

/// 오른쪽 페이지: 제목 + 권한 칩, 빠진 권한 배너, 기능별 내용.
struct SettingsPage: View {
    let feature: IsletFeature
    @ObservedObject private var permissions = PermissionMonitor.shared

    var body: some View {
        let missing = permissions.missing(feature.requiredPermissions)
        VStack(alignment: .leading, spacing: 0) {
            HStack(alignment: .center, spacing: 10) {
                SettingsIcon(symbol: feature.systemImage, tint: SettingsLayout.tint(for: feature.id), size: 26)
                Text(feature.title).font(.title2.bold())
                Spacer()
                PermissionChip(required: feature.requiredPermissions, missing: missing)
            }
            .padding(.horizontal, 20)
            .padding(.top, 14)
            ForEach(missing, id: \.self) { permission in
                PermissionBanner(permission: permission)
                    .padding(.horizontal, 20)
                    .padding(.top, 10)
            }
            feature.makeSettingsView()
                .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
    }
}

/// 제목 오른쪽 권한 상태 칩: 필요 없음(회색) · 허용됨(초록) · n개 필요(주황).
struct PermissionChip: View {
    let required: [Permission]
    let missing: [Permission]

    var body: some View {
        let (text, symbol, color): (String, String, Color) =
            if required.isEmpty { ("권한 필요 없음", "checkmark", .secondary) }
            else if missing.isEmpty { ("권한 허용됨", "checkmark.circle.fill", .green) }
            else { ("권한 \(missing.count)개 필요", "exclamationmark.triangle.fill", .orange) }
        Label(text, systemImage: symbol)
            .font(.caption.weight(.medium))
            .foregroundStyle(color)
            .padding(.horizontal, 9)
            .padding(.vertical, 3)
            .background(color.opacity(required.isEmpty ? 0.12 : 0.14), in: Capsule())
            .help(required.map(\.title).joined(separator: ", "))
    }
}

/// 빠진 권한 하나를 알리는 상단 주황 배너 (버튼 하나: 시스템 설정 열기).
struct PermissionBanner: View {
    let permission: Permission

    var body: some View {
        HStack(spacing: 10) {
            Image(systemName: "exclamationmark.triangle.fill")
                .font(.title3)
                .foregroundStyle(.orange)
            VStack(alignment: .leading, spacing: 2) {
                Text("\(permission.title) 권한이 필요합니다").font(.callout.weight(.semibold))
                Text("시스템 설정 › 개인정보 보호 및 보안 › \(permission.title)에서 Islet 을 켜 주세요. 켜면 이 안내는 자동으로 사라집니다.")
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
            Spacer(minLength: 8)
            Button("시스템 설정 열기") {
                permission.request()
                permission.openSystemSettings()
            }
        }
        .padding(10)
        .background(Color.orange.opacity(0.13), in: RoundedRectangle(cornerRadius: 10, style: .continuous))
    }
}
