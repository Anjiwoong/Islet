#!/usr/bin/env bash
# Islet 새 버전을 릴리스한다: 단위 테스트 → 버전 올리기 → 빌드(릴리스 인증서) → 실행 확인(스냅샷 모드) → zip
# → EdDSA 서명 → appcast.xml 갱신·서명 → SHA-256 계산 → 커밋·태그 → GitHub 릴리스(노트에 체크섬·인증서 지문).
# 자세한 설명: docs/RELEASING.md
#
# 사용법: scripts/release.sh <버전> [--notes 파일.md] [--build 번호] [--dry-run]
#   예) scripts/release.sh 1.3.0 --notes docs/release-notes/1.3.0.md
#   --dry-run  : 빌드·zip·서명·appcast 갱신까지만 (커밋·푸시·릴리스 안 함, Info.plist 버전은 끝나면 원래대로)
#   --build N  : CFBundleVersion 직접 지정 (기본: 지금 값 + 1)
# 환경변수 (시험용)
#   DOWNLOAD_BASE : zip 을 받을 주소의 앞부분 (기본: GitHub 릴리스 v<버전> 다운로드 주소)
#   APPCAST       : 갱신할 appcast 파일 (기본: 저장소 루트 appcast.xml)
#   SPARKLE_ACCOUNT : 키체인의 EdDSA 키 계정 이름 (기본: com.islet.app)
set -euo pipefail

ROOT="$(cd "$(dirname "$0")/.." && pwd)"
cd "$ROOT"
REPO="Anjiwoong/Islet"
PLIST="$ROOT/Resources/Info.plist"
PB=/usr/libexec/PlistBuddy

VERSION=""; NOTES=""; BUILD=""; DRY_RUN=0
while [ $# -gt 0 ]; do
  case "$1" in
    --notes) NOTES="$2"; shift 2 ;;
    --build) BUILD="$2"; shift 2 ;;
    --dry-run) DRY_RUN=1; shift ;;
    -h|--help) sed -n '2,15p' "$0"; exit 0 ;;
    -*) echo "모르는 옵션: $1" >&2; exit 1 ;;
    *) VERSION="$1"; shift ;;
  esac
done
[ -n "$VERSION" ] || { echo "버전을 주세요. 예) scripts/release.sh 1.1.0" >&2; exit 1; }
[[ "$VERSION" =~ ^[0-9]+(\.[0-9]+){1,2}$ ]] || { echo "버전 형식은 1.2 또는 1.2.3" >&2; exit 1; }
[ -z "$NOTES" ] || [ -f "$NOTES" ] || { echo "릴리스 노트 파일이 없습니다: $NOTES" >&2; exit 1; }

TAG="v$VERSION"
APPCAST="${APPCAST:-$ROOT/appcast.xml}"
DOWNLOAD_BASE="${DOWNLOAD_BASE:-https://github.com/$REPO/releases/download/$TAG}"
ACCOUNT="${SPARKLE_ACCOUNT:-com.islet.app}"

if [ "$DRY_RUN" = 0 ]; then
  [ -z "$(git status --porcelain)" ] || { echo "작업 트리가 깨끗하지 않습니다. 커밋하거나 정리한 뒤 다시 실행하세요." >&2; exit 1; }
  [ "$(git rev-parse --abbrev-ref HEAD)" = "main" ] || { echo "main 브랜치에서 릴리스하세요." >&2; exit 1; }
  ! git rev-parse -q --verify "refs/tags/$TAG" >/dev/null || { echo "태그 $TAG 가 이미 있습니다." >&2; exit 1; }
  command -v gh >/dev/null || { echo "gh(GitHub CLI)가 필요합니다: brew install gh" >&2; exit 1; }
fi

# Sparkle 도구 (SwiftPM 이 받아 둔 바이너리 아티팩트 안에 있다)
swift package resolve >/dev/null
SPARKLE_BIN="$(find "$ROOT/.build/artifacts" -path '*Sparkle/bin' -type d | head -1)"
[ -x "$SPARKLE_BIN/sign_update" ] || { echo "sign_update 를 찾을 수 없습니다 (.build/artifacts)." >&2; exit 1; }
if ! "$SPARKLE_BIN/generate_keys" --account "$ACCOUNT" -p >/dev/null 2>&1; then
  echo "키체인에 EdDSA 개인키(계정 $ACCOUNT)가 없습니다. docs/RELEASING.md 의 '서명 키' 를 보세요." >&2
  exit 1
