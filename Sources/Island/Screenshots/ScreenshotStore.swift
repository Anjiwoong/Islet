import AppKit
import Foundation
import IsletCore

/// 시스템 스크린샷 저장 위치를 감시해 새 스크린샷을 알려 주고, 최근 몇 장을 기억한다.
///
/// 저장 위치는 시스템 스크린샷 설정(com.apple.screencapture 의 location, 없으면 바탕화면)을 따른다.
/// 폴더에 파일이 생기면(DispatchSource) 새 파일 중 스크린샷 표시(확장 속성 kMDItemIsScreenCapture)가 있거나
/// 이름이 스크린샷 형식인 그림 파일만 고른다. 최근 목록은 경로만 저장하며, 지워진 파일은 목록에서 빠진다.
@MainActor
public final class ScreenshotStore: ObservableObject {
    public struct Shot: Identifiable, Equatable, Sendable, Codable {
        public var path: String
        public var date: Date
        public var id: String { path }
        public var url: URL { URL(fileURLWithPath: path) }
        public var name: String { url.deletingPathExtension().lastPathComponent }
    }

    @Published public private(set) var shots: [Shot] = []
    /// 지금 감시 중인 폴더.
    @Published public private(set) var folder: URL?
    /// 새 스크린샷이 생겼을 때.
    public var onNewShot: ((Shot) -> Void)?
    public var limit = 8 {
        didSet { trim(); save() }
    }

    private var source: DispatchSourceFileSystemObject?
    private var known: Set<String> = []
    private var pendingScan: DispatchWorkItem?
    private var locationTimer: Timer?
    private let defaults: UserDefaults?
    private let storageKey: String

    /// - Parameter defaults: nil 이면 저장하지 않는다 (미리보기·테스트).
    public init(defaults: UserDefaults? = .standard, key: String = "screenshots.recent") {
        self.defaults = defaults
        storageKey = key
        if let data = defaults?.data(forKey: key), let saved = try? JSONDecoder().decode([Shot].self, from: data) {
            shots = saved.filter { FileManager.default.fileExists(atPath: $0.path) }
        }
    }

    // MARK: 저장 위치

    /// 시스템 스크린샷 저장 위치 (설정이 없거나 폴더가 없으면 바탕화면).
    public nonisolated static func systemLocation() -> URL {
        let value = CFPreferencesCopyAppValue("location" as CFString, "com.apple.screencapture" as CFString) as? String
        return resolveLocation(value, home: FileManager.default.homeDirectoryForCurrentUser)
    }

    /// 순수 해석 (테스트 대상): "~/Pictures/Shots" → 절대 경로, 비었으면 바탕화면.
    public nonisolated static func resolveLocation(_ value: String?, home: URL, exists: (String) -> Bool = { FileManager.default.fileExists(atPath: $0) }) -> URL {
        let desktop = home.appendingPathComponent("Desktop", isDirectory: true)
        guard var value = value?.trimmingCharacters(in: .whitespaces), !value.isEmpty else { return desktop }
        if value.hasPrefix("~") { value = home.path + value.dropFirst() }
        let url = URL(fileURLWithPath: value, isDirectory: true).standardizedFileURL
        return exists(url.path) ? url : desktop
    }

    // MARK: 스크린샷 판별

    nonisolated static let imageExtensions: Set<String> = ["png", "jpg", "jpeg", "heic", "tiff", "tif", "pdf", "gif", "bmp"]

    /// 이름이 시스템 스크린샷 형식인지 ("스크린샷 2026-12-02 오후 3.24.10", "Screenshot 2026-…", "Screen Shot …").
    public nonisolated static func looksLikeScreenshotName(_ name: String) -> Bool {
        let lower = name.lowercased()
        return ["스크린샷", "screenshot", "screen shot", "화면 캡처", "bildschirmfoto", "capture d"].contains { lower.hasPrefix($0) }
    }

    /// 스크린샷 파일인지: 그림 확장자 + (스크린샷 표시 속성 또는 스크린샷 이름). 숨김(임시) 파일은 제외.
    public nonisolated static func isScreenshot(_ url: URL, hasCaptureFlag: Bool) -> Bool {
        let name = url.lastPathComponent
        guard !name.hasPrefix("."), imageExtensions.contains(url.pathExtension.lowercased()) else { return false }
        return hasCaptureFlag || looksLikeScreenshotName(name)
    }

    nonisolated static func hasCaptureFlag(_ url: URL) -> Bool {
        getxattr(url.path, "com.apple.metadata:kMDItemIsScreenCapture", nil, 0, 0, 0) > 0
    }

    // MARK: 감시

    public func start() {
        locationTimer?.invalidate()
        // 사용자가 시스템 스크린샷 설정에서 저장 위치를 바꿀 수 있으니 가끔 다시 읽는다 (가벼운 값 읽기).
        locationTimer = Timer.scheduledTimer(withTimeInterval: 30, repeats: true) { [weak self] _ in
            MainActor.assumeIsolated { self?.watchCurrentLocation() }
        }
        watchCurrentLocation()
    }

    public func stop() {
        locationTimer?.invalidate(); locationTimer = nil
        source?.cancel(); source = nil
        folder = nil
    }

