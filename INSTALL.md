# Islet 설치 안내

이 문서는 사람과 AI 코딩 에이전트가 똑같이 따라 할 수 있게 썼습니다. 단계마다 **실행할 명령**과 **성공했는지 확인하는 방법**이 있습니다. 위에서부터 순서대로 진행하세요.

> **에이전트에게:** 각 단계의 "확인" 이 통과해야 다음 단계로 넘어갑니다. 통과하지 않으면 [문제 해결](#문제-해결)을 보고, 그래도 안 되면 멈추고 사람에게 출력 내용을 보여 주세요. [4단계](#4-사람이-직접-해야-하는-일)는 macOS 보안 정책상 에이전트가 대신할 수 없으니, 사람에게 목록을 그대로 전달하세요.

설치 방법은 두 가지입니다.

| 방법 | 언제 | 필요한 것 |
| --- | --- | --- |
| **A. 소스에서 빌드** (`scripts/install.sh`) | 저장소를 받았을 때, 에이전트에게 맡길 때 | Xcode 또는 Command Line Tools |
| **B. 릴리스 zip** | 빌드 없이 바로 쓰고 싶을 때 | 없음 |

---

## 1. 요구 사항 확인

```sh
uname -m                     # arm64
sw_vers -productVersion      # 14.0 이상
```

**확인:** `arm64` 이고 macOS 버전이 14 이상이어야 합니다. Intel 맥(`x86_64`)은 지원하지 않습니다.

방법 A(소스 빌드)라면 개발 도구도 확인합니다.

```sh
xcode-select -p              # 경로가 나오면 설치됨
swift --version              # Swift 5.10 이상
git --version
```

**확인:** `swift --version` 이 5.10 이상(Xcode 15.3 / Command Line Tools 15.3 이상)이면 됩니다.

- `xcode-select -p` 가 실패하면 `xcode-select --install` 을 실행합니다. 설치 창이 뜨므로 **사람이 "설치" 를 눌러야 합니다.**
- Xcode 라이선스 동의가 필요하다는 오류가 나오면 `sudo xcodebuild -license accept` (관리자 비밀번호 필요 — 사람이 실행).
- Xcode 가 있으면 앱 아이콘을 최신 형식(다크 모드·유리 효과)으로 컴파일합니다. Command Line Tools 만 있어도 빌드는 됩니다.

---

## 2. 설치 — 방법 A: 소스에서 빌드 (권장)

```sh
git clone https://github.com/Anjiwoong/Islet.git
cd Islet
scripts/install.sh
```

이미 저장소 안에 있다면 `scripts/install.sh` 만 실행하면 됩니다. 처음엔 의존성(Sparkle)을 내려받고 릴리스 빌드를 하느라 몇 분 걸릴 수 있습니다.

`install.sh` 가 하는 일:

1. **서명 인증서 준비** — 키체인에 Apple Development 인증서가 있으면 그것을 쓰고, 없으면 처음 한 번 이 Mac 전용 자체 서명 인증서 **Islet Local Signing** 을 만들어 전용 키체인(`~/Library/Keychains/islet-local-signing.keychain-db`)에 넣습니다. 그 키체인의 비밀번호는 무작위로 만들어 로그인 키체인('Islet local signing keychain' 항목)에 보관하므로 비밀번호 입력이나 승인 창은 뜨지 않습니다. 같은 인증서로 서명하므로 **다시 빌드·설치해도 권한이 유지됩니다.** 예전 버전이 만든 `islet-signing.keychain-db`(모두에게 같은 공개 비밀번호)는 발견하면 지우므로, 그때 한 번은 권한을 다시 켜야 합니다.
2. 릴리스 빌드 → `build.noindex/Islet.app`
3. 실행 중인 Islet 종료
4. `/Applications/Islet.app` 으로 복사(덮어쓰기)
5. Finder 를 통해 실행

**확인:**

```sh
test -d /Applications/Islet.app && echo 설치됨
/usr/libexec/PlistBuddy -c 'Print :CFBundleShortVersionString' /Applications/Islet.app/Contents/Info.plist
codesign -dr - /Applications/Islet.app 2>&1 | grep -q 'certificate leaf' && echo 고정 인증서로 서명됨
codesign -dv /Applications/Islet.app 2>&1 | grep -q 'flags=0x10000(runtime)' && echo 하드닝 런타임
pgrep -x Islet >/dev/null && echo 실행 중
```

다섯 줄이 모두 나오면 성공입니다. 마지막 출력에 `설치 완료 및 실행: /Applications/Islet.app` 이 보이고, 메뉴바에 캡슐 모양 아이콘이 생깁니다. 처음 설치라면 첫 실행 안내 창이 뜹니다.

코드를 고친 뒤나 새 버전을 받은 뒤(`git pull`)에도 `scripts/install.sh` 를 다시 실행하면 됩니다.

---

## 2. 설치 — 방법 B: 릴리스 zip

1. [최신 릴리스](https://github.com/Anjiwoong/Islet/releases/latest)에서 **Islet.zip** 을 내려받습니다. 다른 곳에서 받은 파일은 쓰지 마세요.
2. **먼저 진짜 파일인지 확인합니다.** 릴리스 노트 끝의 '받은 파일 확인'에 적힌 SHA-256 과 같아야 합니다.
   ```sh
   shasum -a 256 ~/Downloads/Islet.zip      # 릴리스 노트(또는 Islet.zip.sha256)의 값과 비교
   ```
   값이 다르면 열지 말고 지우세요.
3. 압축을 풀고 **Islet.app** 을 **응용 프로그램**(`/Applications`) 폴더로 옮깁니다.
4. 서명 인증서도 확인합니다. `Authority=Islet Release Signing` 이 나와야 합니다(인증서 지문은 릴리스 노트와 비교).
   ```sh
   codesign -dvv /Applications/Islet.app 2>&1 | grep Authority
   codesign --verify --deep --strict /Applications/Islet.app && echo 서명 정상
   ```
5. 처음 한 번은 Gatekeeper 확인을 거쳐 엽니다([Gatekeeper](#gatekeeper-경고가-뜰-때) 참고). Islet 은 아직 Apple 공증을 받지 않았습니다.

터미널(에이전트)로 하려면 — 체크섬이 맞을 때만 다음 단계로 갑니다:

```sh
T=$(mktemp -d)
gh release download --repo Anjiwoong/Islet --pattern Islet.zip --pattern Islet.zip.sha256 --dir "$T"
(cd "$T" && shasum -a 256 -c Islet.zip.sha256) || { echo "체크섬이 다릅니다 — 설치를 멈춥니다"; exit 1; }
ditto -x -k "$T/Islet.zip" "$T"
codesign --verify --deep --strict "$T/Islet.app" && codesign -dvv "$T/Islet.app" 2>&1 | grep 'Authority=Islet Release Signing'
pgrep -x Islet >/dev/null && osascript -e 'tell application id "com.islet.app" to quit'
rm -rf /Applications/Islet.app && ditto "$T/Islet.app" /Applications/Islet.app
```

Gatekeeper 확인(아래)은 **사람이** 합니다. `xattr` 로 격리 표시를 지우는 방법은 위 확인을 모두 통과했을 때만 쓰세요.

**확인:** 방법 A 의 확인 명령 중 앞의 두 줄(설치됨, 버전)이 나오면 됩니다. 그다음 3단계로 실행합니다.

> 릴리스 zip(Islet Release Signing)과 소스 빌드(이 Mac 의 Islet Local Signing)는 서명 인증서가 다릅니다. 둘 사이를 오가면 권한을 한 번 다시 켜야 합니다([권한이 풀릴 때](#권한이-풀리거나-켜져-있는데-동작하지-않을-때)).

---

## 3. 실행

`install.sh` 는 설치 후 자동으로 실행합니다. 따로 실행하거나 다시 켤 때는 **Finder 를 통해** 엽니다.

```sh
osascript -e 'tell application "Finder" to open (POSIX file "/Applications/Islet.app" as alias)'
```

**확인:** `pgrep -x Islet` 가 프로세스 번호를 출력합니다.

> **에이전트에게:** 셸에서 `open /Applications/Islet.app` 이나 실행 파일을 직접 실행하지 마세요. 그 셸(에이전트 세션)이 끝날 때 같은 프로세스 그룹으로 묶인 Islet 까지 함께 종료될 수 있습니다. Finder 를 거치면 셸과 분리되어 계속 실행됩니다.

처음 `/Applications` 에서 실행하면 로그인 시 자동 실행이 한 번 켜집니다(설정 › 일반에서 끌 수 있음).

---

## 4. 사람이 직접 해야 하는 일

macOS 는 개인정보 권한(TCC)을 프로그램이 대신 켜는 것을 막습니다. 아래는 **에이전트가 할 수 없고, 사람이 직접 눌러야 합니다.** 필요한 기능의 권한만 켜면 되고, 권한이 없어도 Islet 은 실행됩니다.

첫 실행 안내 창이 권한을 하나씩 안내합니다. 안내를 닫았다면 설정 › **일반** › 첫 실행 안내 › **다시 보기** 를 누르거나, 아래 표대로 **시스템 설정 › 개인정보 보호 및 보안** 에서 켭니다. 목록에 **Islet** 이 있으면 스위치를 켜고, 없으면 `+` 로 `/Applications/Islet.app` 을 추가합니다.

| 권한 | 켜면 쓸 수 있는 기능 | 바로 여는 명령 (에이전트가 창을 열어 줄 수는 있음) |
| --- | --- | --- |
| 손쉬운 사용 | 윈도우 정렬, ⌘Tab 앱 스위처, 키보드 청소, 노치 알림, 클립보드 붙여넣기, 스니펫 | `open "x-apple.systempreferences:com.apple.preference.security?Privacy_Accessibility"` |
| 입력 모니터링 | 텍스트 스니펫, 키보드 청소(환경에 따라) | `open "x-apple.systempreferences:com.apple.preference.security?Privacy_ListenEvent"` |
| 화면 및 시스템 오디오 녹음 | 앱 스위처 창 썸네일 (선택) | `open "x-apple.systempreferences:com.apple.preference.security?Privacy_ScreenCapture"` |
| 블루투스 | 이어폰 등 기기 연결 표시 (선택) | `open "x-apple.systempreferences:com.apple.preference.security?Privacy_Bluetooth"` |
| 시스템 오디오 녹음 | 앱별 볼륨 — 처음 볼륨을 바꿀 때 macOS 가 묻는 창에서 **허용** | — |

그 밖에 사람이 해야 하는 일:

- 방법 B 에서 체크섬·인증서를 확인한 뒤 Gatekeeper 경고의 **그래도 열기** 누르기
- `xcode-select --install` 설치 창의 **설치**, `sudo` 가 필요한 명령의 비밀번호 입력
- 키체인 접근 허용 창이 뜨면 **항상 허용** (보통 뜨지 않음)

**확인:** Islet 설정 창(메뉴바 아이콘 → 설정)의 **일반** 페이지에서 각 권한 옆에 초록 체크가 보이면 됩니다. 사이드바에 주황 점이 남아 있는 기능은 아직 권한이 없는 것입니다. 권한은 실시간으로 반영되며, 화면 기록만 Islet 을 다시 시작해야 할 수 있습니다.

---

## 문제 해결

### 권한이 풀리거나, 켜져 있는데 동작하지 않을 때

목록의 Islet 이 다른 위치(예전 빌드, 다운로드 폴더)나 다른 서명의 것일 수 있습니다.

1. Islet 을 종료합니다(메뉴바 아이콘 오른쪽 클릭 → 종료).
2. 해당 권한 목록에서 Islet 을 선택하고 `−` 로 지운 뒤, `+` 로 `/Applications/Islet.app` 을 다시 추가하고 켭니다.
3. 그래도 안 되면 권한 기록을 지우고 처음부터 다시 켭니다.
   ```sh
   tccutil reset Accessibility com.islet.app
   tccutil reset ListenEvent com.islet.app
   tccutil reset ScreenCapture com.islet.app
   ```
4. 3단계 명령으로 Islet 을 다시 실행하고 권한을 켭니다(사람).

소스 빌드에서 재설치할 때마다 권한이 풀린다면, 서명이 고정되지 않은 것입니다. `codesign -dr - /Applications/Islet.app` 출력에 `certificate leaf` 가 있어야 합니다. `cdhash` 만 보이면 `SIGN_IDENTITY=-` 같은 환경 변수가 설정되어 있지 않은지 확인하고 `scripts/install.sh` 를 다시 실행하세요.

### Gatekeeper 경고가 뜰 때

"확인되지 않은 개발자" 또는 "손상되었기 때문에 열 수 없습니다" 는 Apple 공증을 받지 않은 앱을 인터넷에서 받았을 때 뜹니다(소스에서 직접 빌드하면 뜨지 않습니다). 이 확인을 넘기기 전에 **반드시** [방법 B](#2-설치--방법-b-릴리스-zip) 의 SHA-256 과 서명 인증서 확인을 먼저 하세요. Gatekeeper 를 넘기면 macOS 가 이 앱을 더는 검사하지 않습니다.

1. 한 번 실행을 시도한 뒤 **시스템 설정 › 개인정보 보호 및 보안** 맨 아래의 **그래도 열기** (macOS 15 이상)
2. macOS 14: Finder 에서 **오른쪽 클릭 → 열기 → 열기**

> **주의:** 터미널의 `xattr -dr com.apple.quarantine /Applications/Islet.app` 도 같은 효과지만, 위 확인 없이 쓰면 바꿔치기된 앱도 아무 경고 없이 열립니다. 체크섬과 인증서가 릴리스 노트와 같을 때만, 사람이 직접 판단해 쓰세요.

### 빌드가 실패할 때

| 증상 | 해결 |
| --- | --- |
| `xcrun: error: invalid active developer path` | `xcode-select --install` (사람이 설치 창 확인) |
| Xcode 라이선스 오류 | `sudo xcodebuild -license accept` (사람) |
| Swift 버전이 5.10 미만 | Xcode 또는 Command Line Tools 를 최신으로 업데이트 |
| 의존성(Sparkle) 내려받기 실패 | 네트워크 확인 후 `swift package resolve` 를 실행하고 다시 `scripts/install.sh` |
| `기존 /Applications/Islet.app 를 지울 수 없습니다` | 시스템 설정 › 개인정보 보호 및 보안 › **앱 관리** 에서 터미널(또는 에이전트를 실행하는 앱)을 허용하거나, Finder 에서 Islet.app 을 휴지통으로 옮긴 뒤 다시 실행 (사람) |
| 서명 인증서 오류 | `security delete-keychain ~/Library/Keychains/islet-local-signing.keychain-db` 후 다시 `scripts/install.sh` — 인증서가 새로 만들어지므로 **권한을 한 번 다시 켜야 합니다** |

### 다시 설치하기

```sh
scripts/install.sh            # 덮어써서 다시 설치 (권한 유지)
```

완전히 처음부터 다시 설치하려면 Islet 을 종료하고 앱과 설정을 지운 뒤 2단계부터 진행합니다.

```sh
osascript -e 'tell application id "com.islet.app" to quit'
rm -rf /Applications/Islet.app
defaults delete com.islet.app                       # 설정 지우기 (선택)
rm -rf ~/Library/Application\ Support/Islet          # 클립보드 기록·보관함·알림 목록 지우기 (선택)
```

### 업데이트와 삭제

- **업데이트** — 앱이 하루 한 번 새 버전을 확인하고 설치할지 묻습니다(설정 › 일반 › 지금 확인). 소스 설치라면 `git pull && scripts/install.sh`.
- **삭제** — 메뉴바 아이콘 오른쪽 클릭 → 종료 후 `/Applications/Islet.app` 을 휴지통으로. 위의 "다시 설치하기" 명령으로 설정과 기록까지 지울 수 있습니다.
