import Darwin
import Foundation
import IOKit.ps
import SwiftUI

/// CPU · 메모리 · 네트워크 속도 · 디스크 · 배터리 상태 측정.
///
/// 보는 화면(펼친 아일랜드의 '시스템' 화면, 메뉴바 패널의 '시스템 상태')이 열려 있을 때만 1초마다 잰다.
/// 화면이 `retain()` 하고 닫히면 `release()` 하며, 아무도 보고 있지 않으면 타이머를 멈춰 평소 자원을 쓰지 않는다.
@MainActor
public final class SystemStatsMonitor: ObservableObject {
    public static let shared = SystemStatsMonitor()

    public struct Snapshot: Equatable, Sendable {
        /// 0...1
        public var cpu: Double = 0
        public var memoryUsed: UInt64 = 0
        public var memoryTotal: UInt64 = 0
        /// 초당 바이트.
        public var download: Double = 0
        public var upload: Double = 0
        public var diskFree: Int64 = 0
        public var diskTotal: Int64 = 0
        /// 0...1, 배터리가 없으면 nil.
        public var battery: Double?
        public var charging = false
        public var onACPower = false
        /// 남은 시간(분), 계산 중이면 nil.
        public var batteryMinutes: Int?

        public var memoryFraction: Double { memoryTotal > 0 ? Double(memoryUsed) / Double(memoryTotal) : 0 }
        public var diskUsedFraction: Double { diskTotal > 0 ? Double(diskTotal - diskFree) / Double(diskTotal) : 0 }
    }

    @Published public private(set) var current = Snapshot()
    /// 최근 60초 기록 (작은 그래프).
    @Published public private(set) var cpuHistory: [Double] = []
    @Published public private(set) var memoryHistory: [Double] = []
    @Published public private(set) var downloadHistory: [Double] = []
    @Published public private(set) var uploadHistory: [Double] = []
    /// 지금 보고 있는 화면 수 (0 이면 측정하지 않음).
    public private(set) var watchers = 0
    public var isSampling: Bool { timer != nil }

    public static let historyLength = 60
    private var timer: Timer?
    private var lastCPU: host_cpu_load_info?
    private var lastNet: (rx: UInt64, tx: UInt64, at: Date)?
    private var tick = 0

    public init() {}

    /// 화면이 열릴 때. 처음 보는 화면이면 측정을 시작한다.
    public func retain() {
        watchers += 1
        guard timer == nil else { return }
        lastCPU = nil
        lastNet = nil
        sample()
        timer = Timer.scheduledTimer(withTimeInterval: 1, repeats: true) { [weak self] _ in
            MainActor.assumeIsolated { self?.sample() }
        }
    }

    /// 화면이 닫힐 때. 마지막 화면이 닫히면 측정을 멈춘다.
    public func release() {
        watchers = max(0, watchers - 1)
        guard watchers == 0 else { return }
        timer?.invalidate()
        timer = nil
    }

    private func sample() {
        var s = current
        if let cpu = Self.readCPU() {
            if let last = lastCPU { s.cpu = Self.cpuUsage(from: last, to: cpu) }
            lastCPU = cpu
        }
        (s.memoryUsed, s.memoryTotal) = Self.readMemory()
        let now = Date()
        if let net = Self.readNetworkBytes() {
            if let last = lastNet {
                let dt = max(0.2, now.timeIntervalSince(last.at))
                s.download = Self.rate(from: last.rx, to: net.rx, seconds: dt)
                s.upload = Self.rate(from: last.tx, to: net.tx, seconds: dt)
            }
            lastNet = (net.rx, net.tx, now)
        }
        // 디스크·배터리는 자주 바뀌지 않으니 5초마다.
        if tick % 5 == 0 {
            if let disk = Self.readDisk() { (s.diskFree, s.diskTotal) = disk }
            let power = Self.readBattery()
            s.battery = power.level
            s.charging = power.charging
            s.onACPower = power.onAC
            s.batteryMinutes = power.minutes
        }
        tick += 1
        current = s
        Self.push(&cpuHistory, s.cpu)
        Self.push(&memoryHistory, s.memoryFraction)
        Self.push(&downloadHistory, s.download)
        Self.push(&uploadHistory, s.upload)
    }

    static func push(_ list: inout [Double], _ value: Double) {
        list.append(value)
        if list.count > historyLength { list.removeFirst(list.count - historyLength) }
    }

    // MARK: 순수 계산 (테스트 대상)