    private func watchCurrentLocation() {
        let location = Self.systemLocation()
        guard location != folder || source == nil else { return }
        source?.cancel(); source = nil
        folder = location
        known = Set(Self.contents(of: location))
        let fd = Darwin.open(location.path, O_EVTONLY)
        guard fd >= 0 else {
            IsletLog.screenshots.error("폴더를 열 수 없음: \(location.path, privacy: .private)")
            return
        }
        let source = DispatchSource.makeFileSystemObjectSource(fileDescriptor: fd, eventMask: [.write, .rename, .link], queue: .main)
        source.setEventHandler { [weak self] in
            MainActor.assumeIsolated { self?.scheduleScan() }
        }
        source.setCancelHandler { Darwin.close(fd) }
        source.resume()
        self.source = source
        IsletLog.screenshots.info("감시 시작: \(location.path, privacy: .private)")
    }

    private func scheduleScan() {
        pendingScan?.cancel()
        // 시스템은 임시 이름으로 쓴 뒤 이름을 바꾸므로 잠깐 모았다가 본다.
        let work = DispatchWorkItem { [weak self] in self?.scan() }
        pendingScan = work
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.35, execute: work)
    }

    private static func contents(of folder: URL) -> [String] {
        (try? FileManager.default.contentsOfDirectory(atPath: folder.path)) ?? []
    }

    private func scan() {
        guard let folder else { return }
        let names = Self.contents(of: folder)
        let fresh = names.filter { !known.contains($0) }
        known = Set(names)
        let now = Date()
        for name in fresh.sorted() {
            let url = folder.appendingPathComponent(name)
            guard Self.isScreenshot(url, hasCaptureFlag: Self.hasCaptureFlag(url)) else { continue }
            // 방금 만들어진 파일만 (다른 곳에서 옮겨 온 옛 스크린샷은 건너뜀).
            let created = (try? url.resourceValues(forKeys: [.creationDateKey]).creationDate) ?? now
            guard now.timeIntervalSince(created) < 120 else { continue }
            insert(Shot(path: url.path, date: created))
        }
        // 지워진 것은 목록에서 뺀다.
        let before = shots.count
        shots.removeAll { !FileManager.default.fileExists(atPath: $0.path) }
        if shots.count != before { save() }
    }

    /// 새 스크린샷을 맨 앞에 넣고 알린다.
    func insert(_ shot: Shot, notify: Bool = true) {
        shots.removeAll { $0.path == shot.path }
        shots.insert(shot, at: 0)
        trim()
        save()
        IsletLog.screenshots.debug("새 스크린샷: \(shot.url.lastPathComponent, privacy: .private)")
        if notify { onNewShot?(shot) }
    }

    // MARK: 동작

    public func copy(_ shot: Shot) {
        let pb = NSPasteboard.general
        pb.clearContents()
        var objects: [NSPasteboardWriting] = [shot.url as NSURL]
        if let image = NSImage(contentsOf: shot.url) { objects.insert(image, at: 0) }
        pb.writeObjects(objects)
    }

    public func reveal(_ shot: Shot) {
        NSWorkspace.shared.activateFileViewerSelecting([shot.url])
    }

    public func open(_ shot: Shot) {
        NSWorkspace.shared.open(shot.url)
    }

    /// 휴지통으로 옮긴다 (되돌릴 수 있게).
    public func trash(_ shot: Shot) {
        do {
            try FileManager.default.trashItem(at: shot.url, resultingItemURL: nil)
        } catch {
            IsletLog.screenshots.error("휴지통으로 옮기지 못함: \(error.localizedDescription, privacy: .public)")
        }
        shots.removeAll { $0.path == shot.path }
        save()
    }

    /// 목록에서만 지운다 (파일은 그대로).
    public func forget(_ shot: Shot) {
        shots.removeAll { $0.path == shot.path }
        save()
    }

    public func clear() {
        shots.removeAll()
        save()
    }

    private func trim() {
        if shots.count > limit { shots.removeLast(shots.count - limit) }
    }

    private func save() {
        if let defaults, let data = try? JSONEncoder().encode(shots) { defaults.set(data, forKey: storageKey) }
    }

    // MARK: 썸네일

    private static var thumbnails: [String: NSImage] = [:]

    /// 작은 썸네일 (캐시).
    public static func thumbnail(for path: String, maxSide: CGFloat = 360) -> NSImage? {
        if let cached = thumbnails[path] { return cached }
        guard let source = CGImageSourceCreateWithURL(URL(fileURLWithPath: path) as CFURL, nil) else { return nil }
        let options: [CFString: Any] = [kCGImageSourceCreateThumbnailFromImageAlways: true,
                                        kCGImageSourceThumbnailMaxPixelSize: maxSide * 2,
                                        kCGImageSourceCreateThumbnailWithTransform: true]
        guard let cg = CGImageSourceCreateThumbnailAtIndex(source, 0, options as CFDictionary) else { return nil }
        let image = NSImage(cgImage: cg, size: NSSize(width: CGFloat(cg.width) / 2, height: CGFloat(cg.height) / 2))
        if thumbnails.count > 40 { thumbnails.removeAll() }
        thumbnails[path] = image
        return image
    }
}
