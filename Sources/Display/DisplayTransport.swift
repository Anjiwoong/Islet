import Foundation

/// 디스플레이가 연결된 방식: Mac 쪽 출력(Upstream)과 모니터 쪽 입력(Downstream).
/// 예: USB-C(DisplayPort) 출력을 HDMI 어댑터로 바꿔 연결하면 Upstream "DP", Downstream "HDMI".
public struct DisplayTransport: Hashable, Sendable {
    public var upstream: String
    public var downstream: String

    public init(upstream: String, downstream: String) {
        self.upstream = upstream
        self.downstream = downstream
    }

    /// 레지스트리의 "Transport" 값({"Upstream"="DP","Downstream"="HDMI"})을 읽는다. 둘 중 하나라도 없으면 nil.
    public init?(registryValue: Any?) {
        guard let dict = registryValue as? [String: Any],
              let up = dict["Upstream"] as? String, let down = dict["Downstream"] as? String,
              !up.isEmpty, !down.isEmpty else { return nil }
        self.init(upstream: up, downstream: down)
    }

    /// DisplayPort 출력을 HDMI 로 바꿔 연결 (USB-C–HDMI 어댑터).
    public var isDisplayPortToHDMI: Bool {
        upstream.uppercased() == "DP" && downstream.uppercased() == "HDMI"
    }

    /// 프레임버퍼 하나: 레지스트리의 "EDID UUID" 와 "Transport".
    public struct RegistryEntry: Sendable {
        public var edidUUID: String
        public var transport: DisplayTransport?

        public init(edidUUID: String, transport: DisplayTransport?) {
            self.edidUUID = edidUUID
            self.transport = transport
        }
    }

    /// "25CE0032-…" 의 앞 8자리(제조사 4자리 + 제품 번호 4자리, 제품 번호는 바이트 순서가 뒤집혀 있다)가
    /// 이 디스플레이의 제조사·제품 번호와 맞는지.
    static func edidUUID(_ uuid: String, matchesVendor vendor: UInt32, model: UInt32) -> Bool {
        let hex = Array(uuid.prefix(8))
        guard hex.count == 8, let v = UInt32(String(hex[0..<4]), radix: 16),
              let p = UInt32(String(hex[4..<8]), radix: 16) else { return false }
        let product = ((p & 0xFF) << 8) | (p >> 8)
        return v == vendor && product == model
    }

    /// 레지스트리 항목들에서 이 디스플레이(제조사·제품 번호)의 연결 방식을 찾는다.
    /// 확실할 때만 돌려준다: 맞는 항목이 없거나, 같은 모델이 여럿인데 연결 방식이 서로 다르면 nil.
    public static func find(vendor: UInt32, model: UInt32, in entries: [RegistryEntry]) -> DisplayTransport? {
        guard vendor != 0 || model != 0 else { return nil }
        let matches = entries.filter { edidUUID($0.edidUUID, matchesVendor: vendor, model: model) }
        guard let first = matches.first?.transport,
              matches.allSatisfy({ $0.transport == first }) else { return nil }
        return first
    }
}

extension DisplayModeCatalog {
    /// 어댑터 때문에 높은 해상도의 주사율이 묶여 있는 것으로 보이는지:
    /// DP→HDMI 변환 연결이고, 가장 높은 해상도(픽셀 수)의 최대 주사율이 30Hz 이하이며, 그보다 높은 주사율이 다른 해상도에 있다.
    public static func isLimitedByHDMIAdapter(_ modes: [DisplayMode], transport: DisplayTransport?) -> Bool {
        guard transport?.isDisplayPortToHDMI == true,
              let largest = modes.max(by: { $0.pixelWidth * $0.pixelHeight < $1.pixelWidth * $1.pixelHeight }) else { return false }
        let topRate = modes.filter { $0.pixelWidth == largest.pixelWidth && $0.pixelHeight == largest.pixelHeight }
            .map(\.refreshKey).max() ?? 0
        guard topRate > 0, topRate <= 3000 else { return false }
        return modes.contains { $0.refreshKey > topRate }
    }
}