fi
PUBLIC_KEY="$("$SPARKLE_BIN/generate_keys" --account "$ACCOUNT" -p)"
[ "$PUBLIC_KEY" = "$($PB -c 'Print :SUPublicEDKey' "$PLIST")" ] || { echo "키체인 공개키와 Info.plist 의 SUPublicEDKey 가 다릅니다." >&2; exit 1; }

# 0) 단위 테스트 — 깨진 채로 자동 업데이트에 나가지 않게
echo "▶ swift test"
TEST_LOG="$(mktemp)"
if ! swift test >"$TEST_LOG" 2>&1; then
  grep -E 'error:|failed' "$TEST_LOG" | tail -n 20 >&2 || true
  echo "테스트가 실패했습니다 (전체 로그: $TEST_LOG). 고친 뒤 다시 실행하세요." >&2
  exit 1
fi
grep -E '^\s*Executed [0-9]+ tests' "$TEST_LOG" | tail -n 1 || true
rm -f "$TEST_LOG"

# 1) 버전 올리기
CURRENT_BUILD="$($PB -c 'Print :CFBundleVersion' "$PLIST")"
CURRENT_VERSION="$($PB -c 'Print :CFBundleShortVersionString' "$PLIST")"
if [ "$DRY_RUN" = 1 ]; then
  # 시험 실행: 끝나면(실패해도) Info.plist 버전을 원래대로 돌린다.
  trap '$PB -c "Set :CFBundleShortVersionString $CURRENT_VERSION" -c "Set :CFBundleVersion $CURRENT_BUILD" "$PLIST"' EXIT
fi
BUILD="${BUILD:-$((CURRENT_BUILD + 1))}"
$PB -c "Set :CFBundleShortVersionString $VERSION" "$PLIST"
$PB -c "Set :CFBundleVersion $BUILD" "$PLIST"
echo "▶ Islet $VERSION ($BUILD)"

# 2) 빌드 — 릴리스 전용 인증서 'Islet Release Signing'(관리자 Mac 에만 있음)으로 서명 → 업데이트 후에도 권한 유지
ISLET_RELEASE_SIGNING=1 SIGN_IDENTITY="" "$ROOT/scripts/build-app.sh" release
# (grep -q 를 파이프로 바로 물리면 pipefail 에서 codesign 이 SIGPIPE 로 실패할 수 있어 출력을 먼저 받는다)
SIGN_INFO="$(codesign -dvv "$ROOT/build.noindex/Islet.app" 2>&1)"
grep -q '^Authority=Islet Release Signing$' <<<"$SIGN_INFO" \
  || { echo "릴리스 인증서로 서명되지 않았습니다." >&2; exit 1; }

# 2-1) 실행 확인 — 서명한 앱을 스냅샷 모드로 한 번 띄워 정상 종료하는지 본다(기능을 켜지 않고 화면만 그리고 끝남).
#      실행하자마자 죽는 빌드는 업데이트 확인도 못 하므로 여기서 막는다.
SMOKE_DIR="$(mktemp -d)"
echo "▶ 실행 확인 (스냅샷 모드)"
SMOKE_STATUS=0
perl -e 'alarm 180; exec @ARGV' "$ROOT/build.noindex/Islet.app/Contents/MacOS/Islet" --snapshot "$SMOKE_DIR" >"$SMOKE_DIR/log.txt" 2>&1 || SMOKE_STATUS=$?
if [ "$SMOKE_STATUS" != 0 ] || ! grep -q '^저장: ' "$SMOKE_DIR/log.txt"; then
  echo "서명한 앱이 스냅샷 모드에서 정상 종료하지 않았습니다 (종료 코드 $SMOKE_STATUS). 로그: $SMOKE_DIR/log.txt" >&2
  tail -n 20 "$SMOKE_DIR/log.txt" >&2
  exit 1
fi
rm -rf "$SMOKE_DIR"

# 3) zip (Sparkle 이 풀어서 설치한다. ditto 로 만들어야 심볼릭 링크·확장 속성이 보존된다)
DIST="$ROOT/dist"
# 파일 이름은 늘 Islet.zip (README 의 releases/latest/download/Islet.zip 링크가 항상 최신 버전을 가리키게). 버전은 태그 경로로 구분된다.
ZIP="$DIST/Islet.zip"
mkdir -p "$DIST"
rm -f "$ZIP"
ditto -c -k --sequesterRsrc --keepParent "$ROOT/build.noindex/Islet.app" "$ZIP"

