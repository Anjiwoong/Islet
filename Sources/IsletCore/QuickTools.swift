import Foundation
import SwiftUI

/// 메뉴바 패널과 아일랜드 '도구' 탭이 함께 쓰는 빠른 실행 상태·동작.
///
/// 기능 모듈끼리는 서로 모르므로(모두 IsletCore 에만 의존), 앱(AppDelegate)이 각 기능의 상태를 여기에 흘려 넣고
/// 동작 클로저를 연결한다. 화면 쪽은 이 모델만 보면 된다.
@MainActor
public final class QuickTools: ObservableObject {
    public static let shared = QuickTools()

    public struct Duration: Identifiable, Hashable, Sendable {
        public let title: String
        /// nil = 무기한.
        public let seconds: TimeInterval?
        public var id: String { title }

        public init(title: String, seconds: TimeInterval?) {
            self.title = title
            self.seconds = seconds
        }
    }

    // MARK: 상태

    @Published public var keepAwakeActive = false
    /// 잠자기 방지가 자동으로 꺼지는 시각 (무기한이면 nil).
    @Published public var keepAwakeEndDate: Date?
    /// 마지막으로 켠 시간 선택지 (칩 강조용).
    @Published public var keepAwakeSelection: Duration?
    @Published public var keyboardCleanActive = false
    @Published public var keyboardCleanSeconds = 60
    /// 현재 입력기의 짧은 표시 ("한", "A").
    @Published public var inputSourceLabel = "A"
    @Published public var inputSourceName = ""
    /// 클립보드 기록 개수 (타일 부제목).
    @Published public var clipboardCount = 0
    /// 클립보드 기록 단축키 표시 ("⌃⌘V", 없으면 빈 문자열).
    @Published public var clipboardShortcut = "⌃⌘V"
    /// 파일 보관함에 담긴 개수.
    @Published public var shelfCount = 0
    /// 기본 입력 장치(마이크)가 꺼져 있는지.
    @Published public var micMuted = false
    /// 마이크 끄고 켜기 단축키 표시 ("⌃⌥⌘M", 없으면 빈 문자열).
    @Published public var micShortcut = ""
    /// 검색창 단축키 표시 ("⌥Space", 꺼져 있으면 빈 문자열).
    @Published public var searchShortcut = "⌥Space"
    /// 주 화면의 지금 해상도 (디스플레이 타일 부제목).
    @Published public var displaySummary = "해상도 바꾸기"

    /// 패널·도구 탭에 보일 잠자기 방지 시간 선택지 (짧은 것부터).
    public var keepAwakeDurations: [Duration] = [
        Duration(title: "30분", seconds: 30 * 60), Duration(title: "1시간", seconds: 60 * 60),
        Duration(title: "2시간", seconds: 2 * 60 * 60), Duration(title: "무기한", seconds: nil),
    ]

    // MARK: 동작 (앱이 연결)

    public var onActivateKeepAwake: (TimeInterval?) -> Void = { _ in }
    public var onDeactivateKeepAwake: () -> Void = {}
    public var onToggleKeyboardClean: () -> Void = {}
    public var onToggleInputSource: () -> Void = {}
    public var onCheckForUpdates: () -> Void = {}
    public var onOpenClipboard: () -> Void = {}
    public var onOpenShelf: () -> Void = {}
    /// 아일랜드 도구 탭의 '시스템 상태' 타일: 아일랜드를 시스템 화면으로.
    public var onShowSystemStatus: () -> Void = {}
    /// 앱별 볼륨 목록 뷰 (앱별 볼륨 기능이 연결, 인자: 아일랜드처럼 검은 바탕인지).
    public var makeAppVolumeView: ((Bool) -> AnyView)?
    /// 아일랜드를 음악 화면의 앱별 볼륨으로.
    public var onShowAppVolume: () -> Void = {}
    /// 디스플레이 모드 목록 뷰 (디스플레이 기능이 연결, 메뉴바 패널에서 펼침).
    public var makeDisplayView: (() -> AnyView)?
    /// 색상 추출 시작 (돋보기 커서).
    public var onPickColor: () -> Void = {}
    /// 마이크(기본 입력 장치) 끄고 켜기.
    public var onToggleMicMute: () -> Void = {}
    /// 검색창 열기.
    public var onOpenSearch: () -> Void = {}
    /// 기능 화면을 열 때 패널을 닫는 등 앱이 끼워 넣을 일.
    public var onWillNavigate: () -> Void = {}

    public init() {}

    public func activateKeepAwake(_ duration: Duration) {
        keepAwakeSelection = duration
        onActivateKeepAwake(duration.seconds)
    }

    /// 켜져 있으면 끄고, 꺼져 있으면 마지막 선택(없으면 무기한)으로 켠다.
    public func toggleKeepAwake() {
        if keepAwakeActive {
            onDeactivateKeepAwake()
        } else {
            activateKeepAwake(keepAwakeSelection ?? keepAwakeDurations.last ?? Duration(title: "무기한", seconds: nil))
        }
    }

    public func toggleKeyboardClean() { onToggleKeyboardClean() }
    public func toggleInputSource() { onToggleInputSource() }
    public func toggleMicMute() { onToggleMicMute() }

    /// 마이크 타일 부제목: "꺼짐 · ⌃⌥⌘M" / "켜짐".
    public var micDetail: String {
        let state = micMuted ? "꺼짐" : "켜짐"
        return micShortcut.isEmpty ? state : "\(state) · \(micShortcut)"
    }

    /// 클립보드 타일 부제목: "24개 · ⌃⌘V".
    public func clipboardDetail(emptyText: String) -> String {
        guard clipboardCount > 0 else { return emptyText.isEmpty ? "기록 열기" : emptyText }
        return clipboardShortcut.isEmpty ? "\(clipboardCount)개" : "\(clipboardCount)개 · \(clipboardShortcut)"
    }

    public func openClipboard() {
        onWillNavigate()
        onOpenClipboard()
    }

    public func openSearch() {
        onWillNavigate()
        onOpenSearch()
    }

    public func openShelf() {
        onWillNavigate()
        onOpenShelf()
    }

    public func checkForUpdates() {
        onWillNavigate()
        onCheckForUpdates()
    }

    public func openSettings(page: String? = nil) {
        onWillNavigate()
        IsletSettingsNavigation.open(page: page)
    }

    /// 잠자기 방지 상태 한 줄: "1:24:10 남음" / "무기한" / "꺼짐".
    public func keepAwakeStatus(at date: Date) -> String {
        guard keepAwakeActive else { return "꺼짐" }
        guard let end = keepAwakeEndDate else { return "무기한" }
        return "\(Self.formatRemaining(end.timeIntervalSince(date))) 남음"
    }

    /// 남은 시간만 ("1:24:10"), 무기한이면 "∞".
    public func keepAwakeShortRemaining(at date: Date) -> String {
        guard let end = keepAwakeEndDate else { return "∞" }
        return Self.formatRemaining(end.timeIntervalSince(date))
    }

    public static func formatRemaining(_ seconds: TimeInterval) -> String {
        let total = max(0, Int(seconds.rounded(.up)))
        let h = total / 3600, m = (total % 3600) / 60, s = total % 60
        return h > 0 ? String(format: "%d:%02d:%02d", h, m, s) : String(format: "%d:%02d", m, s)
    }
}
