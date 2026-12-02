# Islet

맥 올인원 메뉴바 앱: 단축키 앱 실행, 앱별 기본 입력기, 윈도우 정렬, Alt-Tab, 앱 삭제, 잠자기 방지, 노치 없는 화면에서도 뜨는 아일랜드(알림·음악).

- macOS 14 이상, Apple Silicon(arm64)
- 메뉴바 전용 앱 (`LSUIElement`, Dock 아이콘 없음), 번들 ID `com.islet.app`
- Swift Package 기반 (Xcode 프로젝트 파일 없음, `Package.swift` 를 Xcode 로 바로 열 수 있음)

## 현재 상태

| 기능 | 모듈 | 상태 |
| --- | --- | --- |
| 앱 단축키 (Raycast 대체) | `Launcher` | ✅ 구현 |
| 앱별 입력기 자동 전환 (Input Source Pro 대체) | `InputSource` | ✅ 구현 |
| 윈도우 정렬 | `Window` | ✅ 구현 |
| Alt-Tab 스위처 | `AppSwitcher` | 준비 중 |
| 앱 삭제 | `Uninstaller` | 준비 중 |
| 잠자기 방지 | `KeepAwake` | ✅ 구현 |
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

### 앱 단축키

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

### 입력기 자동 전환

1. 설정 → 왼쪽 **입력기 자동 전환** → **앱 추가…** 로 앱 선택
2. 각 앱 오른쪽 메뉴에서 기본 입력기 선택 (예: `2-Set Korean`(2벌식) / `ABC`)
   - 목록은 시스템 설정 › 키보드 › 입력 소스에서 **켜 둔** 입력기만 보여 줍니다.
   - **지정 안 함** 이면 그 앱으로 전환해도 입력기를 건드리지 않습니다.
3. 해당 앱이 앞으로 올 때마다(클릭, ⌘Tab, 단축키 등) 지정한 입력기로 바뀝니다.
4. 설정은 `com.islet.app` 의 `inputSource.rules`, `inputSource.enhancedMode` 키에 저장됩니다.

**한글 전환이 가끔 안 먹는 문제 우회:** 한·중·일 입력기로 `TISSelectInputSource` 를 호출하면 메뉴바 표시만 바뀌고
실제 입력은 이전 상태로 남는 알려진 문제가 있습니다. Islet 은 항상 다음을 적용합니다.
- 한글처럼 ASCII 가 아닌 입력기로 바꿀 때는 먼저 ABC 같은 ASCII 레이아웃을 선택한 뒤 대상 입력기를 선택
- 약 0.08초 뒤 실제 현재 입력기를 확인해 다르면 다시 선택

그래도 안 될 때는 설정 아래의 **한글·일본어·중국어 전환 강화 모드** 를 켜세요. 전환 순간 Islet 의 보이지 않는 1px 창으로
키 포커스를 아주 잠깐 가져왔다가 원래 앱에 돌려줘서 입력기 변경을 다시 적용시킵니다 (macism 방식, 기본 꺼짐).

### 잠자기 방지

- 메뉴바 메뉴의 **잠자기 방지** 항목에서 **켜기 — 무기한 / 30분 / 1시간 / 2시간**, **끄기** 를 고릅니다 (설정 창의 **잠자기 방지** 탭에서도 가능).
- 켜져 있는 동안 메뉴바 아이콘이 컵(☕) 모양으로 바뀌고, 메뉴 맨 위에 "켜짐 (14:30 까지)" 처럼 상태가 표시됩니다.
- `IOPMAssertion`(`PreventUserIdleDisplaySleep`)을 잡아 화면·시스템의 유휴 잠자기를 막습니다. 뚜껑을 닫거나 직접 잠자기를 고르면 잠듭니다.
- 시간이 지나거나 Islet 을 종료하면 자동으로 꺼지며, 재시작 후에는 꺼진 상태로 시작합니다.
- 확인: 켠 상태에서 `pmset -g assertions | grep Islet`

### 윈도우 정렬

맨 앞 창을 단축키로 정렬합니다. **손쉬운 사용 권한이 필요합니다** (아래 권한 항목 참고).

