import AppKit

/// 화면에 보이지 않는 메인 메뉴.
///
/// Islet 은 메뉴바 상주 앱(LSUIElement · accessory)이라 앱 메뉴바가 그려지지 않고, 메인 메뉴도 따로 두지 않으면
/// ⌘W(창 닫기)·⌘C/⌘V/⌘X/⌘A/⌘Z(텍스트 편집)·⌘,(설정) 같은 표준 단축키를 처리할 곳이 없다.
/// AppKit 은 이 단축키들을 메인 메뉴 항목의 키 조합으로 찾아 응답 체인(키 창 → 앱)에 보내므로,
/// 보이지 않더라도 메인 메뉴를 두어야 설정 창·첫 실행 안내 같은 일반 창에서 동작한다.
///
/// - ⌘Q 는 넣지 않는다: 설정 창을 닫으려다 상주 기능(아일랜드·클립보드 기록 등)이 통째로 꺼지지 않게.
///   종료는 메뉴바 아이콘 메뉴로만 한다.
/// - Islet 이 활성 앱일 때만 반응한다. 앞의 앱을 그대로 둔 채 키 입력만 받는 패널(클립보드 기록 팝업 등)은
///   기존처럼 자체 키 처리만 하고, 사용자가 보고 있는 다른 앱의 단축키를 가로채지 않는다.
@MainActor
public final class HiddenMainMenu: NSMenu {
    /// 활성 상태 판정 (테스트에서 바꿔 넣는다).
    var isAppActive: () -> Bool = { NSApp?.isActive ?? false }

    /// - Parameters:
    ///   - settingsTarget: ⌘, 를 받을 대상.
    ///   - settingsAction: 설정 창을 여는 동작.
    public init(settingsTarget: AnyObject?, settingsAction: Selector) {
        super.init(title: "")
        addItem(Self.submenu("Islet", [
            Self.item("설정…", settingsAction, ",", target: settingsTarget),
        ]))
        addItem(Self.submenu("파일", [
            Self.item("닫기", #selector(NSWindow.performClose(_:)), "w"),
        ]))
        addItem(Self.submenu("편집", [
            Self.item("실행 취소", Selector(("undo:")), "z"),
            Self.item("실행 복귀", Selector(("redo:")), "z", modifiers: [.command, .shift]),
            .separator(),
            Self.item("오려두기", #selector(NSText.cut(_:)), "x"),
            Self.item("복사하기", #selector(NSText.copy(_:)), "c"),
            Self.item("붙여넣기", #selector(NSText.paste(_:)), "v"),
            Self.item("서식 없이 붙여넣기", #selector(NSTextView.pasteAsPlainText(_:)), "v", modifiers: [.command, .option, .shift]),
            Self.item("삭제", #selector(NSText.delete(_:)), ""),
            Self.item("모두 선택", #selector(NSText.selectAll(_:)), "a"),
        ]))
    }

    @available(*, unavailable)
    required init(coder: NSCoder) { fatalError() }

    public override func performKeyEquivalent(with event: NSEvent) -> Bool {
        guard isAppActive() else { return false }
        return super.performKeyEquivalent(with: event)
    }

    private static func submenu(_ title: String, _ items: [NSMenuItem]) -> NSMenuItem {
        let root = NSMenuItem(title: title, action: nil, keyEquivalent: "")
        let menu = NSMenu(title: title)
        items.forEach(menu.addItem)
        root.submenu = menu
        return root
    }

    private static func item(_ title: String, _ action: Selector, _ key: String,
                             modifiers: NSEvent.ModifierFlags = .command, target: AnyObject? = nil) -> NSMenuItem {
        let item = NSMenuItem(title: title, action: action, keyEquivalent: key)
        item.keyEquivalentModifierMask = modifiers
        item.target = target
        return item
    }
}