    /// 두 시점의 CPU 틱 → 사용률 (0...1).
    nonisolated static func cpuUsage(from a: host_cpu_load_info, to b: host_cpu_load_info) -> Double {
        func d(_ x: UInt32, _ y: UInt32) -> Double { Double(y &- x) }
        let user = d(a.cpu_ticks.0, b.cpu_ticks.0), system = d(a.cpu_ticks.1, b.cpu_ticks.1)
        let idle = d(a.cpu_ticks.2, b.cpu_ticks.2), nice = d(a.cpu_ticks.3, b.cpu_ticks.3)
        let total = user + system + idle + nice
        return total > 0 ? min(1, max(0, (user + system + nice) / total)) : 0
    }

    /// 누적 바이트 차이 → 초당 바이트 (카운터가 되돌아가면 0).
    nonisolated static func rate(from a: UInt64, to b: UInt64, seconds: Double) -> Double {
        b >= a && seconds > 0 ? Double(b - a) / seconds : 0
    }

    /// "1.2 MB/s" 같은 속도 표시.
    nonisolated public static func formatRate(_ bytesPerSecond: Double) -> String {
        formatBytes(bytesPerSecond) + "/s"
    }

    nonisolated public static func formatBytes(_ bytes: Double) -> String {
        let units = ["B", "KB", "MB", "GB", "TB"]
        var v = max(0, bytes), i = 0
        while v >= 1000 && i < units.count - 1 { v /= 1000; i += 1 }
        return i == 0 ? "\(Int(v)) B" : String(format: v >= 100 ? "%.0f %@" : "%.1f %@", v, units[i])
    }

    // MARK: 시스템 읽기

    nonisolated static func readCPU() -> host_cpu_load_info? {
        var info = host_cpu_load_info()
        var count = mach_msg_type_number_t(MemoryLayout<host_cpu_load_info>.stride / MemoryLayout<integer_t>.stride)
        let result = withUnsafeMutablePointer(to: &info) {
            $0.withMemoryRebound(to: integer_t.self, capacity: Int(count)) { host_statistics(mach_host_self(), HOST_CPU_LOAD_INFO, $0, &count) }
        }
        return result == KERN_SUCCESS ? info : nil
    }

    /// 사용 중 메모리 = 앱(활성+비활성 일부 대신 내부) + 고정 + 압축. 활성 상태 보기와 비슷한 값.
    nonisolated static func readMemory() -> (used: UInt64, total: UInt64) {
        var stats = vm_statistics64()
        var count = mach_msg_type_number_t(MemoryLayout<vm_statistics64>.stride / MemoryLayout<integer_t>.stride)
        let result = withUnsafeMutablePointer(to: &stats) {
            $0.withMemoryRebound(to: integer_t.self, capacity: Int(count)) { host_statistics64(mach_host_self(), HOST_VM_INFO64, $0, &count) }
        }
        let total = ProcessInfo.processInfo.physicalMemory
        guard result == KERN_SUCCESS else { return (0, total) }
        let page = UInt64(vm_kernel_page_size)
        let app = UInt64(stats.internal_page_count) - UInt64(stats.purgeable_count)
        let used = (app + UInt64(stats.wire_count) + UInt64(stats.compressor_page_count)) * page
        return (min(used, total), total)
    }

    /// 루프백을 뺀 모든 인터페이스의 누적 받은·보낸 바이트.
    nonisolated static func readNetworkBytes() -> (rx: UInt64, tx: UInt64)? {
        var addrs: UnsafeMutablePointer<ifaddrs>?
        guard getifaddrs(&addrs) == 0, let first = addrs else { return nil }
        defer { freeifaddrs(addrs) }
        var rx: UInt64 = 0, tx: UInt64 = 0
        var ptr: UnsafeMutablePointer<ifaddrs>? = first
        while let p = ptr {
            let ifa = p.pointee
            if let addr = ifa.ifa_addr, addr.pointee.sa_family == UInt8(AF_LINK),
               (ifa.ifa_flags & UInt32(IFF_LOOPBACK)) == 0, let data = ifa.ifa_data {
                let d = data.assumingMemoryBound(to: if_data.self).pointee
                rx += UInt64(d.ifi_ibytes)
                tx += UInt64(d.ifi_obytes)
            }
            ptr = ifa.ifa_next
        }
        return (rx, tx)
    }

