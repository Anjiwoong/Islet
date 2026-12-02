import AppKit

// 메뉴바 전용 앱 진입점. 번들의 Info.plist(LSUIElement)와 별개로
// `swift run` 으로 실행해도 Dock 아이콘이 생기지 않도록 accessory 정책을 지정한다.
MainActor.assumeIsolated {
    let app = NSApplication.shared
    let delegate = AppDelegate()
    app.delegate = delegate
    app.setActivationPolicy(.accessory)
    withExtendedLifetime(delegate) { app.run() }
}
