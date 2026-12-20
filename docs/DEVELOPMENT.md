# Islet 개발 안내

설치만 하려면 [INSTALL.md](../INSTALL.md) 를 보세요. 이 문서는 코드를 고치고 시험하는 방법을 정리합니다.

## 준비

- Apple Silicon 맥, macOS 14 이상
- Xcode 15.3+ 또는 Command Line Tools 15.3+ (Swift 5.10 이상)
- `Package.swift` 를 Xcode 로 바로 열 수 있습니다 (`Islet` 스킴).

## 자주 쓰는 명령

```sh
swift build                    # 디버그 컴파일
swift test                     # 단위 테스트 (Tests/IsletTests)
scripts/install.sh             # 릴리스 빌드 → /Applications/Islet.app 설치 → Finder 로 실행
scripts/install.sh debug       # 디버그 빌드로 설치
scripts/build-app.sh           # build.noindex/Islet.app 만 만들기 (설치·실행 안 함)
```

- 실제 동작 확인은 항상 `scripts/install.sh` 로 `/Applications` 에 설치해서 합니다. 권한(TCC)은 `/Applications/Islet.app` 과 서명 인증서 기준으로 주어지므로, `swift run` 이나 `.build/debug/Islet` 로 실행하면 권한이 필요한 기능이 동작하지 않고 설정 저장 위치도 달라집니다.
- 빌드 결과물은 Spotlight 가 색인하지 않는 `build.noindex/` 에 둡니다.
- 서명 인증서는 `scripts/signing-identity.sh` 가 고릅니다(Apple Development → 없으면 이 Mac 전용 키체인의 자체 서명 'Islet Local Signing' 을 처음 한 번 생성). 키체인 비밀번호는 Mac 마다 무작위로 만들어 로그인 키체인에 두며, 저장소에는 없습니다. 같은 인증서로 서명하므로 다시 설치해도 권한이 유지됩니다. 릴리스용 'Islet Release Signing' 은 관리자 Mac 에만 있는 별도 키입니다(`--release`).
- 모든 코드는 하드닝 런타임(`--options runtime`)으로 서명합니다. 엔타이틀먼트는 `Resources/Islet.entitlements` 의 최소 항목(Apple Events, 라이브러리 검증 끄기 — 팀 ID 없는 자체 서명이라 필요, 이유는 파일 주석)만 둡니다. 새 기능이 마이크·카메라 같은 보호 자원을 쓰면 해당 엔타이틀먼트를 더해야 합니다.
- 앱 실행은 Finder 를 통해서 합니다(`osascript -e 'tell application "Finder" to open (POSIX file "/Applications/Islet.app" as alias)'`). 셸에서 직접 띄우면 셸이 끝날 때 함께 종료될 수 있습니다.

## 화면 스냅샷 (문서·디자인 확인용)

```sh
swift build && .build/debug/Islet --snapshot /tmp/islet-snap
```

기능을 켜지 않고 설정 창의 모든 페이지, 첫 실행 안내, 메뉴바 패널, 펼친 아일랜드(음악·도구·보관함·알림), 날개 표시, 클립보드 팝업, 검색창, 앱 스위처를 실제 뷰 코드 그대로 라이트/다크 PNG 로 저장하고 종료합니다. 알림·클립보드·보관함은 예시 데이터로 그리며 실제 기록은 건드리지 않습니다. 화면 캡처를 쓰므로 실행하는 터미널에 화면 기록 권한이 필요합니다. README 이미지는 이 스냅샷을 다듬어 `docs/images/` 에 둡니다. 일부만 다시 그리려면 `--snapshot-only <이름 접두어>` 를 더합니다(예: `--snapshot-only island-notice` 는 알림 카드 — 짧은 알림·긴 제목과 본문·사진·여러 개 쌓임·마우스 올림·노치 없는 화면).

## 구조

