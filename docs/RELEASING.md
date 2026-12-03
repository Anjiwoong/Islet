# 릴리스하기

Islet 은 [Sparkle 2](https://sparkle-project.org) 로 자동 업데이트합니다. 앱은 하루 한 번(설정 › 일반 › '자동으로 업데이트 확인')
GitHub 의 **최신 릴리스에 올린 `appcast.xml`** 을 읽고, 새 버전이 있으면 설치할지 묻습니다.

```
앱 (Info.plist)
  SUFeedURL     = https://github.com/Anjiwoong/Islet/releases/latest/download/appcast.xml
  SUPublicEDKey = EdDSA 공개키 (저장소에 커밋됨)

GitHub 릴리스 vX.Y.Z
  Islet.zip         ← 빌드한 앱 (같은 인증서로 서명). 이름은 늘 같고 버전은 태그 경로로 구분
  appcast.xml       ← 저장소 루트의 appcast.xml 과 같은 파일 (지금까지의 모든 버전 + EdDSA 서명)
```

## 한 번만: 서명 키

업데이트 zip 은 EdDSA(Ed25519) 로 서명하고, 앱은 Info.plist 의 공개키로 확인합니다.
**개인키는 릴리스하는 사람의 로그인 키체인에만 두고 절대 커밋하지 않습니다.**

```sh
swift package resolve                       # Sparkle 도구 받기 (.build/artifacts/…/Sparkle/bin)
SPARKLE_BIN=$(find .build/artifacts -path '*Sparkle/bin' -type d | head -1)

$SPARKLE_BIN/generate_keys --account com.islet.app -p   # 이미 있으면 공개키 출력
$SPARKLE_BIN/generate_keys --account com.islet.app      # 없으면 새로 만들어 키체인에 저장
```

- 출력된 공개키가 `Resources/Info.plist` 의 `SUPublicEDKey` 와 같아야 합니다 (`scripts/release.sh` 가 확인).
- 다른 Mac 으로 옮길 때: `generate_keys --account com.islet.app -x 키.txt` 로 내보내고, 새 Mac 에서 `-f 키.txt` 로 가져온 뒤 **파일을 지우세요**.
- **키를 잃어버리면 1.2.0 이후 사용자에게 업데이트를 보낼 수 없습니다.** 1.2.0 부터 `SUVerifyUpdateBeforeExtraction` 을 켜서 EdDSA 서명이 맞지 않으면 코드 서명이 같아도 설치하지 않기 때문입니다(코드 서명 키만으로 업데이트 키를 바꾸는 우회로를 막음). `generate_keys -x` 로 내보낸 백업을 오프라인 두 곳(예: 암호화한 외장 디스크, 비밀번호 관리자)에 보관하세요.
- appcast 도 같은 EdDSA 키로 서명합니다(`SURequireSignedFeed`). `release.sh` 가 자동으로 합니다. **서명 뒤에 appcast.xml 을 손으로 고치면 앱이 피드를 거부합니다** — 고쳐야 하면 `sign_update --account com.islet.app appcast.xml` 로 다시 서명하세요.

### 코드 서명 인증서 (릴리스 전용)

릴리스는 관리자 Mac 에만 있는 자체 서명 인증서 **Islet Release Signing** 으로 서명합니다(`scripts/signing-identity.sh --release`).
소스 빌드용 'Islet Local Signing'(각 개발자 Mac 에서 따로 생성)과는 다른 키라서, 개발자 Mac 의 키가 새어도 배포된 앱과 같은 서명을 만들 수 없습니다.

- 전용 키체인 `~/Library/Keychains/islet-release-signing.keychain-db`, 비밀번호는 무작위로 만들어 로그인 키체인의 'Islet release signing keychain' 항목에 보관합니다. 저장소에는 없습니다. 10분·잠자기 후 자동 잠금.
- 처음 한 번 만들기: `ISLET_CREATE_RELEASE_IDENTITY=1 scripts/signing-identity.sh --release` (다른 Mac 에서 실수로 만들지 않도록 이 변수가 있어야만 생성).
- 다른 Mac 으로 옮길 때: 키체인 접근 앱에서 그 키체인을 열어(로그인 키체인의 비밀번호 항목으로 잠금 해제) 'Islet Release Signing' 인증서와 개인키를 .p12 로 내보내고, 새 Mac 에서 같은 이름의 키체인에 가져온 뒤 **.p12 를 지우세요.**
- **모든 릴리스를 같은 인증서로 서명해야** 업데이트 뒤에도 macOS 권한(손쉬운 사용 등)이 유지됩니다. 인증서를 바꾸면 그 버전으로 업데이트한 모든 사용자가 권한을 다시 켜야 합니다(1.1.0 → 1.2.0 이 그런 경우).
- 장기적으로는 Developer ID 서명·공증으로 바꾸는 것을 권장합니다(팀 ID 가 생겨 라이브러리 검증 예외도 지울 수 있음).

## 릴리스

```sh
git switch main && git pull
scripts/release.sh 1.2.0 --notes docs/release-notes/1.2.0.md   # 노트를 빼면 GitHub 가 자동으로 만든 노트를 씀
```

스크립트가 하는 일:

0. `swift test` — 하나라도 실패하면 중단
1. `Resources/Info.plist` 버전 올리기 (`CFBundleShortVersionString` = 1.2.0, `CFBundleVersion` = 지금 값 + 1)
2. `ISLET_RELEASE_SIGNING=1 scripts/build-app.sh release` 로 빌드하고 **Islet Release Signing** 인증서·하드닝 런타임으로 서명 (Sparkle.framework 포함, 다른 인증서면 중단)
   → 서명한 앱을 스냅샷 모드(`--snapshot <임시 폴더>`)로 한 번 실행해 정상 종료하는지 확인 (실행하자마자 죽는 빌드는 중단, 1분쯤 걸림).
     스냅샷은 화면 캡처를 쓰므로 터미널에 화면 기록 권한이 없으면 macOS 가 권한을 물을 수 있습니다. 캡처가 안 돼도 확인은 종료 여부만 봅니다.
3. `dist/Islet.zip` 만들기 (`ditto -c -k --keepParent`)
4. `sign_update` 로 zip 에 EdDSA 서명 (키체인의 개인키 사용)
5. `appcast.xml` 맨 위에 새 항목 추가 (`scripts/appcast.py`, 릴리스 노트는 업데이트 창에 표시) → appcast 자체도 `sign_update` 로 서명·검증
6. `Islet.zip` SHA-256 과 서명 인증서 SHA-256 지문을 계산해 `dist/Islet.zip.sha256`, `dist/release-notes.md`(노트 + '받은 파일 확인') 생성
7. Info.plist·appcast.xml 커밋, `v1.2.0` 태그, `git push origin main v1.2.0`
8. `gh release create v1.2.0 dist/Islet.zip dist/Islet.zip.sha256 appcast.xml --notes-file dist/release-notes.md`

필요한 것: 깨끗한 작업 트리, `main` 브랜치, `gh auth login`, 키체인의 EdDSA 키, 릴리스 서명 키체인.

옵션: `--build N` (빌드 번호 직접 지정), `--dry-run` (6단계까지만 — 커밋·푸시·릴리스 안 함, Info.plist 버전은 원래대로).

> v1.0.0 에는 업데이트 기능이 없으므로 1.0.0 사용자는 다음 버전을 한 번 직접 설치해야 합니다. 그 뒤부터 자동으로 업데이트됩니다.

## 업데이트 시험 (로컬 appcast)

실제 릴리스 전에, 릴리스 인증서로 서명한 두 버전으로 업데이트가 끝까지 되는지 확인합니다. (`IsletUpdateFeedURL` 덮어쓰기는 127.0.0.1·localhost 주소만 받습니다.)

```sh
T=$(mktemp -d); mkdir -p $T/server
# 1) 옛 버전 만들기 → 설치 위치로 복사
APPCAST=$T/server/appcast.xml DOWNLOAD_BASE=http://127.0.0.1:8765 scripts/release.sh 1.0.1 --build 101 --dry-run
ditto build.noindex/Islet.app $T/Islet.app
# 2) 새 버전 만들기 → 서버 폴더로
APPCAST=$T/server/appcast.xml DOWNLOAD_BASE=http://127.0.0.1:8765 scripts/release.sh 1.0.2 --build 102 --dry-run
cp dist/Islet.zip $T/server/
# 3) 로컬 서버 + 피드 바꾸기 (설치 중인 Islet 은 먼저 종료)
(cd $T/server && python3 -m http.server 8765 --bind 127.0.0.1 &)
defaults write com.islet.app IsletUpdateFeedURL http://127.0.0.1:8765/appcast.xml
open $T/Islet.app        # 설정 › 일반 › '지금 확인' → 설치 및 다시 시작
# 4) 확인
/usr/libexec/PlistBuddy -c 'Print :CFBundleVersion' $T/Islet.app/Contents/Info.plist   # 102
codesign -dr - $T/Islet.app                                                            # 같은 certificate leaf
# 5) 정리
defaults delete com.islet.app IsletUpdateFeedURL
```

`IsletUpdateFeedURL` 은 시험용 피드 덮어쓰기입니다 (앱의 `AppUpdater` 가 읽음). 실제 사용자에게는 설정되지 않습니다.

확인된 동작 (Sparkle 2.10):

| 시나리오 | 결과 |
| --- | --- |
| 같은 자체 서명 인증서 + 올바른 EdDSA 서명 | 설치됨, 서명 요구사항(certificate leaf) 그대로 → 권한 유지 |
| EdDSA 서명이 zip 과 맞지 않음 | 설치 안 됨 (내려받은 뒤 검증에서 거부) |
| 올바른 EdDSA + 다른 코드 서명 | Sparkle 은 설치함 — 단, 권한이 풀리므로 **항상 같은 인증서로 서명** (1.1.0 → 1.2.0 이 이 경우) |
