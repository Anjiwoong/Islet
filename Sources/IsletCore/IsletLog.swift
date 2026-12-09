import os

/// 통합 로그 (subsystem com.islet.app). 사용자 내용(약어·파일 이름·번들 ID 등)은 `privacy: .private` 로 남겨
/// 로그를 모아 보는 도구에서 기본으로 가려지게 한다. 오류 설명처럼 내용이 없는 값만 `.public`.
public enum IsletLog {
    private static let subsystem = "com.islet.app"
    public static let clipboard = Logger(subsystem: subsystem, category: "Clipboard")
    public static let notifications = Logger(subsystem: subsystem, category: "Notifications")
    public static let snippets = Logger(subsystem: subsystem, category: "Snippets")
    public static let shelf = Logger(subsystem: subsystem, category: "Shelf")
    public static let screenshots = Logger(subsystem: subsystem, category: "Screenshots")
    public static let island = Logger(subsystem: subsystem, category: "Island")
    public static let appVolume = Logger(subsystem: subsystem, category: "AppVolume")
    public static let launcher = Logger(subsystem: subsystem, category: "Launcher")
    public static let keepAwake = Logger(subsystem: subsystem, category: "KeepAwake")
    public static let inputSource = Logger(subsystem: subsystem, category: "InputSource")
    public static let menuBar = Logger(subsystem: subsystem, category: "MenuBar")
    public static let color = Logger(subsystem: subsystem, category: "Color")
    public static let apps = Logger(subsystem: subsystem, category: "Apps")
    public static let display = Logger(subsystem: subsystem, category: "Display")
    public static let search = Logger(subsystem: subsystem, category: "Search")
}
