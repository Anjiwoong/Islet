import AppKit

/// MediaRemote 어댑터를 쓸 수 없을 때의 폴백: Apple Music·Spotify 를 AppleScript 로 1.5초마다 조회.
/// 처음 조회할 때 macOS 가 "Islet 이 Music/Spotify 를 제어하려고 합니다" 자동화 권한을 묻는다.
@MainActor
final class AppleScriptSource {
    var onUpdate: ((NowPlayingInfo?) -> Void)?

    private var timer: Timer?
    private let queue = DispatchQueue(label: "islet.island.applescript")
    private var activePlayer: Player?

    enum Player: String, CaseIterable {
        case spotify = "com.spotify.client"
        case music = "com.apple.Music"

        var appName: String { self == .spotify ? "Spotify" : "Music" }

        /// {제목, 아티스트, 앨범, 길이(초), 위치(초), 상태, 아트워크 URL}
        var queryScript: String {
            let duration = self == .spotify ? "(duration of t) / 1000" : "duration of t"
            let artwork = self == .spotify ? "artwork url of t" : "\"\""
            return """
            tell application "\(appName)"
                if player state is stopped then return {}
                set t to current track
                return {name of t, artist of t, album of t, \(duration), player position, player state as string, \(artwork)}
            end tell
            """
        }
    }

    func start() {
        guard timer == nil else { return }
        poll()
        timer = Timer.scheduledTimer(withTimeInterval: 1.5, repeats: true) { [weak self] _ in
            MainActor.assumeIsolated { self?.poll() }
        }
    }

    func stop() {
        timer?.invalidate()
        timer = nil
    }

    func send(_ command: NowPlayingCommand) {
        guard let player = activePlayer else { return }
        let verb = switch command {
        case .play: "play"
        case .pause: "pause"
        case .togglePlayPause: "playpause"
        case .nextTrack: "next track"
        case .previousTrack: "previous track"
        }
        execute("tell application \"\(player.appName)\" to \(verb)") { _ in }
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.3) { [weak self] in self?.poll() }
    }

    func seek(to seconds: Double) {
        guard let player = activePlayer else { return }
        execute("tell application \"\(player.appName)\" to set player position to \(seconds)") { _ in }
    }

    private func poll() {
        // 실행 중이 아닌 앱에 AppleScript 를 보내면 앱이 켜지므로 먼저 확인한다.
        let running = Player.allCases.filter { !NSRunningApplication.runningApplications(withBundleIdentifier: $0.rawValue).isEmpty }
        guard !running.isEmpty else { activePlayer = nil; onUpdate?(nil); return }
        var results: [(Player, NowPlayingInfo)] = []
        let group = DispatchGroup()
        for player in running {
            group.enter()
            execute(player.queryScript) { descriptor in
                if let descriptor, let info = Self.parse(descriptor, player: player) { results.append((player, info)) }
                group.leave()
            }
        }
        group.notify(queue: .main) { [weak self] in
            guard let self else { return }
            let chosen = results.first { $0.1.isPlaying } ?? results.first
            self.activePlayer = chosen?.0
            self.onUpdate?(chosen?.1)
        }
    }

    private func execute(_ source: String, completion: @escaping @MainActor (NSAppleEventDescriptor?) -> Void) {
        queue.async {
            var error: NSDictionary?
            let result = NSAppleScript(source: source)?.executeAndReturnError(&error)
            DispatchQueue.main.async { completion(error == nil ? result : nil) }
        }
    }

    nonisolated static func parse(_ d: NSAppleEventDescriptor, player: Player) -> NowPlayingInfo? {
        guard d.numberOfItems >= 6, let title = d.atIndex(1)?.stringValue, !title.isEmpty else { return nil }
        let state = d.atIndex(6)?.stringValue ?? ""
        let artworkURL = d.numberOfItems >= 7 ? d.atIndex(7)?.stringValue : nil
        var info = NowPlayingInfo(
            title: title,
            artist: d.atIndex(2)?.stringValue,
            album: d.atIndex(3)?.stringValue,
            duration: d.atIndex(4).map { $0.doubleValue },
            elapsed: d.atIndex(5).map { $0.doubleValue },
            timestamp: Date(),
            isPlaying: state == "playing" || state == "kPSP",
            bundleIdentifier: player.rawValue)
        if let artworkURL, let url = URL(string: artworkURL), url.scheme == "https" {
            info.artworkData = ArtworkCache.shared.data(for: url)
        }
        return info
    }
}

/// Spotify 아트워크 URL → 이미지 데이터 (한 번 받으면 재사용).
final class ArtworkCache: @unchecked Sendable {
    static let shared = ArtworkCache()
    private var cache: [URL: Data] = [:]
    private var loading: Set<URL> = []
    private let lock = NSLock()

    func data(for url: URL) -> Data? {
        lock.lock(); defer { lock.unlock() }
        if let data = cache[url] { return data }
        if !loading.contains(url) {
            loading.insert(url)
            URLSession.shared.dataTask(with: url) { [weak self] data, _, _ in
                guard let self else { return }
                self.lock.lock()
                if let data { self.cache = [url: data] } // 최근 한 장만 보관
                self.loading.remove(url)
                self.lock.unlock()
            }.resume()
        }
        return nil
    }
}
