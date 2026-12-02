import AppKit
import SwiftUI
import IsletCore

/// 잠자기 방지 (Amphetamine/Caffeine 대체). 메뉴바 메뉴에서 켜고 끈다.
@MainActor
public final class KeepAwakeFeature: NSObject, IsletFeature {
    public let id = "keepAwake"
    public let title = "잠자기 방지"
    public let systemImage = "cup.and.saucer"

    public let controller: KeepAwakeController

    public init(controller: KeepAwakeController? = nil) {
        self.controller = controller ?? KeepAwakeController()
        super.init()
        self.controller.onChange = { [weak self] in
            IsletFeatureStatus.post()
            guard let self else { return }
            let c = self.controller
            IsletEvents.post(IsletEvent(kind: .keepAwake,
                                        symbol: c.isActive ? "cup.and.saucer.fill" : "cup.and.saucer",
                                        title: c.isActive ? "잠자기 방지 켜짐" : "잠자기 방지 꺼짐",
                                        detail: c.isActive ? c.statusText : nil))
        }
    }

    public func stop() {
        controller.deactivate()
    }

    public var statusSymbol: String? {
        controller.isActive ? "cup.and.saucer.fill" : nil
    }

    public func makeSettingsView() -> AnyView {
        AnyView(KeepAwakeSettingsView(controller: controller))
    }

    public func makeMenuItems() -> [NSMenuItem] {
        let header = NSMenuItem(title: "잠자기 방지: \(controller.statusText)", action: nil, keyEquivalent: "")
        header.isEnabled = false

        var items = [header]
        for (index, option) in KeepAwakeController.durations.enumerated() {
            let item = NSMenuItem(title: "켜기 — \(option.title)", action: #selector(activateFromMenu(_:)), keyEquivalent: "")
            item.target = self
            item.tag = index
            item.indentationLevel = 1
            items.append(item)
        }
        if controller.isActive {
            let off = NSMenuItem(title: "끄기", action: #selector(deactivateFromMenu), keyEquivalent: "")
            off.target = self
            off.indentationLevel = 1
            items.append(off)
        }
        return items
    }

    @objc private func activateFromMenu(_ sender: NSMenuItem) {
        controller.activate(for: KeepAwakeController.durations[sender.tag].seconds)
    }

    @objc private func deactivateFromMenu() {
        controller.deactivate()
    }
}

struct KeepAwakeSettingsView: View {
    @ObservedObject var controller: KeepAwakeController

    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            Text("잠자기 방지").font(.title2.bold())
            Text("켜져 있는 동안 화면과 Mac 이 유휴 상태로 잠들지 않습니다. 메뉴바 메뉴에서도 켜고 끌 수 있고, 켜져 있으면 메뉴바 아이콘이 컵 모양으로 바뀝니다.")
                .foregroundStyle(.secondary)
            HStack {
                Image(systemName: controller.isActive ? "cup.and.saucer.fill" : "cup.and.saucer")
                Text(controller.statusText)
            }
            .font(.headline)
            HStack {
                ForEach(KeepAwakeController.durations, id: \.title) { option in
                    Button(option.title) { controller.activate(for: option.seconds) }
                }
                Button("끄기") { controller.deactivate() }
                    .disabled(!controller.isActive)
            }
            Text("뚜껑을 닫거나 직접 잠자기를 선택하면 잠듭니다. Islet 을 종료하면 자동으로 꺼집니다.")
                .font(.footnote)
                .foregroundStyle(.secondary)
            Spacer()
        }
        .padding(20)
        .frame(maxWidth: .infinity, alignment: .leading)
    }
}
