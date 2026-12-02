#!/usr/bin/env bash
# Islet.app 번들을 만든다: SwiftPM 릴리스 빌드 → .app 조립 → ad-hoc 서명.
# 사용법: scripts/build-app.sh [debug|release]   (기본 release)
set -euo pipefail

CONFIG="${1:-release}"
ROOT="$(cd "$(dirname "$0")/.." && pwd)"
APP="$ROOT/build.noindex/Islet.app"

cd "$ROOT"

# 서명 정체성: SIGN_IDENTITY 를 직접 주지 않으면 scripts/signing-identity.sh 가 고른다.
#  - 소스 빌드: Apple Development → 이 Mac 전용 'Islet Local Signing' 자체 서명
#  - ISLET_RELEASE_SIGNING=1 (release.sh): 관리자 Mac 의 'Islet Release Signing'
# (ad-hoc 으로 서명하면 다시 빌드할 때마다 손쉬운 사용 등 권한이 풀린다. 강제로 ad-hoc 을 쓰려면 SIGN_IDENTITY=-)
if [ -z "${SIGN_IDENTITY:-}" ]; then
  if [ "${ISLET_RELEASE_SIGNING:-}" = "1" ]; then
    eval "$("$ROOT/scripts/signing-identity.sh" --release)"
  else
    eval "$("$ROOT/scripts/signing-identity.sh")"
  fi
fi
export SIGN_IDENTITY SIGN_KEYCHAIN="${SIGN_KEYCHAIN:-}"
# 모든 코드는 하드닝 런타임(--options runtime)으로 서명한다: DYLD_INSERT_LIBRARIES 같은 주입을 막아
# 다른 프로세스가 Islet 이 받은 권한(손쉬운 사용·입력 모니터링·화면 녹화)을 빌려 쓰지 못하게.
sign() {
  if [ -n "$SIGN_KEYCHAIN" ]; then
    codesign --force --options runtime --sign "$SIGN_IDENTITY" --keychain "$SIGN_KEYCHAIN" --timestamp=none "$@"
  else
    codesign --force --options runtime --sign "$SIGN_IDENTITY" --timestamp=none "$@"
  fi
}

swift build -c "$CONFIG" --arch arm64
BIN_DIR="$(swift build -c "$CONFIG" --arch arm64 --show-bin-path)"

rm -rf "$APP"
mkdir -p "$APP/Contents/MacOS" "$APP/Contents/Resources"
cp "$BIN_DIR/Islet" "$APP/Contents/MacOS/Islet"
cp "$ROOT/Resources/Info.plist" "$APP/Contents/Info.plist"
printf 'APPL????' > "$APP/Contents/PkgInfo"

# 앱 아이콘 (시안 1-A). AppIcon.icns: 크기별 PNG(16·32px 단순화) — macOS 26 이전·Xcode 없을 때.
# AppIcon.icon(Icon Composer 형식)을 actool 로 컴파일하면 macOS 26 에서 시스템 모서리·유리 효과와 다크 모드 변형이 적용된다.
cp "$ROOT/Resources/Icon/AppIcon.icns" "$APP/Contents/Resources/AppIcon.icns"
if xcrun --find actool >/dev/null 2>&1; then
  ICON_TMP="$(mktemp -d)"
  if xcrun actool "$ROOT/Resources/Icon/AppIcon.icon" --compile "$ICON_TMP" --platform macosx \
       --minimum-deployment-target 14.0 --app-icon AppIcon --output-partial-info-plist "$ICON_TMP/partial.plist" >/dev/null 2>&1 \
     && [ -f "$ICON_TMP/Assets.car" ]; then
    cp "$ICON_TMP/Assets.car" "$APP/Contents/Resources/Assets.car"
  else
    echo "경고: actool 로 AppIcon.icon 을 컴파일하지 못해 .icns 만 씁니다." >&2
  fi
  rm -rf "$ICON_TMP"
fi

# 다이내믹 아일랜드의 "지금 재생 중" 정보용 MediaRemote 어댑터 (ThirdParty/mediaremote-adapter)
"$ROOT/scripts/build-mediaremote-adapter.sh"
cp -R "$ROOT/build.noindex/MediaRemoteAdapter" "$APP/Contents/Resources/MediaRemoteAdapter"

# 자동 업데이트(Sparkle 2): SwiftPM 이 빌드 폴더에 둔 Sparkle.framework 를 Contents/Frameworks 로 넣고
# 실행 파일이 거기서 찾도록 rpath 를 더한다. (ditto: 프레임워크 안 심볼릭 링크 유지)
mkdir -p "$APP/Contents/Frameworks"
ditto "$BIN_DIR/Sparkle.framework" "$APP/Contents/Frameworks/Sparkle.framework"
install_name_tool -add_rpath "@executable_path/../Frameworks" "$APP/Contents/MacOS/Islet"
# SwiftPM 이 넣는 툴체인·빌드 경로 rpath(Xcode·Metal 툴체인·@loader_path 등)는 지운다. 라이브러리 검증을 끈 상태에서
# 번들 밖 경로에 같은 이름의 프레임워크를 심어 Islet 에 끼워 넣는 일(dylib 하이재킹)을 막기 위해서.
otool -l "$APP/Contents/MacOS/Islet" | awk '/cmd LC_RPATH/ {getline; getline; print $2}' | while read -r rp; do
  case "$rp" in
    "@executable_path/../Frameworks"|/usr/lib/swift) ;;
    *) install_name_tool -delete_rpath "$rp" "$APP/Contents/MacOS/Islet" ;;
  esac
done

# 프레임워크들과 앱을 같은 인증서로 서명 (배포 시에는 Developer ID 로 교체).
# Sparkle 은 안쪽 도우미(XPC 서비스·Autoupdate·Updater.app)부터 바깥쪽 순서로 다시 서명한다
# (원래 엔타이틀먼트가 있으면 유지).
SPARKLE="$APP/Contents/Frameworks/Sparkle.framework/Versions/B"
for item in "$SPARKLE/XPCServices/Installer.xpc" "$SPARKLE/XPCServices/Downloader.xpc" "$SPARKLE/Autoupdate" "$SPARKLE/Updater.app"; do
  [ -e "$item" ] && sign --preserve-metadata=entitlements "$item"
done
sign "$APP/Contents/Frameworks/Sparkle.framework"
sign "$APP/Contents/Resources/MediaRemoteAdapter/MediaRemoteAdapter.framework"
# 엔타이틀먼트는 Resources/Islet.entitlements 의 최소 항목만 (Apple Events 자동화).
sign --entitlements "$ROOT/Resources/Islet.entitlements" "$APP"
codesign --verify --deep --strict "$APP"
codesign -dr - "$APP" 2>&1 | sed -n 's/^designated => /서명 요구사항: /p'

echo "완료: $APP"
