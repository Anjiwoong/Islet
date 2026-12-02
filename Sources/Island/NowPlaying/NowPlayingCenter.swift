import AppKit
import IsletCore

/// 지금 재생 중 정보의 단일 창구. MediaRemote 어댑터를 우선 쓰고, 안 되면 AppleScript 로 폴백한다.
@MainActor
public final class NowPlayingCenter: ObservableObject {
    public enum Backend: Equatable {
        case none
        case mediaRemoteAdapter
        case appleScript(reason: String)

        public var description: String {
            switch self {
            case .none: "꺼짐"
            case .mediaRemoteAdapter: "시스템 Now Playing (MediaRemote 어댑터)"
            case .appleScript(let reason): "음악 앱 AppleScript 대체 경로 — \(reason)"
            }
        }
    }

    @Published public private(set) var info: NowPlayingInfo?
    @Published public private(set) var artwork: NSImage?
    @Published public private(set) var backend: Backend = .none
    /// 곡이 바뀌었을 때 (새 곡 정보).
    public var onTrackChange: ((NowPlayingInfo) -> Void)?

    private var adapter: MediaRemoteAdapterSource?
    private var appleScript: AppleScriptSource?
    private var lastTrackKey: String?
    private var lastArtworkData: Data?

    public init() {}

    public func start() {
        guard backend == .none else { return }
        if let location = MediaRemoteAdapterSource.locate() {
            let source = MediaRemoteAdapterSource(location: location)
            source.onUpdate = { [weak self] in self?.update($0) }
            source.onFailure = { [weak self] reason in self?.fallBack(reason: reason) }
            adapter = source
            backend = .mediaRemoteAdapter
            source.start()
        } else {
            fallBack(reason: "어댑터 파일을 찾을 수 없음")
        }
    }

    public func stop() {
        adapter?.stop(); adapter = nil
        appleScript?.stop(); appleScript = nil
        backend = .none
        info = nil
        artwork = nil
    }

    public func send(_ command: NowPlayingCommand) {
        if let adapter { adapter.send(command) } else { appleScript?.send(command) }
        // 즉시 반응하도록 화면 상태를 먼저 바꾼다.
        if command == .togglePlayPause, var current = info {
            current.elapsed = current.elapsed(at: Date())
            current.timestamp = Date()
            current.isPlaying.toggle()
            info = current
        }
    }

    public func seek(to seconds: Double) {
        if let adapter { adapter.seek(to: seconds) } else { appleScript?.seek(to: seconds) }
        if var current = info {
            current.elapsed = seconds
            current.timestamp = Date()
            info = current
        }
    }

    private func fallBack(reason: String) {
        adapter?.stop(); adapter = nil
        IsletLog.island.info("MediaRemote 어댑터 사용 불가, AppleScript 폴백: \(reason, privacy: .public)")
        let source = AppleScriptSource()
        source.onUpdate = { [weak self] in self?.update($0) }
        appleScript = source
        backend = .appleScript(reason: reason)
        source.start()
    }

    private func update(_ new: NowPlayingInfo?) {
        if new != info { info = new }
        if let data = new?.artworkData, data != lastArtworkData {
            lastArtworkData = data
            artwork = NSImage(data: data)
        } else if new == nil || (new?.artworkData == nil && new?.trackKey != lastTrackKey) {
            lastArtworkData = nil
            artwork = nil
        }
        if let new, new.trackKey != lastTrackKey {
            let isFirst = lastTrackKey == nil
            lastTrackKey = new.trackKey
            if !isFirst && new.isPlaying { onTrackChange?(new) }
        }
    }
}

#if DEBUG
extension NowPlayingCenter {
    /// 개발용 스냅샷에서 가짜 재생 정보를 넣는다.
    public func setPreview(_ info: NowPlayingInfo?) { self.info = info }
}
#endif
