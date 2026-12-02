import Foundation

/// `/usr/bin/perl mediaremote-adapter.pl <framework> stream` 프로세스를 띄워 지금 재생 중 정보를 받는다.
/// (macOS 15.4+ 에서 막힌 MediaRemote 를 우회하는 방식 — ThirdParty/mediaremote-adapter 참고)
@MainActor
final class MediaRemoteAdapterSource {
    struct Location: Equatable {
        let script: URL
        let framework: URL
    }

    var onUpdate: ((NowPlayingInfo?) -> Void)?
    /// 프로세스가 오류로 끝났을 때 (다시 띄우지 말고 폴백하라는 뜻).
    var onFailure: ((String) -> Void)?

    private let location: Location
    private var process: Process?
    private var parser = MediaRemoteStreamParser()
    private var buffer = Data()
    private var stderrText = ""
    private var stopping = false
    private var restartCount = 0

    init(location: Location) {
        self.location = location
    }

    /// 앱 번들(Contents/Resources/MediaRemoteAdapter) → 환경변수 → 개발 중 저장소의 build.noindex/MediaRemoteAdapter 순서로 찾는다.
    static func locate() -> Location? {
        var candidates: [URL] = []
        if let resources = Bundle.main.resourceURL { candidates.append(resources.appendingPathComponent("MediaRemoteAdapter")) }
        if let env = ProcessInfo.processInfo.environment["ISLET_MEDIAREMOTE_ADAPTER_DIR"] { candidates.append(URL(fileURLWithPath: env)) }
        var dir = Bundle.main.executableURL?.deletingLastPathComponent()
        for _ in 0..<6 {
            guard let current = dir else { break }
            candidates.append(current.appendingPathComponent("build.noindex/MediaRemoteAdapter"))
            dir = current.deletingLastPathComponent()
        }
        for base in candidates {
            let location = Location(script: base.appendingPathComponent("mediaremote-adapter.pl"),
                                    framework: base.appendingPathComponent("MediaRemoteAdapter.framework"))
            if FileManager.default.fileExists(atPath: location.script.path),
               FileManager.default.fileExists(atPath: location.framework.path) {
                return location
            }
        }
        return nil
    }

    func start() {
        guard process == nil else { return }
        stopping = false
        parser = MediaRemoteStreamParser()
        buffer.removeAll()
        stderrText = ""

        let process = Process()
        process.executableURL = URL(fileURLWithPath: "/usr/bin/perl")
        process.arguments = [location.script.path, location.framework.path, "stream", "--micros", "--debounce=150"]
        let out = Pipe(), err = Pipe()
        process.standardOutput = out
        process.standardError = err
        out.fileHandleForReading.readabilityHandler = { [weak self] handle in
            let data = handle.availableData
            guard !data.isEmpty else { return }
            DispatchQueue.main.async { self?.receive(data) }
        }
        err.fileHandleForReading.readabilityHandler = { [weak self] handle in
            let data = handle.availableData
            guard !data.isEmpty, let text = String(data: data, encoding: .utf8) else { return }
            DispatchQueue.main.async { self?.stderrText += text }
        }
        process.terminationHandler = { [weak self] proc in
            let status = proc.terminationStatus
            DispatchQueue.main.async { self?.terminated(status: status) }
        }
        do {
            try process.run()
            self.process = process
        } catch {
            onFailure?("perl 실행 실패: \(error.localizedDescription)")
        }
    }

    func stop() {
        stopping = true
        process?.terminate()
        process = nil
    }

    func send(_ command: NowPlayingCommand) {
        run(["send", String(command.rawValue)])
    }

    func seek(to seconds: Double) {
        run(["seek", String(Int64(max(0, seconds) * 1_000_000))])
    }

    /// 짧은 명령(send/seek)은 별도 perl 프로세스로 실행.
    private func run(_ args: [String]) {
        let p = Process()
        p.executableURL = URL(fileURLWithPath: "/usr/bin/perl")
        p.arguments = [location.script.path, location.framework.path] + args
        p.standardOutput = FileHandle.nullDevice
        p.standardError = FileHandle.nullDevice
        try? p.run()
    }

    private func receive(_ data: Data) {
        buffer.append(data)
        while let newline = buffer.firstIndex(of: 0x0A) {
            let lineData = buffer[buffer.startIndex..<newline]
            buffer.removeSubrange(buffer.startIndex...newline)
            guard let line = String(data: lineData, encoding: .utf8), !line.isEmpty else { continue }
            onUpdate?(parser.consume(line: line))
        }
    }

    private func terminated(status: Int32) {
        process = nil
        guard !stopping else { return }
        if status == 0 && restartCount < 3 {
            // 정상 종료(예: 시스템이 끊음)면 잠시 후 다시 연결.
            restartCount += 1
            DispatchQueue.main.asyncAfter(deadline: .now() + 2) { [weak self] in self?.start() }
        } else {
            // README 권고: 오류 종료 후에는 다시 실행하지 않는다.
            let reason = stderrText.split(separator: "\n").last.map(String.init) ?? "종료 코드 \(status)"
            onFailure?(reason)
        }
    }
}
