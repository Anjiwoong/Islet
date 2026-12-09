import AppKit
import IsletCore
import Search
import Window
import AppSwitcher
import Display

/// 검색창에서 이름으로 실행할 Islet 기능 (창 정렬·잠자기 방지·마이크·해상도·앱 삭제·클립보드 기록 등).
/// 기능 모듈끼리는 서로 모르므로 앱이 이어 준다. 검색창을 열 때마다 새로 만든다(지금 상태를 부제목에 보이려고).
@MainActor
extension AppDelegate {
    func connectSearch() {
        search.commands = { [unowned self] in self.searchCommands() }
        search.loadWindows = {
            await OpenWindows.load().map { window in
                SearchWindow(id: window.id, title: window.title, appName: window.appName, appPath: window.appPath) {
                    OpenWindows.activate(window)
                }
            }
        }
    }

    func searchCommands() -> [SearchCommand] {
        let tools = tools
        var list: [SearchCommand] = []

        // 잠자기 방지
        if tools.keepAwakeActive {
            list.append(SearchCommand(id: "keepAwake.off", title: "잠자기 방지 끄기", subtitle: tools.keepAwakeStatus(at: Date()),
                                      symbol: "cup.and.saucer", keywords: ["keep awake off", "잠자기 방지"]) { tools.onDeactivateKeepAwake() })
        }
        for duration in tools.keepAwakeDurations {
            list.append(SearchCommand(id: "keepAwake.\(duration.title)", title: "잠자기 방지 켜기 · \(duration.title)",
                                      subtitle: "정한 시간 동안 Mac 이 잠들지 않게", symbol: "cup.and.saucer.fill",
                                      keywords: ["keep awake", "잠자기 방지 \(duration.title)"]) { tools.activateKeepAwake(duration) })
        }

        // 마이크·입력기·도구
        list.append(SearchCommand(id: "microphone.toggle", title: tools.micMuted ? "마이크 켜기" : "마이크 음소거",
                                  subtitle: "지금 \(tools.micDetail)", symbol: tools.micMuted ? "mic.fill" : "mic.slash.fill",
                                  keywords: ["mute microphone", "mic", "마이크 끄기", "마이크 켜기", "음소거"]) { tools.toggleMicMute() })
        list.append(SearchCommand(id: "inputSource.toggle", title: "한/영 입력기 전환", subtitle: "지금 \(tools.inputSourceName)",
                                  symbol: "globe", keywords: ["input source", "한영", "입력기"]) { tools.toggleInputSource() })
        list.append(SearchCommand(id: "clipboard.open", title: "클립보드 기록 열기", subtitle: tools.clipboardDetail(emptyText: ""),
                                  symbol: "doc.on.clipboard", keywords: ["clipboard history", "클립보드"]) { tools.openClipboard() })
        list.append(SearchCommand(id: "shelf.open", title: "파일 보관함 열기", subtitle: tools.shelfCount > 0 ? "\(tools.shelfCount)개 보관 중" : "비어 있음",
                                  symbol: "tray.full.fill", keywords: ["shelf", "보관함"]) { tools.openShelf() })
        list.append(SearchCommand(id: "colorPicker.pick", title: "색상 추출", subtitle: "화면에서 색을 골라 코드 복사",
                                  symbol: "eyedropper", keywords: ["color picker", "색 고르기", "스포이드"]) { tools.onPickColor() })
        list.append(SearchCommand(id: "keyboardClean.toggle", title: "키보드 청소", subtitle: "키보드를 잠시 잠그고 닦기",
                                  symbol: "keyboard", keywords: ["keyboard clean", "키보드 잠금"]) { tools.toggleKeyboardClean() })
        list.append(SearchCommand(id: "uninstaller.open", title: "앱 삭제 열기", subtitle: "앱과 남은 파일 지우기",
                                  symbol: "trash", keywords: ["uninstall", "app uninstaller", "앱 지우기"]) { tools.openSettings(page: "uninstaller") })
        list.append(SearchCommand(id: "updates.check", title: "Islet 업데이트 확인", symbol: "arrow.triangle.2.circlepath",
                                  keywords: ["check for updates", "업데이트"]) { tools.checkForUpdates() })

        // 해상도: 디스플레이마다 지금 주사율·지금 종류(HiDPI/일반)의 모드.
        let controller = display.controller
        controller.reload()
        let multiple = controller.displays.count > 1
        for info in controller.displays {
            let current = info.current
            var modes = DisplayModeCatalog.visible(info.modes, filter: .all, refresh: current?.refreshKey, current: current)
            if let current, DisplayModeCatalog.hasBothKinds(modes) { modes = modes.filter { $0.isHiDPI == current.isHiDPI } }
            let defaultID = info.defaultMode?.modeID
            for mode in modes where mode.modeID != current?.modeID {
                let suffix = mode.modeID == defaultID ? " (기본)" : ""
                let id = info.id
                list.append(SearchCommand(id: "display.\(info.id).\(mode.width)x\(mode.height)\(mode.isHiDPI ? "h" : "")",
                                          title: "해상도 \(mode.resolutionText)\(suffix)",
                                          subtitle: (multiple ? "\(info.name) · " : "") + "지금 \(current?.resolutionText ?? "알 수 없음") · 15초 안에 유지를 누르지 않으면 되돌림",
                                          symbol: info.symbol, keywords: ["resolution", "디스플레이 \(mode.width)", info.name]) {
                    _ = controller.apply(mode, to: id)
                })
            }
        }

        // 창 정렬: 맨 앞 앱의 창에 적용.
        for action in WindowAction.allCases {
            list.append(SearchCommand(id: "window.\(action.rawValue)", title: "창 정렬: \(action.title)", subtitle: action.section.rawValue,
                                      symbol: action.systemImage, keywords: [Self.words(action.rawValue), action.title]) {
                WindowFeature.perform(action)
            })
        }

        // 설정 페이지
        list.append(SearchCommand(id: "settings.open", title: "Islet 설정 열기", symbol: "gearshape.fill",
                                  keywords: ["settings", "preferences", "설정"]) { tools.openSettings() })
        for feature in features where feature.showsInSettings && feature.isImplemented {
            list.append(SearchCommand(id: "settings.\(feature.id)", title: "설정: \(feature.title)", symbol: feature.systemImage,
                                      keywords: [feature.title, "settings \(Self.words(feature.id))"]) { tools.openSettings(page: feature.id) })
        }
        return list
    }

    /// "leftHalf" → "left half" (영어로 찾기).
    static func words(_ camel: String) -> String {
        var result = ""
        for c in camel {
            if c.isUppercase { result += " " + c.lowercased() } else { result.append(c) }
        }
        return result
    }
}
