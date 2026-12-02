import Foundation
import IOKit.ps
import IsletCore

/// 전원 상태 스냅샷.
public struct PowerState: Equatable, Sendable {
    public var onACPower: Bool
    /// 0...100, 배터리가 없으면 nil.
    public var batteryPercent: Int?
    public var isCharging: Bool

    public init(onACPower: Bool, batteryPercent: Int?, isCharging: Bool) {
        self.onACPower = onACPower; self.batteryPercent = batteryPercent; self.isCharging = isCharging
    }

    static func current() -> PowerState {
        let info = IOPSCopyPowerSourcesInfo().takeRetainedValue()
        let type = IOPSGetProvidingPowerSourceType(info)?.takeUnretainedValue() as String?
        var percent: Int?
        var charging = false
        let list = IOPSCopyPowerSourcesList(info).takeRetainedValue() as [CFTypeRef]
        for source in list {
            guard let desc = IOPSGetPowerSourceDescription(info, source)?.takeUnretainedValue() as? [String: Any],
                  (desc[kIOPSTypeKey] as? String) == kIOPSInternalBatteryType else { continue }
            if let cur = desc[kIOPSCurrentCapacityKey] as? Int, let max = desc[kIOPSMaxCapacityKey] as? Int, max > 0 {
                percent = Int((Double(cur) / Double(max) * 100).rounded())
            }
            charging = desc[kIOPSIsChargingKey] as? Bool ?? false
        }
        return PowerState(onACPower: type == kIOPSACPowerValue, batteryPercent: percent, isCharging: charging)
    }
}

/// 이전 → 현재 전원 상태에서 알릴 이벤트를 고른다 (순수 로직).
public enum PowerEventDetector {
    /// 배터리 부족 경고 기준 (%).
    public static let lowThresholds = [20, 10, 5]

    public static func events(from old: PowerState, to new: PowerState) -> [IsletEvent] {
        var events: [IsletEvent] = []
        let percentText = new.batteryPercent.map { "\($0)%" }
        if !old.onACPower && new.onACPower {
            events.append(IsletEvent(kind: .power, symbol: "battery.100percent.bolt", title: "충전 연결됨",
                                     detail: percentText, progress: new.batteryPercent.map { Double($0) / 100 }))
        } else if old.onACPower && !new.onACPower {
            events.append(IsletEvent(kind: .power, symbol: "powerplug", title: "전원 분리됨 — 배터리 사용 중",
                                     detail: percentText, progress: new.batteryPercent.map { Double($0) / 100 }))
        }
        if !new.onACPower, let before = old.batteryPercent, let now = new.batteryPercent,
           let crossed = lowThresholds.first(where: { before > $0 && now <= $0 }) {
            events.append(IsletEvent(kind: .power, symbol: crossed <= 10 ? "battery.0percent" : "battery.25percent",
                                     title: "배터리 부족", detail: "\(now)% 남음 (\(crossed)% 이하)", progress: Double(now) / 100))
        }
        return events
    }
}

/// IOPowerSources 변경 알림 구독.
@MainActor
final class PowerMonitor {
    var onEvent: ((IsletEvent) -> Void)?
    private var source: CFRunLoopSource?
    private var last = PowerState.current()

    func start() {
        guard source == nil else { return }
        last = PowerState.current()
        let context = Unmanaged.passUnretained(self).toOpaque()
        guard let src = IOPSNotificationCreateRunLoopSource({ context in
            guard let context else { return }
            let monitor = Unmanaged<PowerMonitor>.fromOpaque(context).takeUnretainedValue()
            MainActor.assumeIsolated { monitor.changed() }
        }, context)?.takeRetainedValue() else { return }
        CFRunLoopAddSource(CFRunLoopGetMain(), src, .defaultMode)
        source = src
    }

    func stop() {
        if let source { CFRunLoopRemoveSource(CFRunLoopGetMain(), source, .defaultMode) }
        source = nil
    }

    private func changed() {
        let now = PowerState.current()
        PowerEventDetector.events(from: last, to: now).forEach { onEvent?($0) }
        last = now
    }
}
