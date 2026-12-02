<p align="center">
  <img src="docs/images/icon.png" width="128" height="128" alt="Islet 앱 아이콘">
</p>

<h1 align="center">Islet</h1>

<p align="center">
  <b>앱 단축키 · 입력기 자동 전환 · 윈도우 정렬 · ⌘Tab 스위처 · 노치 아일랜드를 메뉴바 앱 하나로.</b>
</p>

<p align="center">
  <img src="https://img.shields.io/badge/macOS-14%2B-000000?logo=apple&logoColor=white" alt="macOS 14+">
  <img src="https://img.shields.io/badge/Apple%20Silicon-arm64-6e6e73" alt="Apple Silicon">
  <img src="https://img.shields.io/badge/Swift-5.10-F05138?logo=swift&logoColor=white" alt="Swift 5.10">
  <img src="https://img.shields.io/badge/license-MIT-3da639" alt="MIT License">
</p>

<p align="center">
  <img src="docs/images/island-notification.png" width="720" alt="노치 양옆으로 펼쳐진 아일랜드 알림">
</p>

## 왜 만들었나

맥을 쓰면서 메뉴바에 작은 유틸리티가 하나둘 늘었습니다. 앱을 단축키로 띄우는 **Raycast**, 앱마다 한/영을 맞춰 주는 **Input Source Pro**, 노치를 다이내믹 아일랜드처럼 쓰는 **Vorssaint**, 창을 정렬하는 **Magnet**. 각자 훌륭하지만 저마다 따로 실행되고 따로 권한을 받고 따로 설정해야 합니다.

Islet 은 그중 매일 쓰는 기능만 골라 **가벼운 메뉴바 앱 하나**로 합쳤습니다. 설정은 앱 기준으로 한곳에 모이고(앱마다 단축키·입력기를 같이 지정), 권한은 어떤 기능이 무엇을 쓰는지 한 화면에서 보입니다. 노치가 있는 맥북에서는 노치가 알림·음악·빠른 도구 창이 됩니다.

## 목차

