import AppKit
import SwiftUI
import IsletCore

/// 개발용: `Islet --snapshot <폴더>` 로 실행하면 기능을 켜지 않고 화면들을 라이트/다크 PNG 로 그려 저장한 뒤 종료한다.
/// (설정 창·메뉴바 패널·아일랜드 도구 탭을 실제 뷰 코드 그대로 렌더 — 디자인 확인·문서용)
@MainActor
enum Snapshot {
    static var directory: URL? {
        let args = CommandLine.arguments
        guard let i = args.firstIndex(of: "--snapshot"), i + 1 < args.count else { return nil }
        return URL(fileURLWithPath: args[i + 1])
    }

    /// `--snapshot-only <접두어>`: 이름이 이 접두어로 시작하는 화면만 그린다 (예: `island-notice`).
    static var onlyPrefix: String? {
        let args = CommandLine.arguments
        guard let i = args.firstIndex(of: "--snapshot-only"), i + 1 < args.count else { return nil }
        return args[i + 1]
    }

    /// 창 하나를 실제로 띄우지 않고(화면 밖) 그려 PNG 로 저장한다.
    /// 실제 창(제목 막대·재질 포함)을 화면 밖에 띄워 창 서버가 합성한 그대로 캡처한다 (screencapture -l).
    /// `titled` 가 false 면 테두리 없는 투명 창 (메뉴바 패널·아일랜드용).
    static func render(_ view: some View, size: CGSize, name: String, to dir: URL, titled: Bool = true) {
        if let onlyPrefix, !name.hasPrefix(onlyPrefix) { return }
        for (suffix, appearance) in [("light", NSAppearance.Name.aqua), ("dark", .darkAqua)] {
            // 테두리 없는 창은 화면 밖에서 캡처되지 않아, 제목 막대를 숨긴 투명한 일반 창을 쓴다.
            let style: NSWindow.StyleMask = titled ? [.titled, .closable, .miniaturizable, .resizable, .fullSizeContentView] : [.titled, .fullSizeContentView]
            let window = NSWindow(contentRect: NSRect(origin: CGPoint(x: -20_000, y: -20_000), size: size),
                                  styleMask: style, backing: .buffered, defer: false)
            window.appearance = NSAppearance(named: appearance)
            window.titlebarAppearsTransparent = true
            window.title = "Islet 설정"
            if !titled {
                window.isOpaque = false
                window.backgroundColor = .clear
                window.hasShadow = false
                window.titleVisibility = .hidden
                [.closeButton, .miniaturizeButton, .zoomButton].forEach { window.standardWindowButton($0)?.isHidden = true }
            }
            window.contentView = NSHostingView(rootView: view.frame(width: size.width, height: size.height).ignoresSafeArea())
            window.setFrameOrigin(CGPoint(x: -20_000, y: -20_000))
            window.orderFrontRegardless()
            // 비동기로 그려지는 부분(List, 아이콘)을 위해 런루프를 조금 돌린다.
            RunLoop.main.run(until: Date().addingTimeInterval(1.0))
            let url = dir.appendingPathComponent("\(name)-\(suffix).png")
            let task = Process()
            task.executableURL = URL(fileURLWithPath: "/usr/sbin/screencapture")
            task.arguments = ["-x", "-o", "-l", "\(window.windowNumber)", url.path]
            try? task.run()
            task.waitUntilExit()
            window.orderOut(nil)
            print("저장: \(url.path)")
        }
    }
}
