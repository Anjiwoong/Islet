import AppKit
import SwiftUI
import IsletCore

/// 잠자기 방지: 정한 시간 동안 맥과 화면이 잠들지 않게 한다. 메뉴바 메뉴에서 켜고 끈다.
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
        Form {
            Section {
                HStack(spacing: 14) {
                    RoundedRectangle(cornerRadius: 11, style: .continuous)
                        .fill(controller.isActive ? Color.orange.gradient : Color.gray.opacity(0.35).gradient)
                        .frame(width: 44, height: 44)
                        .overlay(Image(systemName: controller.isActive ? "cup.and.saucer.fill" : "cup.and.saucer")
                            .font(.system(size: 21, weight: .semibold)).foregroundStyle(.white))
                    VStack(alignment: .leading, spacing: 3) {
                        TimelineView(.periodic(from: .now, by: 1)) { context in
                            Text(KeepAwakeController.headline(isActive: controller.isActive, endDate: controller.endDate, now: context.date))
                                .font(.headline).monospacedDigit()
                        }
                        Text(controller.isActive
                             ? (controller.endDate.map { "\($0.formatted(date: .omitted, time: .shortened)) 에 자동으로 꺼집니다." } ?? "직접 끌 때까지 켜져 있습니다.")
                             : "켜 두는 동안 화면과 Mac 이 유휴 상태로 잠들지 않습니다.")
                            .font(.caption).foregroundStyle(.secondary)
                    }
                    Spacer()
                    Toggle("", isOn: Binding(get: { controller.isActive },
                                             set: { if $0 { controller.activate(for: nil) } else { controller.deactivate() } }))
                        .toggleStyle(.switch).labelsHidden()
                }
                .padding(.vertical, 4)
            }
            Section("시간") {
                HStack {
                    ForEach(KeepAwakeController.durations, id: \.title) { option in
                        Button(option.title) { controller.activate(for: option.seconds) }
                    }
                    Spacer()
                }
                Text("메뉴바 패널과 아일랜드 도구 탭에서도 같은 시간으로 켤 수 있습니다. 켜져 있으면 메뉴바 아이콘이 채워진 캡슐로 바뀝니다.")
                    .font(.caption).foregroundStyle(.secondary)
            }
            Section {
                Text("뚜껑을 닫거나 직접 잠자기를 선택하면 잠듭니다. Islet 을 종료하면 자동으로 꺼집니다.")
                    .font(.caption).foregroundStyle(.secondary)
            }
        }
        .formStyle(.grouped)
    }
}