| 동작 | 기본 단축키 |
| --- | --- |
| 왼쪽 / 오른쪽 절반 | ⌃⌥← / ⌃⌥→ |
| 위쪽 / 아래쪽 절반 | ⌃⌥↑ / ⌃⌥↓ |
| 최대화 | ⌃⌥↩ |
| 가운데 (크기 유지) | ⌃⌥C |
| 다음 디스플레이 (상대 위치·비율 유지) | ⌃⌥⌘→ |

- 설정 창 **윈도우 정렬** 탭에서 단축키를 바꾸거나 지울 수 있고, **기본값으로 되돌리기** 도 있습니다. 설정은 `window.shortcuts` 키에 저장됩니다.
- 메뉴바·Dock 을 뺀 영역(visibleFrame) 기준으로 정렬하며, 창이 가장 많이 걸친 화면을 기준으로 합니다.
- 다음 디스플레이는 화면을 왼쪽→오른쪽 순서로 순환합니다.

메뉴바 메뉴의 **Islet 종료** (⌘Q) 로 종료합니다.

## 권한

- **윈도우 정렬은 손쉬운 사용(Accessibility) 권한이 필요합니다.** 권한이 없으면 설정 창 윈도우 정렬 탭에 노란 안내와 **권한 요청** / **시스템 설정 열기** 버튼이 뜹니다. 시스템 설정 › 개인정보 보호 및 보안 › 손쉬운 사용에서 Islet 을 켜면 안내가 자동으로 사라집니다. 권한 없이 정렬 단축키를 누르면 권한 요청 대화상자가 뜹니다.
  - ⚠️ `scripts/build-app.sh` 는 ad-hoc 서명이라 **다시 빌드할 때마다 서명이 바뀌어 기존 권한이 무효가 될 수 있습니다.** 목록에 Islet 이 켜져 있는데도 동작하지 않으면 목록에서 Islet 을 `−` 로 지우고 다시 추가하세요 (또는 `tccutil reset Accessibility com.islet.app`). 항상 같은 경로(예: `/Applications/Islet.app`)에서 실행하는 것이 좋습니다.
- **앱 단축키·입력기 자동 전환·잠자기 방지는 별도 권한이 필요 없습니다.** 입력기 전환은 공개 API(TIS)와 앱 활성화 알림만 사용합니다.
- 앱 단축키: 전역 단축키는 Carbon `RegisterEventHotKey` 로 등록하므로 손쉬운 사용(Accessibility)·입력 모니터링 권한 없이 동작합니다.
- 다른 앱/시스템이 이미 쓰는 단축키(예: ⌘Space)는 등록에 실패하며, 설정 화면에 빨간 글씨로 표시됩니다.
- 앞으로 추가될 Alt-Tab 은 손쉬운 사용 권한, 창 미리보기는 화면 기록 권한이 필요할 예정입니다.

## 구조

```
Package.swift
Resources/Info.plist          # LSUIElement, com.islet.app, macOS 14
scripts/build-app.sh          # SwiftPM 빌드 → Islet.app 조립 → ad-hoc 서명
Sources/
  Islet/                      # 앱 본체: 진입점, 메뉴바 아이콘, 설정 창
  IsletCore/                  # 공통: IsletFeature 프로토콜, 전역 단축키(HotKeyCenter), KeyCombo, 저장·앱 선택 도우미
  Launcher/                   # 앱 단축키 (구현됨)
  InputSource/                # 앱별 입력기 자동 전환 (구현됨)
  KeepAwake/                  # 잠자기 방지 (구현됨)
  Window/                     # 윈도우 정렬 (구현됨)
  AppSwitcher/ Uninstaller/ Island/   # 기능 모듈 (스텁)
Tests/IsletTests/             # 저장소·단축키·입력 소스·잠자기 방지·창 프레임 계산 테스트
```

- 각 기능은 `IsletCore` 에만 의존하는 독립 라이브러리 타깃이고, `IsletFeature` 프로토콜(`start()` / `stop()` / `makeSettingsView()`, 선택적으로 메뉴바 메뉴 항목 `makeMenuItems()` 와 아이콘 상태 `statusSymbol`)을 구현합니다.
- 앱은 `AppDelegate.features` 목록으로 기능을 시작/종료하고 설정 창 사이드바를 구성합니다. 새 기능을 구현할 때는 해당 모듈 안의 `*Feature` 클래스를 채우고 `isImplemented` 를 `true` 로 바꾸면 됩니다.