```
Package.swift
Resources/                     Info.plist, 앱 아이콘(svg · png · icns · Icon Composer)
scripts/                       install.sh, build-app.sh, signing-identity.sh, release.sh, appcast.py,
                               build-mediaremote-adapter.sh, make-icon.py
ThirdParty/mediaremote-adapter/  지금 재생 중 정보 (BSD-3)
Sources/
  Islet/          앱 본체: 진입점(AppDelegate), 메뉴바 아이콘·패널, 설정 창, 노치·메뉴바 구성,
                  메뉴바 정리, 첫 실행 안내, 자동 업데이트(Sparkle), 스냅샷
  IsletCore/      공통: IsletFeature 프로토콜, 전역 단축키, 권한 확인, 저장 도우미, 이벤트, 레이아웃
  Island/         노치 아일랜드: 지오메트리·창·뷰, 날개 표시, 알림 카드, 알림 목록, 지금 재생 중, 보관함, 스크린샷
  Launcher/       앱 단축키
  InputSource/    앱별 입력기 자동 전환
  Window/         윈도우 정렬
  AppSwitcher/    ⌘Tab 창 스위처
  Clipboard/      클립보드 기록과 기록 팝업
  Snippets/       텍스트 스니펫
  ColorPicker/    색상 추출
  Microphone/     마이크 끄고 켜기, 마이크·카메라 사용 알림
  AppVolume/      앱별 볼륨 (Core Audio 프로세스 탭)
  Uninstaller/    앱 삭제
  KeepAwake/      잠자기 방지
  KeyboardClean/  키보드 청소
  Search/         검색창: 초성·한영 자판 매칭, 순위 학습, 계산·단위 변환, 웹 키워드, 파일 검색(시스템 색인),
                  시스템 명령, 시스템 검색 단축키 읽기·쓰기
  Display/        디스플레이별 해상도·주사율·HiDPI 전환, 커스텀 2× 가상 화면·외장 축소 미러링·복원
  VirtualDisplayBridge/ 비공개 가상 화면 API의 Objective-C ABI 격리·런타임 호환성 검사
Tests/IsletTests/ 기능별 단위 테스트
docs/             사용 안내서, 개발·릴리스 문서, README 이미지
```

각 기능은 `IsletCore` 에만 의존하는 독립 타깃이며 `IsletFeature` 프로토콜을 구현합니다.

- `start()` / `stop()` — 기능 켜기·끄기
- `makeSettingsView()` — 설정 창 페이지
- `requiredPermissions` — 필요한 권한 (설정 창의 주황 점·배너·권한 표에 쓰임)

새 기능을 더할 때는 `Package.swift` 의 `featureModules` 에 이름을 넣고, `Sources/Islet/AppDelegate.swift` 에서 기능 목록에 등록합니다. 설정은 `com.islet.app` UserDefaults 도메인에 기능별 키(`launcher.bindings`, `search.v1`, `inputSource.rules`, `window.shortcuts`, `island.settings` 등)로 저장하고, 기록성 데이터는 `~/Library/Application Support/Islet/` 아래에 둡니다.

테스트에서 UserDefaults 가 필요하면 `UserDefaults(suiteName:)` 를 직접 만들지 말고 `makeTestDefaults()` (`Tests/IsletTests/TestDefaults.swift`) 를 씁니다. 실행마다 임시 디렉터리 안에 suite 를 만들고 테스트가 끝나면 지우므로 `~/Library/Preferences` 에 plist 가 쌓이지 않습니다.

## 문서 규칙

- 사용자에게 보이는 문서와 앱 문구에는 다른 앱 이름을 쓰지 않습니다.
- 스크린샷에는 예시 데이터만 씁니다(실제 알림·실명·개인 경로가 보이지 않게).

## 릴리스

[RELEASING.md](RELEASING.md) 를 보세요. `scripts/release.sh <버전> --notes <노트.md>` 가 버전 올리기부터 GitHub 릴리스까지 처리합니다.

## 커스텀 HiDPI 검증

`swift test --filter CustomHiDPITests`는 입력 범위·정확한 2× 매칭·직접 모드 주사율 선택·내장 화면 차단·중복 적용·취소·시간 초과·분리·복원 실패 재시도를 가짜 백엔드로 검사합니다. 실제 가상 화면 생성·미러링·종료 복원·주사율은 설치한 앱으로 별도 확인해야 합니다. 비공개 API는 클래스와 사용 메서드의 반환/인자 ABI를 검사한 뒤 호출하며 호환되지 않으면 가상 경로를 차단합니다.

커스텀 경로의 CoreGraphics 구성은 `.forAppOnly`를 우선하며, 가상 미러링이 거부되면 `.forSession`으로 재시도합니다. 확인 후에도 영구 저장하지 않습니다. 가상 모드·미러링·배치 변경은 독립 트랜잭션으로 수행합니다(결합 시 일부 OS에서 오류 1010). `display.customHiDPI.v1`에는 사용자가 선택한 재실행 요청과 대상 UUID만 저장합니다. 시작할 때 요청을 먼저 소비하고 다시 확인을 받아 실패 반복을 막습니다. 강제 종료·전원 차단은 OS의 임시 구성 복구와 가상 소스 수명에 의존하며, 세션 폴백에서는 로그아웃 복구가 필요할 수 있으므로 각 OS에서 별도 검증이 필요합니다.
