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
| Alt-Tab 스위처 | `AppSwitcher` | ✅ 구현 |
| 앱 삭제 | `Uninstaller` | ✅ 구현 |
| 잠자기 방지 | `KeepAwake` | ✅ 구현 |
| 키보드 청소 모드 | `KeyboardClean` | ✅ 구현 |
| 다이내믹 아일랜드 (음악·이벤트, 외장 모니터 상단 중앙 포함) | `Island` | ✅ 구현 |

## 빌드 & 실행

Xcode(또는 Command Line Tools)의 Swift 5.10 이상이 필요합니다.

### 설치 (이것 한 번이면 됩니다)

```sh
scripts/install.sh
```

빌드 → 실행 중인 Islet 종료 → `/Applications/Islet.app` 으로 복사(덮어쓰기) → 실행까지 한 번에 합니다. 코드를 고친 뒤에도 같은 명령을 다시 실행하면 됩니다.

- 빌드 결과물은 Spotlight 가 색인하지 않는 `build.noindex/` 에 만들어지므로, Spotlight·Launchpad 에는 `/Applications/Islet.app` **하나만** 보입니다.
- **권한(손쉬운 사용, 화면 기록, 입력 모니터링 등)은 반드시 `/Applications/Islet.app` 에 주세요.** 시스템 설정 목록에 예전 빌드 폴더의 Islet 이 남아 있으면 `−` 로 지우세요.
- **서명:** 키체인에 Apple Development 인증서가 있으면 그것으로, 없으면 `scripts/signing-identity.sh` 가 처음 한 번 만드는 자체 서명 인증서 **Islet Local Signing**(전용 키체인 `~/Library/Keychains/islet-signing.keychain-db`, 비밀번호·승인 창 없음)으로 서명합니다. 서명 요구사항이 `identifier "com.islet.app" and certificate leaf = H"…"` 로 고정되므로 **다시 빌드·설치해도 손쉬운 사용 등 권한이 유지됩니다.** (`codesign -dr - /Applications/Islet.app` 으로 확인)
- 예전 ad-hoc 서명 버전에서 넘어올 때는 한 번만 권한을 다시 켜야 합니다. 목록에 켜져 있는데도 안 되면 `tccutil reset Accessibility com.islet.app` 후 다시 켜 주세요.
- 인증서를 지우면(전용 키체인 삭제) 새 인증서가 만들어지고 권한을 한 번 다시 줘야 합니다.

설치 없이 번들만 만들 때는 `scripts/build-app.sh` (결과: `build.noindex/Islet.app`, 디버그는 `scripts/build-app.sh debug`).

개발 중 빠르게 확인할 때:

```sh
swift build        # 컴파일만
swift test         # 단위 테스트
swift run Islet    # 번들 없이 바로 실행 (메뉴바 아이콘만 뜸, 터미널에서 Ctrl-C 로 종료)
```

Xcode 로 작업하려면 `open Package.swift` 후 `Islet` 스킴을 실행하면 됩니다.
커맨드라인 xcodebuild 도 동작합니다:

```sh
xcodebuild -scheme Islet -destination 'platform=macOS,arch=arm64' -derivedDataPath build.noindex/DerivedData build
```

> `swift run` / Xcode 실행은 `.app` 번들이 아니므로 번들 ID 가 적용되지 않습니다.
> 설정 저장 위치(UserDefaults 도메인)가 달라지니, 실제 사용·권한 확인은 `scripts/install.sh` 로 설치한 `/Applications/Islet.app` 으로 하세요.

## 사용법

### 일반 · 로그인 시 자동 실행

- `/Applications/Islet.app` 을 처음 실행하면 **로그인 시 자동 실행**이 한 번 자동으로 켜집니다 (`SMAppService.mainApp`).
- 설정 창 **일반** 탭 또는 메뉴바 메뉴의 **로그인 시 자동 실행** 체크로 켜고 끕니다. 끄면 이후에도 꺼진 채 유지됩니다.
- 시스템이 승인을 요구하면(상태 `requiresApproval`) 일반 탭에 안내와 **로그인 항목 설정 열기** 버튼이 나옵니다 (시스템 설정 › 일반 › 로그인 항목 및 확장 프로그램).
- `/Applications` 밖(빌드 폴더 등)에서 실행한 개발 빌드는 자동 등록하지 않습니다.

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

