#!/usr/bin/env bash
# ThirdParty/mediaremote-adapter 를 MediaRemoteAdapter.framework 로 빌드한다 (CMake 없이 clang 직접 사용).
# 결과: build.noindex/MediaRemoteAdapter/{MediaRemoteAdapter.framework, mediaremote-adapter.pl}
set -euo pipefail

ROOT="$(cd "$(dirname "$0")/.." && pwd)"
SRC="$ROOT/ThirdParty/mediaremote-adapter"
OUT="$ROOT/build.noindex/MediaRemoteAdapter"
FW="$OUT/MediaRemoteAdapter.framework"

rm -rf "$OUT"
mkdir -p "$FW/Versions/A/Resources"

clang -dynamiclib -arch arm64 -mmacosx-version-min=14.0 -O2 \
  -fobjc-arc -fvisibility=default \
  -I"$SRC/include" -I"$SRC/src" \
  -framework Foundation -framework AppKit -framework UniformTypeIdentifiers \
  -install_name @rpath/MediaRemoteAdapter.framework/Versions/A/MediaRemoteAdapter \
  "$SRC"/src/adapter/*.m "$SRC/src/private/MediaRemote.m" "$SRC/src/utility/Debounce.m" "$SRC/src/utility/helpers.m" "$SRC/src/test/NowPlayingTest.m" -framework MediaPlayer \
  -o "$FW/Versions/A/MediaRemoteAdapter"

cat > "$FW/Versions/A/Resources/Info.plist" <<PLIST
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0">
<dict>
	<key>CFBundleExecutable</key><string>MediaRemoteAdapter</string>
	<key>CFBundleIdentifier</key><string>com.islet.app.MediaRemoteAdapter</string>
	<key>CFBundleName</key><string>MediaRemoteAdapter</string>
	<key>CFBundlePackageType</key><string>FMWK</string>
	<key>CFBundleShortVersionString</key><string>0.1</string>
	<key>CFBundleVersion</key><string>0.1.0</string>
</dict>
</plist>
PLIST

ln -s A "$FW/Versions/Current"
ln -s Versions/Current/MediaRemoteAdapter "$FW/MediaRemoteAdapter"
ln -s Versions/Current/Resources "$FW/Resources"
codesign --force --sign - --timestamp=none "$FW"

cp "$SRC/bin/mediaremote-adapter.pl" "$OUT/mediaremote-adapter.pl"
echo "MediaRemoteAdapter 빌드 완료: $OUT"
