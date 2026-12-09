import AppKit
import SwiftUI

/// 검색 결과 한 줄.
public struct SearchItem: Identifiable {
    public enum Kind: String, Sendable {
        case app, folder, file, command, system, window, calculation, conversion, web

        public var label: String {
            switch self {
            case .app: "앱"
            case .folder: "폴더"
            case .file: "파일"
            case .command: "Islet"
            case .system: "시스템"
            case .window: "창"
            case .calculation: "계산"
            case .conversion: "변환"
            case .web: "웹"
            }
        }

        /// 같은 점수일 때 앞에 둘 종류 (순위에 더하는 점수).
        var bias: Int {
            switch self {
            case .app: 40
            case .command, .system: 20
            case .window: 10
            case .folder: -20
            case .file: -30
            case .calculation, .conversion, .web: 0
            }
        }
    }

    public enum Icon {
        /// 파일·앱 경로의 Finder 아이콘.
        case file(String)
        case symbol(String, Color)
        case image(NSImage)
    }

    public enum Action {
        case open(URL)
        case openApp(URL)
        case run(@MainActor () -> Void)
        case copy(String)
        case web(URL)
        /// 검색창을 닫지 않고 검색어를 바꾼다 (웹 키워드 안내).
        case fill(String)
    }

    /// 학습 기록에 쓰는 키 ("app:com.example", "file:/경로", "cmd:keepAwake" …).
    public let id: String
    public let kind: Kind
    public let title: String
    public let subtitle: String
    public let icon: Icon
    public let action: Action
    /// ⌘↩ 로 Finder 에서 보여 줄 위치.
    public let revealURL: URL?
    /// 학습에 쓸지 (계산·웹 검색어처럼 그때그때 다른 것은 기록하지 않음).
    public let learnable: Bool
    public var score: Int

    public init(id: String, kind: Kind, title: String, subtitle: String, icon: Icon, action: Action,
                revealURL: URL? = nil, learnable: Bool = true, score: Int = 0) {
        self.id = id
        self.kind = kind
        self.title = title
        self.subtitle = subtitle
        self.icon = icon
        self.action = action
        self.revealURL = revealURL
        self.learnable = learnable
        self.score = score
    }

    /// ↩ 동작 이름 (아래 안내 줄).
    public var primaryHint: String {
        switch action {
        case .copy: "복사"
        case .web: "웹에서 열기"
        case .run: kind == .window ? "창으로 이동" : "실행"
        case .open, .openApp: "열기"
        case .fill: "키워드 쓰기"
        }
    }
}

/// 검색창에서 실행할 수 있는 명령 (Islet 기능·시스템 동작). 앱이 기능 모듈을 이어 채운다.
public struct SearchCommand: Identifiable, Sendable {
    public let id: String
    public let title: String
    public let subtitle: String
    public let symbol: String
    public let isSystem: Bool
    /// 영어 이름·다른 말 (검색용).
    public let keywords: [String]
    public let run: @MainActor @Sendable () -> Void

    public init(id: String, title: String, subtitle: String = "", symbol: String, isSystem: Bool = false,
                keywords: [String] = [], run: @escaping @MainActor @Sendable () -> Void) {
        self.id = id
        self.title = title
        self.subtitle = subtitle
        self.symbol = symbol
        self.isSystem = isSystem
        self.keywords = keywords
        self.run = run
    }
}

/// 열린 창 하나 (앱 스위처의 창 목록에서 가져온다).
public struct SearchWindow: Identifiable, Sendable {
    public let id: String
    public let title: String
    public let appName: String
    public let appPath: String?
    public let activate: @MainActor @Sendable () -> Void

    public init(id: String, title: String, appName: String, appPath: String?, activate: @escaping @MainActor @Sendable () -> Void) {
        self.id = id
        self.title = title
        self.appName = appName
        self.appPath = appPath
        self.activate = activate
    }
}