### 윈도우 정렬 (Magnet 과 같은 동작·단축키)

맨 앞 창을 단축키, 메뉴바 메뉴(**윈도우 정렬** 하위 메뉴), 드래그로 정렬합니다. **손쉬운 사용 권한이 필요합니다** (아래 권한 항목 참고).

| 분류 | 정렬 (기본 단축키) |
| --- | --- |
| 절반 | 왼쪽 ⌃⌥← · 오른쪽 ⌃⌥→ · 위쪽 ⌃⌥↑ · 아래쪽 ⌃⌥↓ |
| 사분면 | 왼쪽 위 ⌃⌥U · 오른쪽 위 ⌃⌥I · 왼쪽 아래 ⌃⌥J · 오른쪽 아래 ⌃⌥K |
| 3분할 | 왼쪽 1/3 ⌃⌥D · 가운데 1/3 ⌃⌥F · 오른쪽 1/3 ⌃⌥G · 왼쪽 2/3 ⌃⌥E · 오른쪽 2/3 ⌃⌥T · 가운데 2/3 (없음) |
| 세로 3분할 (세로 모니터) | 위쪽/가운데/아래쪽 1/3, 위쪽/아래쪽 2/3 (없음) |
| 4분할 | 첫 번째·두 번째·세 번째·마지막 1/4, 왼쪽/오른쪽 3/4 (없음) |
| 6분할 | 위·아래 × 왼쪽·가운데·오른쪽 1/6 (없음) |
| 기타 | 최대화 ⌃⌥↩ · 가운데(크기 유지) ⌃⌥C · 복원 ⌃⌥⌫ |
| 디스플레이 | 다음 ⌃⌥⌘→ · 이전 ⌃⌥⌘← (상대 위치·비율 유지) |

"(없음)" 은 Magnet 에도 기본 단축키가 없는 정렬로, 설정 창 **윈도우 정렬** 탭에서 지정할 수 있습니다.
Magnet 공식 사이트(magnet.crowdcafe.com)에는 기본 단축키 표가 없어, 위 기본값은 Magnet 앱의 알려진 기본값을 따랐습니다.

- **복원**: Islet 이 창을 처음 옮기기 전 위치·크기를 창별로 기억했다가 되돌립니다. 여러 번 연달아 정렬해도 처음 위치로 돌아가고, 정렬 뒤 직접 옮겼다면 그 위치를 새 기준으로 삼습니다 (Islet 을 재시작하면 기억은 사라짐).
- **드래그 스냅** (기본 켜짐, 설정에서 끌 수 있음): 창 제목 막대를 끌어 마우스를 화면 가장자리에 대면 반투명 미리보기가 뜨고, 놓으면 정렬됩니다 (Magnet 문서 기준 배치).
  - 모서리 → 사분면, 왼쪽·오른쪽 가장자리 → 절반, 위쪽 가장자리 → 최대화
  - 아래쪽 가장자리 → 왼쪽/가운데/오른쪽 1/3, 아래 가장자리를 따라 옆 칸으로 밀면 2/3
  - 세로 모니터: 좌우 가장자리 → 위/가운데/아래 1/3, 아래 가장자리 → 아래쪽 절반
- 단축키를 바꾸거나 지울 수 있고 **단축키 기본값으로 되돌리기** 도 있습니다. 설정은 `window.shortcuts`, `window.snapEnabled` 키에 저장됩니다.
- 메뉴바·Dock 을 뺀 영역(visibleFrame) 기준으로 정렬하며, 창이 가장 많이 걸친 화면을 기준으로 합니다. 경계는 반올림해 이웃한 영역끼리 틈이 없습니다.

### 다이내믹 아일랜드