- [기능](#기능)
  - [다이내믹 아일랜드](#다이내믹-아일랜드)
  - [메뉴바 패널](#메뉴바-패널)
  - [앱 중심 설정: 단축키 + 입력기](#앱-중심-설정-단축키--입력기)
  - [윈도우 정렬](#윈도우-정렬)
  - [앱 스위처 (⌘Tab)](#앱-스위처-tab)
  - [그 밖의 도구](#그-밖의-도구)
- [요구 사항](#요구-사항)
- [설치](#설치)
- [권한 설정](#권한-설정)
- [단축키](#단축키)
- [FAQ · 알려진 한계](#faq--알려진-한계)
- [개발](#개발)
- [라이선스 · 서드파티 고지](#라이선스--서드파티-고지)

## 기능

| 기능 | 대신하는 앱 | 한 줄 설명 |
| --- | --- | --- |
| 다이내믹 아일랜드 | Vorssaint 등 | 노치 양옆에 알림·볼륨·입력기 이벤트, 펼치면 음악 컨트롤과 빠른 도구 |
| 앱 단축키 | Raycast 핫키 | 단축키 한 번으로 실행 → 앞으로 → 숨기기 토글 |
| 앱별 입력기 자동 전환 | Input Source Pro | 앱이 앞으로 오면 지정한 입력기(한/영)로, 한글 전환 안 먹는 문제 우회 포함 |
| 윈도우 정렬 | Magnet | Magnet 과 같은 기본 단축키, 화면 가장자리 드래그 스냅, 복원 |
| 앱 스위처 | AltTab | ⌘Tab 을 창 단위 썸네일 스위처로 교체 |
| 앱 삭제 | AppCleaner | 앱과 `~/Library` 잔여 파일을 찾아 휴지통으로 |
| 잠자기 방지 | Amphetamine | 30분 / 1시간 / 2시간 / 무기한 |
| 키보드 청소 | — | 정한 시간 동안 모든 키 입력 차단 |

### 다이내믹 아일랜드

노치를 감싸는 검은 섬이 알림과 상태를 보여 줍니다. 외장 모니터는 기본 꺼짐이며 설정에서 화면별로 켤 수 있습니다(노치 없는 화면에선 노치 모양 또는 알약 모양).

- **이벤트·알림은 노치 양옆 날개로** — 높이는 노치 그대로, 왼쪽에 아이콘·보낸 이, 오른쪽에 본문 또는 값(볼륨 막대·%)을 보여 줍니다. 볼륨·밝기·충전·배터리 부족·블루투스 기기 연결·입력기 전환·곡 변경·잠자기 방지·키보드 청소 이벤트가 같은 방식입니다.
- **다른 앱 알림** — 카카오톡·Slack·메시지 등 시스템 배너가 뜨면 아일랜드에도 표시합니다. 누르면 그 대화가 열리고, 원하면 시스템 배너는 숨기고 아일랜드에만 보이게 할 수 있습니다. 받은 알림은 펼친 아일랜드의 **알림** 탭에 남습니다.
- **마우스를 올리거나 클릭하면 펼침** — **[음악 | 도구]** 탭. 음악 탭은 앨범 아트·제목·진행 막대(끌어서 이동)·재생 컨트롤, 도구 탭은 잠자기 방지·키보드 청소·입력기 전환·앱 삭제·설정 바로 가기.
- Apple Music·Spotify·브라우저 등 시스템 "지금 재생 중"에 잡히는 모든 앱을 제어합니다.

<p align="center">
  <img src="docs/images/island-music.png" width="640" alt="펼친 아일랜드 — 음악 탭"><br>
  <img src="docs/images/island-tools.png" width="640" alt="펼친 아일랜드 — 도구 탭">
</p>

### 메뉴바 패널

메뉴바 아이콘을 클릭하면 제어 센터 같은 패널이 열립니다. 잠자기 방지(남은 시간 표시), 키보드 청소, 한↔영 전환, 앱 삭제, 앱별 설정, 재생 중인 음악, 권한 상태를 한눈에 봅니다. 오른쪽 클릭은 짧은 메뉴(설정 · 로그인 시 자동 실행 · 종료)입니다. 아이콘은 상태에 따라 바뀝니다(잠자기 방지 중엔 채운 캡슐, 키보드 청소 중엔 점선 캡슐).

<p align="center">
  <img src="docs/images/menubar-panel.png" width="320" alt="메뉴바 패널">
</p>

### 앱 중심 설정: 단축키 + 입력기

설정 › **앱** 에서 설치된 앱을 고르면 그 앱의 **실행 단축키**, **기본 입력기**(한 / 영 / 그 밖의 입력기), **한글 전환 강화 모드**를 한곳에서 지정합니다. 설정한 앱은 목록에 배지가 붙고, "설정된 앱만" 필터로 모아 볼 수 있습니다.

- **앱 단축키**: 앱이 꺼져 있으면 실행, 뒤에 있으면 앞으로, 이미 앞이면 숨기기. Carbon 전역 단축키라 권한이 필요 없습니다.
- **입력기 자동 전환**: 클릭·⌘Tab·단축키 등 어떤 방법으로 앱이 앞에 와도 지정한 입력기로 바뀝니다. macOS 에서 한글 입력기로 바꿀 때 메뉴바 표시만 바뀌고 실제 입력은 안 바뀌는 문제를 ASCII 경유 전환 + 재확인으로 우회하고, 그래도 안 되는 앱은 강화 모드(포커스를 잠깐 가져왔다 돌려주는 방식)로 해결합니다.

<p align="center">
  <img src="docs/images/settings-apps.png" width="720" alt="설정 — 앱 페이지">
</p>

설정 창은 시스템 설정처럼 사이드바로 기능을 나눕니다. 권한이 빠진 기능은 사이드바에 주황 점, 페이지 맨 위에 안내 배너가 뜨고, **일반** 페이지에서 권한별로 어느 기능이 쓰는지 한 표로 볼 수 있습니다.

<p align="center">
  <img src="docs/images/settings-general.png" width="720" alt="설정 — 일반 페이지 (권한 현황)">
</p>

### 윈도우 정렬

Magnet 과 같은 기본 단축키로 맨 앞 창을 절반·사분면·3분할·최대화·가운데로 보내고, 다른 디스플레이로 옮깁니다([단축키 표](#단축키)). 창 제목 막대를 끌어 화면 가장자리에 대면 미리보기가 뜨고 놓으면 정렬됩니다(모서리 → 사분면, 좌우 → 절반, 위 → 최대화, 아래 → 1/3·2/3). **복원**(⌃⌥⌫)은 Islet 이 처음 옮기기 전 위치로 되돌립니다. 모든 단축키는 설정에서 바꿀 수 있습니다.

<p align="center">
  <img src="docs/images/settings-window.png" width="720" alt="설정 — 윈도우 정렬 페이지">
</p>

### 앱 스위처 (⌘Tab)

⌘Tab 을 누르면 macOS 기본 앱 전환기 대신 **창 단위** 스위처가 마우스가 있는 모니터에 뜹니다. 썸네일(화면 기록 권한) 또는 앱 아이콘으로 보이고, 최소화된 창·다른 Space 의 창·창 없는 앱도 포함합니다. ⌘ 를 누른 채 Tab / ⇧Tab / 화살표로 고르고 ⌘ 를 떼면 전환됩니다. 짧게 눌렀다 떼면 패널 없이 직전 앱으로 돌아갑니다.

<p align="center">
  <img src="docs/images/app-switcher.png" width="720" alt="앱 스위처 (아이콘 모드)">
</p>

### 그 밖의 도구

- **앱 삭제**: `.app` 을 끌어다 놓으면 `~/Library` 의 관련 파일(Application Support, Caches, Containers, Preferences, LaunchAgents 등)을 번들 ID·이름으로 찾아 경로·용량과 함께 보여 주고, 체크한 항목만 **휴지통으로** 옮깁니다(영구 삭제 아님). 시스템 앱과 실행 중인 앱은 보호합니다.
- **잠자기 방지**: 30분 / 1시간 / 2시간 / 무기한. 켜져 있는 동안 화면·시스템 유휴 잠자기를 막고, 시간이 지나거나 Islet 을 끄면 자동으로 해제됩니다.
- **키보드 청소**: 정한 시간(기본 60초) 동안 모든 키·수정키·미디어 키 입력을 막고 화면에 해제 버튼을 띄웁니다. 마우스는 그대로 동작합니다.
- **로그인 시 자동 실행**: `/Applications` 에서 처음 실행하면 한 번 자동으로 켜집니다(설정 › 일반에서 끌 수 있음).

## 요구 사항

- **Apple Silicon(arm64)** 맥
- **macOS 14 Sonoma 이상**
- 소스에서 빌드할 때: Xcode 또는 Command Line Tools (Swift 5.10 이상)

## 설치

### A. 릴리스에서 내려받기 (권장)

1. [Releases](https://github.com/Anjiwoong/Islet/releases/latest) 에서 **Islet.zip** 을 내려받아 압축을 풉니다.
2. **Islet.app** 을 `/Applications`(응용 프로그램) 폴더로 옮깁니다.
3. 처음 실행합니다. Islet 은 Apple 공증을 받지 않은 **자체 서명** 앱이라 처음엔 Gatekeeper 가 "확인되지 않은 개발자" 경고로 막습니다. 아래 중 하나로 여세요.
   - Finder 에서 Islet.app 을 **오른쪽 클릭(또는 ⌃클릭) → 열기 → 열기**
   - 한 번 실행을 시도한 뒤 **시스템 설정 › 개인정보 보호 및 보안** 맨 아래의 **그래도 열기**
   - 터미널에서 격리 속성 제거:
     ```sh
     xattr -dr com.apple.quarantine /Applications/Islet.app
     ```
4. 메뉴바에 캡슐 모양 아이콘이 나타나면 [권한 설정](#권한-설정)으로 넘어가세요.

> 권한은 반드시 `/Applications/Islet.app` 에 주세요. 다른 위치(다운로드 폴더 등)에서 실행한 Islet 에 준 권한은 옮긴 뒤 적용되지 않습니다.

### B. 소스에서 빌드

```sh
git clone https://github.com/Anjiwoong/Islet.git
cd Islet
scripts/install.sh
```

`install.sh` 가 빌드 → 실행 중인 Islet 종료 → `/Applications/Islet.app` 으로 복사 → 실행까지 한 번에 합니다. 코드를 고친 뒤에도 같은 명령을 다시 실행하면 됩니다.

- 키체인에 Apple Development 인증서가 있으면 그것으로, 없으면 처음 한 번 만드는 로컬 자체 서명 인증서 **Islet Local Signing**(전용 키체인 `~/Library/Keychains/islet-signing.keychain-db`)으로 서명합니다. 서명 요구사항이 고정되므로 **다시 빌드·설치해도 손쉬운 사용 등 권한이 유지됩니다.**
- 직접 빌드한 앱은 격리 속성이 없어 Gatekeeper 경고가 뜨지 않습니다.

### 업데이트 · 삭제

- **업데이트**: 새 릴리스의 Islet.app 으로 덮어쓰거나, 소스 설치라면 `git pull && scripts/install.sh`. 릴리스 빌드끼리는 서명 인증서가 달라 업데이트 후 권한을 한 번 다시 켜야 할 수 있습니다(목록에 켜져 있는데 안 되면 `−` 로 지우고 다시 추가).
- **삭제**: 메뉴바 아이콘 오른쪽 클릭 → 종료 후 `/Applications/Islet.app` 을 휴지통으로. 설정은 `~/Library/Preferences/com.islet.app.plist` 에 있습니다.

## 권한 설정

필요한 권한만 켜면 됩니다. 권한이 없어도 Islet 은 실행되고, 그 권한을 쓰는 기능만 꺼진 채 설정 창에 안내가 뜹니다. 모두 **시스템 설정 › 개인정보 보호 및 보안** 에서 켭니다.

| 권한 | 필요한 기능 | 없으면 |
| --- | --- | --- |
| **손쉬운 사용** | 윈도우 정렬, 앱 스위처(⌘Tab 가로채기·창 목록), 키보드 청소, 아일랜드의 다른 앱 알림 | 해당 기능이 동작하지 않음 (⌘Tab 은 macOS 기본 전환기로) |
| **입력 모니터링** | 키보드 청소 (환경에 따라 추가로 요구) | 손쉬운 사용만으로 키보드 청소가 시작되지 않을 때 켜고 Islet 재시작 |
| **화면 및 시스템 오디오 녹음** | 앱 스위처 창 썸네일 (선택) | 썸네일 대신 앱 아이콘 표시 |
| **블루투스** | 아일랜드의 블루투스 기기(AirPods 등) 연결/해제 이벤트 | 해당 이벤트만 표시 안 함 |
| 자동화 (Music · Spotify) | 재생 정보 폴백(기본 방식이 실패할 때만) | 폴백 없이 재생 정보 없음 |

앱 단축키, 입력기 자동 전환, 잠자기 방지, 앱 삭제, 아일랜드의 음악·볼륨·밝기·전원 이벤트는 별도 권한이 필요 없습니다. 권한은 실시간으로 확인하므로 켜면 재시작 없이 바로 적용됩니다(화면 기록은 재시작이 필요할 수 있음).

## 단축키

### 기본 단축키

| 동작 | 단축키 |
| --- | --- |
| 앱 스위처 | ⌘Tab (⌘⇧Tab 역방향) — 설정에서 ⌥Tab 등 직접 지정 가능 |
| 설정 열기 (메뉴바 패널에서) | ⌘, |
| Islet 종료 (메뉴바 패널에서) | ⌘Q |
| 앱 실행/숨기기 | 앱마다 직접 지정 (설정 › 앱) |

### 앱 스위처 안에서

| 키 | 동작 |
| --- | --- |
| ⌘ 누른 채 Tab · ⇧Tab · ⌘\` · ← → ↑ ↓ | 이동 |
| ⌘ 떼기 · ↩ | 선택한 창으로 전환 |
| Esc | 취소 |

### 윈도우 정렬 (Magnet 기본값)

| 분류 | 단축키 |
| --- | --- |
| 절반 | 왼쪽 ⌃⌥← · 오른쪽 ⌃⌥→ · 위쪽 ⌃⌥↑ · 아래쪽 ⌃⌥↓ |
| 사분면 | 왼쪽 위 ⌃⌥U · 오른쪽 위 ⌃⌥I · 왼쪽 아래 ⌃⌥J · 오른쪽 아래 ⌃⌥K |
| 3분할 | 왼쪽 1/3 ⌃⌥D · 가운데 1/3 ⌃⌥F · 오른쪽 1/3 ⌃⌥G · 왼쪽 2/3 ⌃⌥E · 오른쪽 2/3 ⌃⌥T |
| 기타 | 최대화 ⌃⌥↩ · 가운데 ⌃⌥C · 복원 ⌃⌥⌫ |
| 디스플레이 이동 | 다음 ⌃⌥⌘→ · 이전 ⌃⌥⌘← |

세로 3분할, 4분할, 6분할, 가운데 2/3 같은 정렬은 기본 단축키가 없으며 설정 › 윈도우 정렬에서 지정할 수 있습니다. 단축키 녹화 시 ⌘·⌥·⌃ 중 하나 이상이 필요하고(F1~F20 은 단독 가능), 다른 앱이 이미 쓰는 조합은 빨간 글씨로 알려 줍니다.

## FAQ · 알려진 한계

<details>
<summary><b>"손상되었기 때문에 열 수 없습니다" / "확인되지 않은 개발자" 가 떠요</b></summary>

자체 서명 앱이라 그렇습니다. [설치 A-3](#a-릴리스에서-내려받기-권장) 의 방법(오른쪽 클릭 → 열기, 또는 `xattr -dr com.apple.quarantine /Applications/Islet.app`)으로 여세요.
</details>

<details>
<summary><b>손쉬운 사용을 켰는데도 윈도우 정렬이 안 돼요</b></summary>

목록의 Islet 이 다른 위치(예전 빌드, 다운로드 폴더)의 것일 수 있습니다. 목록에서 Islet 을 `−` 로 지우고 `/Applications/Islet.app` 을 다시 추가하세요. 그래도 안 되면 `tccutil reset Accessibility com.islet.app` 후 다시 켭니다.
</details>

<details>
<summary><b>Intel 맥에서도 되나요?</b></summary>

릴리스는 arm64 전용입니다. Intel 맥은 지원하지 않습니다.
</details>

**알려진 한계**

- **비공개 API 사용** — 일부 기능은 Apple 이 공개하지 않은 API 에 기대므로 macOS 업데이트로 깨질 수 있고, Mac App Store 배포는 불가능합니다.
  - 지금 재생 중 정보: macOS 15.4 부터 막힌 MediaRemote 를 [mediaremote-adapter](https://github.com/ungive/mediaremote-adapter) 방식(시스템 `/usr/bin/perl` 이 어댑터를 로드)으로 우회합니다. 실패하면 Apple Music·Spotify AppleScript 폴백으로 바뀝니다.
  - 앱 스위처: `_AXUIElementGetWindow`, SkyLight `CGSCopySpacesForWindows` (Rectangle·AltTab 과 같은 방식).
  - 내장 디스플레이 밝기: DisplayServices.
- **다른 앱 알림은 배너에 보이는 글자만** — macOS 에는 다른 앱 알림을 읽는 공개 API 가 없어, 손쉬운 사용 API 로 알림 센터 배너의 글자를 읽습니다. 그래서 **미리보기를 숨긴 앱**(시스템 설정 › 알림 › 미리보기 보기 끔)은 "알림" 같은 배너 문구만 보이고, 방해 금지 모드 등으로 배너가 뜨지 않은 알림은 표시되지 않습니다. 알림 센터 UI 구조가 바뀌는 macOS 업데이트에서 깨질 수 있습니다.
- **볼륨·밝기 HUD 중복** — 아일랜드와 macOS 기본 HUD 가 함께 뜹니다.
- **키보드 청소** — 전원 버튼·Touch ID 와 일부 기종의 하드웨어 키는 시스템이 먼저 처리해 막히지 않을 수 있습니다.
- **공증되지 않음** — Developer ID 서명·공증이 없어 첫 실행 시 Gatekeeper 확인이 필요하고, 릴리스 간 서명이 달라 업데이트 후 권한을 다시 켜야 할 수 있습니다.

## 개발

```sh
swift build        # 컴파일
swift test         # 단위 테스트
swift run Islet    # 번들 없이 실행 (번들 ID 가 없어 설정 저장 위치가 다름 — 실제 사용은 install.sh 로)
scripts/build-app.sh   # build.noindex/Islet.app 만 만들기 (디버그: scripts/build-app.sh debug)
```

`Package.swift` 를 Xcode 로 바로 열 수 있습니다(`Islet` 스킴). 화면 확인용으로 `swift build && .build/debug/Islet --snapshot <폴더>` 를 실행하면 기능을 켜지 않고 설정 창·메뉴바 패널·아일랜드·앱 스위처를 라이트/다크 PNG 로 저장합니다.

```
Package.swift
Resources/                    # Info.plist, 앱 아이콘(svg/png/icns/Icon Composer)
scripts/                      # build-app.sh, install.sh, signing-identity.sh, build-mediaremote-adapter.sh, make-icon.py
ThirdParty/mediaremote-adapter/   # 지금 재생 중 정보 우회 (BSD-3)
Sources/
  Islet/          # 앱 본체: 진입점, 메뉴바 아이콘·패널, 설정 창
  IsletCore/      # 공통: IsletFeature 프로토콜, 전역 단축키, 권한, 저장 도우미
  Launcher/       # 앱 단축키
  InputSource/    # 앱별 입력기 자동 전환
  Window/         # 윈도우 정렬
  AppSwitcher/    # ⌘Tab 스위처
  Uninstaller/    # 앱 삭제
  KeepAwake/      # 잠자기 방지
  KeyboardClean/  # 키보드 청소
  Island/         # 다이내믹 아일랜드
Tests/IsletTests/
```

각 기능은 `IsletCore` 에만 의존하는 독립 타깃이며 `IsletFeature` 프로토콜(`start()` / `stop()` / `makeSettingsView()`, `requiredPermissions`)을 구현합니다. 설정은 `com.islet.app` UserDefaults 도메인에 기능별 키(`launcher.bindings`, `inputSource.rules`, `window.shortcuts`, `island.settings` 등)로 저장됩니다.

## 라이선스 · 서드파티 고지

Islet 은 [MIT License](LICENSE) 로 배포됩니다. © 2026 Anjiwoong

포함된 서드파티 코드:

| 구성 요소 | 위치 | 라이선스 |
| --- | --- | --- |
| [mediaremote-adapter](https://github.com/ungive/mediaremote-adapter) — Jonas van den Berg | `ThirdParty/mediaremote-adapter/` | BSD 3-Clause ([LICENSE](ThirdParty/mediaremote-adapter/LICENSE)) |

Raycast, Input Source Pro, Vorssaint, Magnet, AltTab 등은 각 소유자의 상표이며 Islet 은 이들과 관련이 없습니다.
