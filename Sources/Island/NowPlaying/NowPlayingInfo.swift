import Foundation

/// 지금 재생 중인 항목.
public struct NowPlayingInfo: Equatable, Sendable {
    public var title: String
    public var artist: String?
    public var album: String?
    /// 초.
    public var duration: Double?
    /// `timestamp` 시점의 재생 위치(초).
    public var elapsed: Double?
    public var timestamp: Date?
    public var playbackRate: Double
    public var isPlaying: Bool
    /// 재생 중인 앱 (예: com.spotify.client).
    public var bundleIdentifier: String?
    public var artworkData: Data?

    public init(title: String, artist: String? = nil, album: String? = nil, duration: Double? = nil, elapsed: Double? = nil,
                timestamp: Date? = nil, playbackRate: Double = 1, isPlaying: Bool, bundleIdentifier: String? = nil,
                artworkData: Data? = nil) {
        self.title = title; self.artist = artist; self.album = album; self.duration = duration
        self.elapsed = elapsed; self.timestamp = timestamp; self.playbackRate = playbackRate
        self.isPlaying = isPlaying; self.bundleIdentifier = bundleIdentifier; self.artworkData = artworkData
    }

    /// 지금 시점의 재생 위치 (재생 중이면 timestamp 이후 흐른 시간만큼 더한다).
    public func elapsed(at now: Date) -> Double? {
        guard var value = elapsed else { return nil }
        if isPlaying, let timestamp {
            value += now.timeIntervalSince(timestamp) * (playbackRate > 0 ? playbackRate : 1)
        }
        if let duration, duration > 0 { value = min(value, duration) }
        return max(0, value)
    }

    /// 곡이 바뀌었는지 판단하는 키.
    public var trackKey: String { [title, artist ?? "", album ?? ""].joined(separator: "\u{1f}") }

    /// "1:05" / "1:02:03"
    public static func formatTime(_ seconds: Double) -> String {
        let s = max(0, Int(seconds.rounded(.down)))
        return s >= 3600 ? String(format: "%d:%02d:%02d", s / 3600, s / 60 % 60, s % 60) : String(format: "%d:%02d", s / 60, s % 60)
    }
}

/// mediaremote-adapter `stream --micros` 출력(한 줄에 JSON 하나)을 해석한다.
///
/// 형식: `{"type":"data","diff":Bool,"payload":{...}}`
/// - diff=false 이면 payload 가 전체 상태, true 이면 바뀐 키만 (값이 null 이면 그 키 삭제).
/// - payload 가 비어 있으면 재생 중인 항목 없음.
public struct MediaRemoteStreamParser {
    public private(set) var state: [String: Any] = [:]

    public init() {}

    /// 한 줄을 반영하고 현재 정보를 돌려준다. 해석할 수 없는 줄이면 nil 이 아니라 기존 상태를 유지한다.
    @discardableResult
    public mutating func consume(line: String) -> NowPlayingInfo? {
        guard let data = line.data(using: .utf8),
              let object = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
              (object["type"] as? String) == "data",
              let payload = object["payload"] as? [String: Any] else { return Self.info(from: state) }
        if (object["diff"] as? Bool) == true {
            for (key, value) in payload {
                if value is NSNull { state.removeValue(forKey: key) } else { state[key] = value }
            }
        } else {
            state = payload.filter { !($0.value is NSNull) }
        }
        return Self.info(from: state)
    }

    /// `get --micros` 결과(딕셔너리) 또는 누적 상태 → 정보. title 이 없으면 nil.
    public static func info(from dict: [String: Any]) -> NowPlayingInfo? {
        guard let title = dict["title"] as? String, !title.isEmpty else { return nil }
        func double(_ key: String) -> Double? { (dict[key] as? NSNumber)?.doubleValue }
        let micros = 1_000_000.0
        let duration = double("durationMicros").map { $0 / micros } ?? double("duration")
        let elapsed = double("elapsedTimeMicros").map { $0 / micros } ?? double("elapsedTime")
        let timestamp = double("timestampEpochMicros").map { Date(timeIntervalSince1970: $0 / micros) }
        let artwork = (dict["artworkData"] as? String).flatMap { Data(base64Encoded: $0, options: .ignoreUnknownCharacters) }
        return NowPlayingInfo(
            title: title,
            artist: (dict["artist"] as? String).flatMap { $0.isEmpty ? nil : $0 },
            album: (dict["album"] as? String).flatMap { $0.isEmpty ? nil : $0 },
            duration: duration.flatMap { $0 > 0 ? $0 : nil },
            elapsed: elapsed,
            timestamp: timestamp,
            playbackRate: double("playbackRate") ?? 1,
            isPlaying: (dict["playing"] as? Bool) ?? false,
            bundleIdentifier: dict["bundleIdentifier"] as? String,
            artworkData: artwork)
    }
}

/// 재생 제어 명령 (MediaRemote 명령 번호와 같다).
public enum NowPlayingCommand: Int, Sendable {
    case play = 0, pause = 1, togglePlayPause = 2, nextTrack = 4, previousTrack = 5
}