    nonisolated static func readDisk() -> (free: Int64, total: Int64)? {
        let url = URL(fileURLWithPath: "/")
        guard let values = try? url.resourceValues(forKeys: [.volumeAvailableCapacityForImportantUsageKey, .volumeTotalCapacityKey]),
              let free = values.volumeAvailableCapacityForImportantUsage, let total = values.volumeTotalCapacity else { return nil }
        return (free, Int64(total))
    }

    nonisolated static func readBattery() -> (level: Double?, charging: Bool, onAC: Bool, minutes: Int?) {
        guard let info = IOPSCopyPowerSourcesInfo()?.takeRetainedValue(),
              let list = IOPSCopyPowerSourcesList(info)?.takeRetainedValue() as? [CFTypeRef] else { return (nil, false, false, nil) }
        for source in list {
            guard let desc = IOPSGetPowerSourceDescription(info, source)?.takeUnretainedValue() as? [String: Any],
                  (desc[kIOPSTypeKey] as? String) == kIOPSInternalBatteryType,
                  let current = desc[kIOPSCurrentCapacityKey] as? Int, let max = desc[kIOPSMaxCapacityKey] as? Int, max > 0 else { continue }
            let charging = desc[kIOPSIsChargingKey] as? Bool ?? false
            let onAC = (desc[kIOPSPowerSourceStateKey] as? String) == kIOPSACPowerValue
            let key = charging ? kIOPSTimeToFullChargeKey : kIOPSTimeToEmptyKey
            let minutes = (desc[key] as? Int).flatMap { $0 > 0 ? $0 : nil }
            return (Double(current) / Double(max), charging, onAC, minutes)
        }
        return (nil, false, false, nil)
    }
}

// MARK: - 화면

/// 시스템 상태 카드들 (CPU · 메모리 · 네트워크 · 디스크 · 배터리, 작은 그래프).
/// 보이는 동안만 측정한다 (onAppear → retain, onDisappear → release).
public struct SystemStatsView: View {
    public enum Style { case island, panel }
    @ObservedObject var monitor: SystemStatsMonitor
    let style: Style

    @MainActor
    public init(monitor: SystemStatsMonitor? = nil, style: Style) {
        self.monitor = monitor ?? .shared
        self.style = style
    }

    public var body: some View {
        let s = monitor.current
        Group {
            if style == .island {
                HStack(spacing: 6) { cards(s) }
            } else {
                VStack(spacing: 6) {
                    HStack(spacing: 6) { cpuCard(s); memoryCard(s) }
                    HStack(spacing: 6) { networkCard(s); diskCard(s) }
                    batteryCard(s)
                }
            }
        }
        .onAppear { monitor.retain() }
        .onDisappear { monitor.release() }
    }

    @ViewBuilder
    private func cards(_ s: SystemStatsMonitor.Snapshot) -> some View {
        cpuCard(s); memoryCard(s); networkCard(s); diskCard(s); batteryCard(s)
    }

    private func cpuCard(_ s: SystemStatsMonitor.Snapshot) -> some View {
        StatCard(style: style, symbol: "cpu", title: "CPU", value: "\(Int((s.cpu * 100).rounded()))%", tint: .green) {
            Sparkline(values: monitor.cpuHistory, maxValue: 1, tint: .green)
        }
    }

    private func memoryCard(_ s: SystemStatsMonitor.Snapshot) -> some View {
        StatCard(style: style, symbol: "memorychip", title: "메모리",
                 value: String(format: "%.1f/%.0fGB", Double(s.memoryUsed) / 1_073_741_824, Double(s.memoryTotal) / 1_073_741_824), tint: .blue) {
            Sparkline(values: monitor.memoryHistory, maxValue: 1, tint: .blue)
        }
    }

    private func networkCard(_ s: SystemStatsMonitor.Snapshot) -> some View {
        let peak = max(1, (monitor.downloadHistory + monitor.uploadHistory).max() ?? 1)
        return StatCard(style: style, symbol: "arrow.up.arrow.down", title: "네트워크",
                        value: "↓\(SystemStatsMonitor.formatRate(s.download))", detail: "↑\(SystemStatsMonitor.formatRate(s.upload))", tint: .cyan) {
            ZStack {
                Sparkline(values: monitor.downloadHistory, maxValue: peak, tint: .cyan)
                Sparkline(values: monitor.uploadHistory, maxValue: peak, tint: .orange, filled: false)
            }
        }
    }

