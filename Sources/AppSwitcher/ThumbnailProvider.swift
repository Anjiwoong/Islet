import AppKit
import ScreenCaptureKit
import IsletCore

/// ScreenCaptureKit 으로 창 썸네일을 찍는다. 화면 기록 권한이 없으면 아무것도 하지 않는다
/// (권한 요청 대화상자가 스위처를 띄울 때마다 뜨지 않도록 미리 확인한다).
@MainActor
enum ThumbnailProvider {
    static var isAvailable: Bool { Permission.screenRecording.isGranted }

    /// 창마다 썸네일이 준비되는 대로 `onImage` 를 메인 스레드에서 호출한다.
    static func load(windowIDs: [CGWindowID], maxSize: CGSize, onImage: @escaping @MainActor (CGWindowID, NSImage) -> Void) -> Task<Void, Never>? {
        guard isAvailable, !windowIDs.isEmpty else { return nil }
        return Task { @MainActor in
            guard let content = try? await SCShareableContent.excludingDesktopWindows(false, onScreenWindowsOnly: false) else { return }
            let byID = Dictionary(content.windows.map { ($0.windowID, $0) }, uniquingKeysWith: { a, _ in a })
            let scale = NSScreen.main?.backingScaleFactor ?? 2
            for id in windowIDs {
                guard !Task.isCancelled else { return }
                guard let window = byID[id], window.frame.width > 0, window.frame.height > 0 else { continue }
                let ratio = min(maxSize.width / window.frame.width, maxSize.height / window.frame.height, 1)
                let config = SCStreamConfiguration()
                config.width = max(1, Int(window.frame.width * ratio * scale))
                config.height = max(1, Int(window.frame.height * ratio * scale))
                config.showsCursor = false
                let filter = SCContentFilter(desktopIndependentWindow: window)
                if let cgImage = try? await SCScreenshotManager.captureImage(contentFilter: filter, configuration: config) {
                    onImage(id, NSImage(cgImage: cgImage, size: NSSize(width: window.frame.width * ratio, height: window.frame.height * ratio)))
                }
            }
        }
    }
}
