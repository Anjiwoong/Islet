#!/usr/bin/env bash
# Islet.app 번들을 만든다: SwiftPM 릴리스 빌드 → .app 조립 → ad-hoc 서명.
# 사용법: scripts/build-app.sh [debug|release]   (기본 release)
set -euo pipefail

CONFIG="${1:-release}"
ROOT="$(cd "$(dirname "$0")/.." && pwd)"
APP="$ROOT/build.noindex/Islet.app"

cd "$ROOT"

# 서명 정체성: SIGN_IDENTITY 를 직접 주지 않으면 Apple Development → 'Islet Local Signing' 자체 서명 순으로 고른다.
# (ad-hoc 으로 서명하면 다시 빌드할 때마다 손쉬운 사용 등 권한이 풀린다. 강제로 ad-hoc 을 쓰려면 SIGN_IDENTITY=-)
if [ -z "${SIGN_IDENTITY:-}" ]; then
  eval "$("$ROOT/scripts/signing-identity.sh")"
fi
export SIGN_IDENTITY SIGN_KEYCHAIN="${SIGN_KEYCHAIN:-}"
sign() {
  if [ -n "$SIGN_KEYCHAIN" ]; then
    codesign --force --sign "$SIGN_IDENTITY" --keychain "$SIGN_KEYCHAIN" --timestamp=none "$@"
  else
    codesign --force --sign "$SIGN_IDENTITY" --timestamp=none "$@"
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

# 어댑터 프레임워크와 앱을 같은 인증서로 서명 (배포 시에는 Developer ID 로 교체).
sign "$APP/Contents/Resources/MediaRemoteAdapter/MediaRemoteAdapter.framework"
sign "$APP"
codesign -dr - "$APP" 2>&1 | sed -n 's/^designated => /서명 요구사항: /p'

echo "완료: $APP"