- 기본으로 **맥북 내장(노치) 화면에만** 상단 가운데에 뜹니다. 외장 모니터는 기본 꺼짐이며 설정에서 화면별로 켤 수 있습니다.
  - 노치 화면: 노치를 감싸는 모양 (재생 중이면 왼쪽에 앨범 아트, 오른쪽에 재생 표시 막대).
  - 노치 없는 화면을 켠 경우: 화면 맨 위에 노치처럼 붙는 모양(기본, 메뉴바 높이) 또는 메뉴바 아래 알약 — 설정에서 선택.
  - 노치 화면이 없을 때(뚜껑을 닫고 외장 모니터만 쓸 때)는 아일랜드를 띄우지 않습니다. **"노치 화면이 없을 때 이벤트만 주 모니터에 잠깐 표시"** 옵션(기본 꺼짐)을 켜면 볼륨·입력기 등 이벤트만 주 모니터 상단에 2초 정도 보였다 사라집니다.
- **마우스를 올리거나 클릭**하면 펼쳐집니다 (클릭하면 고정, 바깥을 클릭하면 접힘). 설정에서 "올리면 펼치기"를 끄면 클릭으로만 펼칩니다.
- **음악 컨트롤**: 제목·아티스트·앨범·앨범 아트, 재생/일시정지·이전·다음, 진행 막대(끌어서 이동). Apple Music·Spotify·브라우저 등 시스템 "지금 재생 중"에 잡히는 모든 앱이 대상입니다.
- **이벤트 표시** (약 2초): 잠자기 방지 켜짐/꺼짐, 입력기 전환, 키보드 청소 시작/끝, 곡 변경, 충전 연결/분리·배터리 부족(20·10·5%), 블루투스 기기(AirPods 등) 연결/해제, 볼륨·음소거, 내장 디스플레이 밝기. 종류별로 끌 수 있고 **테스트 이벤트 보내기** 버튼이 있습니다.
- 설정 창 **다이내믹 아일랜드** 탭: 화면별 켜기/끄기(기본: 노치 화면만), 노치 없을 때 이벤트 표시, 노치 없는 화면 위치, 전체화면 앱에서 숨기기(기본 켬), 음악 표시, 이벤트 종류. 설정은 `island.settings` 키에 저장됩니다.

