import Foundation

/// 기록성 데이터(클립보드·알림·보관함)를 본인만 읽을 수 있게 저장하는 도우미.
///
/// - 폴더는 0700, 파일은 0600 으로 만든다 (이미 있는 폴더·파일도 고친다).
/// - `excludeFromBackup` 이면 Time Machine 백업에서 뺀다 (잠깐 쓰는 민감한 기록용).
public enum PrivateStorage {
    public static let directoryPermissions = 0o700
    public static let filePermissions = 0o600

    /// ~/Library/Application Support/Islet
    public static var baseDirectory: URL {
        FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
            .appendingPathComponent("Islet", isDirectory: true)
    }

    /// 폴더를 만들거나(0700) 권한을 고친다. `base` 아래의 중간 폴더(예: Islet)도 0700 으로 맞춘다.
    public static func prepareDirectory(_ url: URL, excludeFromBackup: Bool = false, base: URL? = nil) throws {
        let fm = FileManager.default
        try fm.createDirectory(at: url, withIntermediateDirectories: true,
                               attributes: [.posixPermissions: directoryPermissions])
        var chain: [URL] = [url]
        if let base {
            var current = url.deletingLastPathComponent()
            let basePath = base.standardizedFileURL.path
            while current.standardizedFileURL.path.hasPrefix(basePath), current.standardizedFileURL.path.count >= basePath.count {
                chain.append(current)
                if current.standardizedFileURL.path == basePath { break }
                current = current.deletingLastPathComponent()
            }
        }
        for dir in chain { try? fm.setAttributes([.posixPermissions: directoryPermissions], ofItemAtPath: dir.path) }
        if excludeFromBackup {
            var dir = url
            var values = URLResourceValues()
            values.isExcludedFromBackup = true
            try? dir.setResourceValues(values)
        }
    }

    /// 원자적으로 쓰고 0600 으로 맞춘다.
    public static func write(_ data: Data, to url: URL) throws {
        try data.write(to: url, options: .atomic)
        try? FileManager.default.setAttributes([.posixPermissions: filePermissions], ofItemAtPath: url.path)
    }

    /// 이미 있는 파일의 권한을 0600 으로 (예전 버전이 0644 로 만든 것 고치기).
    public static func restrictFile(_ url: URL) {
        try? FileManager.default.setAttributes([.posixPermissions: filePermissions], ofItemAtPath: url.path)
    }

    /// 폴더 안 파일을 모두 0600 으로 (한 단계만).
    public static func restrictFiles(in directory: URL) {
        let fm = FileManager.default
        guard let names = try? fm.contentsOfDirectory(atPath: directory.path) else { return }
        for name in names {
            let path = directory.appendingPathComponent(name).path
            var isDir: ObjCBool = false
            if fm.fileExists(atPath: path, isDirectory: &isDir), !isDir.boolValue {
                try? fm.setAttributes([.posixPermissions: filePermissions], ofItemAtPath: path)
            }
        }
    }
}
