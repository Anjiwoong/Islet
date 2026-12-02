# Islet

맥 올인원 메뉴바 앱: 단축키 앱 실행, 앱별 기본 입력기, 윈도우 정렬, Alt-Tab, 앱 삭제, 잠자기 방지, 노치 없는 화면에서도 뜨는 아일랜드(알림·음악).

- macOS 14 이상, Apple Silicon(arm64)
- 메뉴바 전용 앱 (`LSUIElement`, Dock 아이콘 없음), 번들 ID `com.islet.app`
- Swift Package 기반 (Xcode 프로젝트 파일 없음, `Package.swift` 를 Xcode 로 바로 열 수 있음)

## 현재 상태

| 기능 | 모듈 | 상태 |
| --- | --- | --- |
| 앱 단축키 (Raycast 대체) | `Launcher` | ✅ 구현 |
| 앱별 입력기 자동 전환 (Input Source Pro 대체) | `InputSource` | 준비 중 |
| 윈도우 정렬 | `Window` | 준비 중 |
| Alt-Tab 스위처 | `AppSwitcher` | 준비 중 |
| 앱 삭제 | `Uninstaller` | 준비 중 |
| 잠자기 방지 | `KeepAwake` | 준비 중 |
| 다이내믹 아일랜드 (알림·음악, 외장 모니터 상단 중앙 포함) | `Island` | 준비 중 |

## 빌드 & 실행

Xcode(또는 Command Line Tools)의 Swift 5.10 이상이 필요합니다.

```sh
# 1) 앱 번들 만들기 → build/Islet.app
scripts/build-app.sh            # 릴리스 빌드 (디버그는: scripts/build-app.sh debug)

# 2) 실행
open build/Islet.app

# (선택) /Applications 에 설치
cp -R build/Islet.app /Applications/
```

개발 중 빠르게 확인할 때:

```sh
swift build        # 컴파일만
swift test         # 단위 테스트
swift run Islet    # 번들 없이 바로 실행 (메뉴바 아이콘만 뜸, 터미널에서 Ctrl-C 로 종료)
```

Xcode 로 작업하려면 `open Package.swift` 후 `Islet` 스킴을 실행하면 됩니다.
커맨드라인 xcodebuild 도 동작합니다:

```sh
xcodebuild -scheme Islet -destination 'platform=macOS,arch=arm64' -derivedDataPath build/DerivedData build
```

> `swift run` / Xcode 실행은 `.app` 번들이 아니므로 번들 ID 가 적용되지 않습니다.
> 설정 저장 위치(UserDefaults 도메인)가 달라지니, 실제 사용·권한 확인은 `scripts/build-app.sh` 로 만든 `Islet.app` 으로 하세요.

## 사용법

1. 메뉴바의 Islet 아이콘(캡슐 모양) → **설정…** (⌘,)
2. 왼쪽 **앱 단축키** → **앱 추가…** 로 앱 선택 (여러 개 선택 가능)
3. 각 앱 오른쪽의 **단축키 지정** 버튼을 누르고 원하는 키 조합 입력
   - ⌘·⌥·⌃ 중 하나 이상 포함 필수 (F1~F20 은 단독 가능)
   - 녹화 중 `Esc` 취소, `⌫` 단축키 지우기
   - 이미 다른 앱에 지정된 조합을 입력하면 그 앱에서는 해제되고 새 앱으로 옮겨짐
4. 단축키를 누르면
   - 앱이 꺼져 있으면 → 실행
   - 켜져 있지만 뒤에 있거나 숨겨져 있으면 → 앞으로 가져오기 (창이 없으면 새 창)
   - 이미 맨 앞이면 → 숨기기 (⌘H 와 동일)
5. 설정은 즉시 저장되며(`~/Library/Preferences/com.islet.app.plist`, 키 `launcher.bindings`) 재시작 후에도 유지됩니다.

메뉴바 메뉴의 **Islet 종료** (⌘Q) 로 종료합니다.

## 권한

- **앱 단축키는 별도 권한이 필요 없습니다.** 전역 단축키는 Carbon `RegisterEventHotKey` 로 등록하므로 손쉬운 사용(Accessibility)·입력 모니터링 권한 없이 동작합니다.
- 다른 앱/시스템이 이미 쓰는 단축키(예: ⌘Space)는 등록에 실패하며, 설정 화면에 빨간 글씨로 표시됩니다.
- 앞으로 추가될 기능 중 윈도우 정렬·Alt-Tab 은 손쉬운 사용 권한, Alt-Tab 창 미리보기는 화면 기록 권한이 필요할 예정입니다.

## 구조

```
Package.swift
Resources/Info.plist          # LSUIElement, com.islet.app, macOS 14
scripts/build-app.sh          # SwiftPM 빌드 → Islet.app 조립 → ad-hoc 서명
Sources/
  Islet/                      # 앱 본체: 진입점, 메뉴바 아이콘, 설정 창
  IsletCore/                  # 공통: IsletFeature 프로토콜, 전역 단축키(HotKeyCenter), KeyCombo, 저장 도우미
  Launcher/                   # 앱 단축키 (구현됨)
  InputSource/ Window/ AppSwitcher/ Uninstaller/ KeepAwake/ Island/   # 기능 모듈 (스텁)
Tests/IsletTests/             # 런처 저장소·단축키 표시 테스트
```

- 각 기능은 `IsletCore` 에만 의존하는 독립 라이브러리 타깃이고, `IsletFeature` 프로토콜(`start()` / `stop()` / `makeSettingsView()`)을 구현합니다.
- 앱은 `AppDelegate.features` 목록으로 기능을 시작/종료하고 설정 창 사이드바를 구성합니다. 새 기능을 구현할 때는 해당 모듈 안의 `*Feature` 클래스를 채우고 `isImplemented` 를 `true` 로 바꾸면 됩니다.
