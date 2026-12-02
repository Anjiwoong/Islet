#!/usr/bin/env bash
# Islet.app 번들을 만든다: SwiftPM 릴리스 빌드 → .app 조립 → ad-hoc 서명.
# 사용법: scripts/build-app.sh [debug|release]   (기본 release)
set -euo pipefail

CONFIG="${1:-release}"
ROOT="$(cd "$(dirname "$0")/.." && pwd)"
APP="$ROOT/build.noindex/Islet.app"

cd "$ROOT"
swift build -c "$CONFIG" --arch arm64
BIN_DIR="$(swift build -c "$CONFIG" --arch arm64 --show-bin-path)"

rm -rf "$APP"
mkdir -p "$APP/Contents/MacOS" "$APP/Contents/Resources"
cp "$BIN_DIR/Islet" "$APP/Contents/MacOS/Islet"
cp "$ROOT/Resources/Info.plist" "$APP/Contents/Info.plist"
printf 'APPL????' > "$APP/Contents/PkgInfo"

# 다이내믹 아일랜드의 "지금 재생 중" 정보용 MediaRemote 어댑터 (ThirdParty/mediaremote-adapter)
"$ROOT/scripts/build-mediaremote-adapter.sh"
cp -R "$ROOT/build.noindex/MediaRemoteAdapter" "$APP/Contents/Resources/MediaRemoteAdapter"

# ad-hoc 서명 (개발용). 배포 시에는 Developer ID 인증서로 교체.
codesign --force --sign - --timestamp=none "$APP"

echo "완료: $APP"
