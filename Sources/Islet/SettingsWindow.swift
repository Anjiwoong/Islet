import AppKit
import SwiftUI
import IsletCore

/// 설정 창. 메뉴바 앱(LSUIElement)은 일반 앱처럼 활성화되지 않으므로
/// 창을 띄울 때 명시적으로 앱을 활성화한다.
@MainActor
final class SettingsWindowController: NSWindowController, NSWindowDelegate {
    init(features: [IsletFeature]) {
        let window = NSWindow(
            contentRect: NSRect(x: 0, y: 0, width: 760, height: 500),
            styleMask: [.titled, .closable, .miniaturizable, .resizable, .fullSizeContentView],
            backing: .buffered,
            defer: false
        )
        window.title = "Islet 설정"
        window.isReleasedWhenClosed = false
        window.contentMinSize = NSSize(width: 640, height: 400)
        window.contentView = NSHostingView(rootView: SettingsRootView(features: features))
        window.center()
        window.setFrameAutosaveName("IsletSettingsWindow")
        super.init(window: window)
        window.delegate = self
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError() }

    func show() {
        NSApp.activate()
        showWindow(nil)
        window?.makeKeyAndOrderFront(nil)
    }
}

struct SettingsRootView: View {
    let features: [IsletFeature]
    @State private var selection: String?

    var body: some View {
        NavigationSplitView {
            List(features, id: \.id, selection: $selection) { feature in
                Label {
                    HStack {
                        Text(feature.title)
                        if !feature.isImplemented {
                            Spacer()
                            Text("준비 중").font(.caption2).foregroundStyle(.tertiary)
                        }
                    }
                } icon: {
                    Image(systemName: feature.systemImage)
                }
                .tag(feature.id)
            }
            .navigationSplitViewColumnWidth(min: 180, ideal: 200)
        } detail: {
            if let feature = features.first(where: { $0.id == selection }) {
                feature.makeSettingsView()
                    .id(feature.id)
            } else {
                Text("왼쪽에서 기능을 선택하세요.").foregroundStyle(.secondary)
            }
        }
        .onAppear { if selection == nil { selection = features.first?.id } }
    }
}