**지금 재생 중 정보를 읽는 방법:** macOS 15.4 부터 일반 앱은 비공개 MediaRemote 프레임워크를 쓸 수 없게 막혔습니다.
Islet 은 [mediaremote-adapter](https://github.com/ungive/mediaremote-adapter)(BSD-3, `ThirdParty/` 에 포함) 방식으로 우회합니다:
MediaRemote 사용이 허용된 시스템 바이너리 `/usr/bin/perl` 이 어댑터 프레임워크를 로드해 재생 정보를 JSON 으로 내보내고, Islet 은 그 출력을 읽고 `send`/`seek` 명령으로 제어합니다.
`scripts/build-app.sh` 가 어댑터를 빌드해 `Islet.app/Contents/Resources/MediaRemoteAdapter/` 에 넣습니다 (`swift run` 으로 실행할 때는 먼저 `scripts/build-mediaremote-adapter.sh` 를 한 번 실행).
어댑터가 없거나 오류로 끝나면 **Apple Music·Spotify AppleScript 폴백**(1.5초마다 조회)으로 자동 전환하며, 설정 탭의 "정보 출처"에 현재 방식이 표시됩니다.

**다른 앱 알림은 표시하지 않습니다 (한계).** macOS 에는 다른 앱의 시스템 알림을 읽거나 가로채는 공개 API 가 없습니다 (`UNUserNotificationCenter` 는 자기 앱 알림만 다룸). 검토한 우회책과 채택하지 않은 이유:
- 알림 센터 데이터베이스(`~/Library/Group Containers/group.com.apple.usernoted/db2/db`) 읽기 — 전체 디스크 접근 권한이 필요하고, 비공개 형식이라 OS 업데이트마다 깨질 수 있으며 실시간이 아님.
- 손쉬운 사용 API 로 알림 센터 배너 창의 글자 읽기 — 배너가 이미 화면에 뜬 뒤라 의미가 적고, 시스템 UI 구조가 바뀌면 깨짐.
- 비공개 usernoted XPC/프레임워크 — Apple 전용 권한(entitlement)이 필요해 서드파티 앱은 사용 불가.
그래서 Islet 자체 이벤트와 시스템 상태 변화(전원·블루투스·볼륨·밝기)만 표시합니다. 볼륨·밝기를 바꾸면 macOS 기본 HUD 도 함께 뜹니다.

### 키보드 청소 모드

- 메뉴바 메뉴 **키보드 청소 모드 시작 (1:00)** 또는 설정 창 **키보드 청소** 탭의 **지금 시작**.
- 모든 화면에 반투명 오버레이(안내 문구·남은 시간·**해제** 버튼)가 뜨고, 그동안 **모든 키 입력**(일반 키, ⌘⌥⌃⇧·Fn·Caps Lock 같은 수정키, 볼륨·밝기·재생 같은 미디어 키)을 `CGEventTap` 으로 막습니다.
- 마우스·트랙패드는 그대로 동작하므로 화면의 **해제** 버튼으로 언제든 끝낼 수 있고, 정한 시간(기본 60초, 10초~10분, 설정 탭에서 변경)이 지나면 자동으로 해제됩니다. Islet 을 종료해도 해제됩니다.
- 켜져 있는 동안 메뉴바 아이콘이 키보드 모양으로 바뀝니다.
- **손쉬운 사용 권한이 필요합니다.** 권한이 없거나 이벤트 탭 생성에 실패하면 시작하지 않고 이유를 알려 줍니다 (메뉴에서 시작한 경우 경고창 + 시스템 설정 열기).
- 전원 버튼·Touch ID 와 일부 기종의 내장 키보드 하드웨어 키는 시스템이 먼저 처리해 막히지 않을 수 있습니다.
- 설정은 `keyboardClean.durationSeconds` 키에 저장됩니다.

### 앱 스위처 (⌘Tab 대체)

- 기본 단축키는 **⌘Tab** 으로, macOS 기본 앱 전환기 대신 Islet 스위처가 뜹니다 (AltTab 과 같은 CGEventTap 방식, **손쉬운 사용 권한 필요**).
  - 권한이 없거나 탭을 만들지 못하면 macOS 기본 ⌘Tab 이 그대로 동작하고 설정 탭에 안내가 나옵니다. 권한을 켜면 재시작 없이 3초 안에 자동으로 바뀝니다.
  - ⌘Q·⌘W·⌘⌥Tab 등 다른 조합은 그대로 앱에 전달됩니다. 시스템이 탭을 끄면(시간 초과) 바로 다시 켭니다.
  - 설정 **앱 스위처** 탭에서 "직접 지정"을 고르면 예전처럼 원하는 단축키(기본 ⌥Tab, 권한 불필요)를 쓸 수 있습니다. 예전 ⌥Tab 설정은 이번 업데이트에서 한 번 ⌘Tab 으로 바뀝니다.
- 마우스가 있는 모니터 가운데에 열린 창 목록(썸네일 또는 앱 아이콘 + 창 제목)이 뜹니다.
- ⌘ 를 누른 채 **Tab / ⇧Tab / ⌘` / ← → ↑ ↓** 로 이동하고, **⌘ 를 떼면** 선택한 창이 앞으로 옵니다. ↩ 바로 전환, Esc 취소, 클릭으로도 선택할 수 있습니다.
- 처음 선택은 두 번째 항목(직전 창)이라, ⌘Tab 을 짧게 눌렀다 떼면 바로 직전 창으로 돌아갑니다 (0.12초 안에 떼면 목록을 띄우지 않음). ⌘⇧Tab 으로 열면 마지막 항목부터 시작합니다.
- 최소화된 창(− 표시), 다른 Space 의 창(⧉ 표시), 창이 없는 앱도 포함합니다. 다른 Space 의 창을 고르면 해당 Space 로 이동한 뒤 그 창을 올립니다.
- 설정 창 **앱 스위처** 탭에서 단축키 방식(⌘Tab / 직접 지정)과 썸네일 표시 여부를 바꿀 수 있습니다. 설정은 `appSwitcher.settings` 키에 저장됩니다.
- 권한: 창 목록·최소화 창·특정 창 올리기에 **손쉬운 사용**, 썸네일에 **화면 기록** 권한이 필요합니다. 화면 기록 권한이 없으면 앱 아이콘만 표시합니다. 손쉬운 사용 권한이 없으면 현재 화면에 보이는 창만, 앱 단위로 전환합니다.
- 구현 메모: 창과 CGWindowID 연결에 `_AXUIElementGetWindow`, 다른 Space 창 판별에 SkyLight `CGSCopySpacesForWindows` 비공개 API 를 씁니다 (Rectangle·AltTab 등이 쓰는 방식, 없으면 다른 Space 창만 빠짐). 썸네일은 ScreenCaptureKit 으로 찍습니다.

### 앱 삭제

1. 설정 → **앱 삭제** 탭에 `.app` 을 끌어다 놓거나 **앱 선택…**
2. 앱 본체와 `~/Library` 의 관련 파일을 찾아 경로·이유·용량을 보여 줍니다. 찾는 위치:
   Application Support, Application Scripts, Caches, Containers, Group Containers, Preferences(+ByHost), Saved Application State, LaunchAgents, HTTPStorages, WebKit, Cookies, Logs, CrashReporter
   - **번들 ID 일치**: `com.foo.App`, `com.foo.App.plist`, `com.foo.App.savedState`, `TEAMID.com.foo.App`, `group.com.foo.App` 등 (`com.foo.AppPro` 같은 다른 앱은 제외)
   - **이름 일치**: Application Support·Caches·Logs 에서만, 앱 이름(3자 이상)과 정확히 같은 항목
3. 체크한 항목만 **휴지통으로 이동** (확인 대화상자 후 `NSWorkspace.recycle`). 영구 삭제하지 않으므로 휴지통에서 되살릴 수 있습니다.
- 앱이 실행 중이면 이동 버튼이 꺼지고 **종료** 버튼이 나옵니다.
- macOS 시스템 앱(`/System/…` 또는 `com.apple.*`)과 Islet 자신은 삭제할 수 없습니다.
- 각 항목의 돋보기 버튼으로 Finder 에서 위치를 확인할 수 있습니다.

메뉴바 메뉴의 **Islet 종료** (⌘Q) 로 종료합니다.

## 권한

- **윈도우 정렬은 손쉬운 사용(Accessibility) 권한이 필요합니다.** 권한이 없으면 설정 창 윈도우 정렬 탭에 노란 안내와 **권한 요청** / **시스템 설정 열기** 버튼이 뜹니다. 시스템 설정 › 개인정보 보호 및 보안 › 손쉬운 사용에서 Islet 을 켜면 안내가 자동으로 사라집니다. 권한 없이 정렬 단축키를 누르면 권한 요청 대화상자가 뜹니다.
  - 권한은 실시간으로 확인하므로 허용하면 재시작 없이 바로 동작합니다. 권한이 없을 때 단축키를 누르면 시스템 안내는 처음 한 번만 뜨고, 그 뒤로는 비프음만 나며 설정 창 해당 탭에 안내 배너가 보입니다.
  - 고정 인증서로 서명하므로 재설치해도 권한이 유지됩니다 (위 '설치' 의 서명 항목 참고). `scripts/install.sh` 로 설치해 항상 `/Applications/Islet.app` 에서 실행하세요.
- **앱 스위처**는 ⌘Tab 가로채기와 창 목록에 손쉬운 사용 권한을 씁니다 (없으면 macOS 기본 ⌘Tab 이 동작하고, '직접 지정' 단축키로는 보이는 창만 앱 단위로 전환). 썸네일은 **화면 및 시스템 오디오 녹음** 권한이 필요하며, 없으면 아이콘만 보입니다. 설정 창 앱 스위처 탭에 두 권한의 안내·요청 버튼이 있습니다. 화면 기록 권한은 켠 뒤 Islet 을 재시작해야 적용될 수 있습니다.
- **앱 삭제**는 기본적으로 권한이 필요 없지만, 다른 앱의 `~/Library/Containers` 등을 읽거나 옮길 때 macOS 가 "다른 앱의 데이터에 접근" 확인을 띄울 수 있고, `/Applications` 의 앱이 root 소유(일부 App Store·설치 프로그램 앱)이면 휴지통 이동이 실패할 수 있습니다 (실패 메시지가 표시됩니다 — 그때는 Finder 에서 삭제). 시스템 설정 › 개인정보 보호 및 보안 › 앱 관리 권한을 요구할 수도 있습니다.
- **키보드 청소 모드**는 키 입력을 가로채 막기 위해 **손쉬운 사용** 권한이 필요합니다 (활성 `CGEventTap`). 환경에 따라 **입력 모니터링** 권한을 추가로 요구할 수 있으니, 권한을 켰는데도 시작이 실패하면 시스템 설정 › 개인정보 보호 및 보안 › 입력 모니터링에서도 Islet 을 켜고 재시작하세요.
- **다이내믹 아일랜드**: 기본 표시·음악 정보(MediaRemote 어댑터)·전원·볼륨·밝기는 권한이 필요 없습니다. 블루투스 기기 알림은 처음에 **블루투스** 권한을, AppleScript 폴백을 쓸 때는 Music/Spotify **자동화** 권한("Islet 이 Spotify 를 제어하려고 합니다")을 묻습니다. 밝기는 비공개 DisplayServices 함수로 내장 디스플레이만 읽습니다.
- **앱 단축키·입력기 자동 전환·잠자기 방지는 별도 권한이 필요 없습니다.** 입력기 전환은 공개 API(TIS)와 앱 활성화 알림만 사용합니다.
- 앱 단축키: 전역 단축키는 Carbon `RegisterEventHotKey` 로 등록하므로 손쉬운 사용(Accessibility)·입력 모니터링 권한 없이 동작합니다.
- 다른 앱/시스템이 이미 쓰는 단축키(예: ⌘Space)는 등록에 실패하며, 설정 화면에 빨간 글씨로 표시됩니다.

## 구조

```
Package.swift
Resources/Info.plist          # LSUIElement, com.islet.app, macOS 14, 자동화·블루투스 사용 설명
scripts/build-app.sh          # SwiftPM 빌드 → 어댑터 빌드 → build.noindex/Islet.app 조립 → 고정 인증서로 서명
scripts/signing-identity.sh   # 서명 인증서 선택 (Apple Development 또는 자체 서명 'Islet Local Signing' 생성)
scripts/build-mediaremote-adapter.sh  # ThirdParty/mediaremote-adapter → build.noindex/MediaRemoteAdapter
scripts/install.sh            # 빌드 → 실행 중인 Islet 종료 → /Applications 에 설치 → 실행
ThirdParty/mediaremote-adapter/       # 지금 재생 중 정보 우회 (BSD-3, VENDORED.md 참고)
Sources/
  Islet/                      # 앱 본체: 진입점, 메뉴바 아이콘, 설정 창
  IsletCore/                  # 공통: IsletFeature 프로토콜, 전역 단축키(HotKeyCenter), KeyCombo, 단축키 녹화 UI, 권한 안내, 저장·앱 선택 도우미
  Launcher/                   # 앱 단축키 (구현됨)
  InputSource/                # 앱별 입력기 자동 전환 (구현됨)
  KeepAwake/                  # 잠자기 방지 (구현됨)
  Window/                     # 윈도우 정렬 (구현됨)
  AppSwitcher/                # Alt-Tab 스위처 (구현됨)
  Uninstaller/                # 앱 삭제 (구현됨)
  KeyboardClean/              # 키보드 청소 모드 (구현됨)
  Island/                     # 다이내믹 아일랜드 (구현됨)
Tests/IsletTests/             # 저장소·단축키·입력 소스·잠자기 방지·창 프레임 계산·스위처 항목·관련 파일 매칭·스냅 영역·복원·키보드 청소·아일랜드 배치·재생 정보 해석·전원 이벤트 테스트
```

- 각 기능은 `IsletCore` 에만 의존하는 독립 라이브러리 타깃이고, `IsletFeature` 프로토콜(`start()` / `stop()` / `makeSettingsView()`, 선택적으로 메뉴바 메뉴 항목 `makeMenuItems()` 와 아이콘 상태 `statusSymbol`)을 구현합니다.
- 앱은 `AppDelegate.features` 목록으로 기능을 시작/종료하고 설정 창 사이드바를 구성합니다. 새 기능을 구현할 때는 해당 모듈 안의 `*Feature` 클래스를 채우고 `isImplemented` 를 `true` 로 바꾸면 됩니다.