    private func diskCard(_ s: SystemStatsMonitor.Snapshot) -> some View {
        StatCard(style: style, symbol: "internaldrive", title: "디스크",
                 value: "\(SystemStatsMonitor.formatBytes(Double(s.diskFree))) 남음", tint: .purple) {
            Meter(fraction: s.diskUsedFraction, tint: .purple)
        }
    }

    private func batteryCard(_ s: SystemStatsMonitor.Snapshot) -> some View {
        let level = s.battery ?? 0
        let state = s.battery == nil ? "배터리 없음"
            : s.charging ? "충전 중" + (s.batteryMinutes.map { " · \($0 / 60):\(String(format: "%02d", $0 % 60))" } ?? "")
            : s.onACPower ? "전원 연결됨"
            : (s.batteryMinutes.map { "\($0 / 60)시간 \($0 % 60)분 남음" } ?? "배터리 사용 중")
        return StatCard(style: style, symbol: s.charging ? "battery.100.bolt" : "battery.75", title: "배터리",
                        value: s.battery == nil ? "—" : "\(Int((level * 100).rounded()))%", detail: state,
                        tint: level < 0.2 && s.battery != nil && !s.charging ? .red : .yellow) {
            Meter(fraction: level, tint: level < 0.2 && !s.charging ? .red : .green)
        }
    }
}

private struct StatCard<Graph: View>: View {
    let style: SystemStatsView.Style
    let symbol: String
    let title: String
    let value: String
    var detail: String? = nil
    let tint: Color
    @ViewBuilder var graph: Graph

    var body: some View {
        let island = style == .island
        VStack(alignment: .leading, spacing: island ? 2 : 3) {
            HStack(spacing: 4) {
                Image(systemName: symbol).font(.system(size: island ? 9.5 : 10.5, weight: .semibold)).foregroundStyle(tint)
                Text(title).font(.system(size: island ? 10 : 11, weight: .medium)).opacity(0.7)
            }
            Text(value).font(.system(size: island ? 11.5 : 13, weight: .semibold).monospacedDigit()).lineLimit(1).minimumScaleFactor(0.7)
            if let detail {
                Text(detail).font(.system(size: island ? 9.5 : 10.5).monospacedDigit()).opacity(0.6).lineLimit(1).minimumScaleFactor(0.7)
            }
            Spacer(minLength: 0)
            graph.frame(height: island ? 16 : 20)
        }
        .padding(island ? 7 : 8)
        .frame(maxWidth: .infinity, maxHeight: island ? .infinity : nil, alignment: .leading)
        .background(island ? AnyShapeStyle(Color.white.opacity(0.09)) : AnyShapeStyle(.background.opacity(0.55)),
                    in: RoundedRectangle(cornerRadius: island ? 11 : 10, style: .continuous))
    }
}

/// 작은 선 그래프.
struct Sparkline: View {
    let values: [Double]
    let maxValue: Double
    let tint: Color
    var filled = true

    var body: some View {
        GeometryReader { geo in
            let n = SystemStatsMonitor.historyLength
            let step = geo.size.width / CGFloat(max(1, n - 1))
            let offset = CGFloat(n - values.count) * step
            let points = values.enumerated().map { i, v in
                CGPoint(x: offset + CGFloat(i) * step, y: geo.size.height * (1 - CGFloat(min(1, max(0, v / maxValue)))))
            }
            ZStack {
                if filled, let first = points.first, let last = points.last {
                    Path { p in
                        p.move(to: CGPoint(x: first.x, y: geo.size.height))
                        points.forEach { p.addLine(to: $0) }
                        p.addLine(to: CGPoint(x: last.x, y: geo.size.height))
                        p.closeSubpath()
                    }
                    .fill(tint.opacity(0.22))
                }
                Path { p in
                    guard let first = points.first else { return }
                    p.move(to: first)
                    points.dropFirst().forEach { p.addLine(to: $0) }
                }
                .stroke(tint, style: StrokeStyle(lineWidth: 1.3, lineJoin: .round))
            }
        }
    }
}

/// 가로 막대 (디스크 사용·배터리).
struct Meter: View {
    let fraction: Double
    let tint: Color

    var body: some View {
        GeometryReader { geo in
            ZStack(alignment: .leading) {
                Capsule().fill(Color.primary.opacity(0.15))
                Capsule().fill(tint).frame(width: geo.size.width * min(1, max(0, fraction)))
            }
            .frame(height: 5)
            .frame(maxHeight: .infinity, alignment: .bottom)
        }
    }
}