# 4) EdDSA 서명 (개인키는 키체인에서만 읽는다)
SIGN_OUTPUT="$("$SPARKLE_BIN/sign_update" --account "$ACCOUNT" "$ZIP")"
SIGNATURE="$(sed -n 's/.*sparkle:edSignature="\([^"]*\)".*/\1/p' <<<"$SIGN_OUTPUT")"
LENGTH="$(sed -n 's/.*length="\([^"]*\)".*/\1/p' <<<"$SIGN_OUTPUT")"
[ -n "$SIGNATURE" ] && [ -n "$LENGTH" ] || { echo "sign_update 출력을 읽지 못했습니다: $SIGN_OUTPUT" >&2; exit 1; }

# 5) appcast 갱신
python3 "$ROOT/scripts/appcast.py" --appcast "$APPCAST" --version "$VERSION" --build "$BUILD" \
  --url "$DOWNLOAD_BASE/Islet.zip" --length "$LENGTH" --signature "$SIGNATURE" \
  --notes-url "https://github.com/$REPO/releases/tag/$TAG" ${NOTES:+--notes-file "$NOTES"}
# appcast 자체도 EdDSA 로 서명한다 (Info.plist SURequireSignedFeed: 서명 없는·바뀐 피드는 앱이 거부).
"$SPARKLE_BIN/sign_update" --account "$ACCOUNT" "$APPCAST" >/dev/null
"$SPARKLE_BIN/sign_update" --account "$ACCOUNT" --verify "$APPCAST" >/dev/null || { echo "appcast 서명 확인 실패" >&2; exit 1; }

# 5-1) 받은 사람이 진짜 파일인지 확인할 값: zip SHA-256 과 앱 서명 인증서 지문 (릴리스 노트·Islet.zip.sha256 에 게시)
ZIP_SHA256="$(shasum -a 256 "$ZIP" | awk '{print $1}')"
printf '%s  Islet.zip\n' "$ZIP_SHA256" > "$DIST/Islet.zip.sha256"
CERT_DIR="$(mktemp -d)"
codesign -d --extract-certificates="$CERT_DIR/cert" "$ROOT/build.noindex/Islet.app" 2>/dev/null
CERT_SHA256="$(openssl x509 -inform DER -in "$CERT_DIR/cert0" -noout -fingerprint -sha256 2>/dev/null | sed 's/.*=//; s/://g' | tr 'A-F' 'a-f')"
SIGNER="$(sed -n 's/^Authority=//p' <<<"$SIGN_INFO" | sed -n 1p)"
rm -rf "$CERT_DIR"
RELEASE_NOTES="$DIST/release-notes.md"
{
  if [ -n "$NOTES" ]; then cat "$NOTES"; echo; fi
  echo "## 받은 파일 확인"
  echo
  echo "설치 전에 내려받은 파일이 이 릴리스의 것인지 확인하세요 ([INSTALL.md](https://github.com/$REPO/blob/main/INSTALL.md#2-설치--방법-b-릴리스-zip) 참고)."
  echo
  echo '```'
  echo "Islet.zip SHA-256: $ZIP_SHA256"
  echo "서명 인증서: $SIGNER"
  echo "인증서 SHA-256: $CERT_SHA256"
  echo '```'
} > "$RELEASE_NOTES"
echo "zip SHA-256: $ZIP_SHA256 · 인증서 SHA-256: $CERT_SHA256"

if [ "$DRY_RUN" = 1 ]; then
  echo "dry-run 끝: $ZIP, $APPCAST, $RELEASE_NOTES (커밋·릴리스 안 함, Info.plist 버전은 원래대로)"
  exit 0
fi

# 6) 커밋·태그·푸시
git add "$PLIST" "$APPCAST"
git commit -m "릴리스 $TAG"
git tag "$TAG"
git push origin main "$TAG"

# 7) GitHub 릴리스 (zip + 체크섬 + appcast.xml). 앱은 releases/latest/download/appcast.xml 을 본다.
#    노트 끝에는 늘 '받은 파일 확인'(SHA-256·인증서 지문)이 붙는다.
gh release create "$TAG" "$ZIP" "$DIST/Islet.zip.sha256" "$APPCAST" --repo "$REPO" --title "Islet $VERSION" --notes-file "$RELEASE_NOTES"
echo "릴리스 완료: https://github.com/$REPO/releases/tag/$TAG"
