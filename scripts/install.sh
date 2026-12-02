#!/usr/bin/env bash
# Islet 을 빌드해 /Applications/Islet.app 으로 설치하고 실행한다.
#  1) scripts/build-app.sh 로 build.noindex/Islet.app 생성 (Spotlight 가 색인하지 않는 폴더)
#  2) 실행 중인 Islet 종료
#  3) /Applications/Islet.app 으로 복사(덮어쓰기)하고 LaunchServices 에 등록
#  4) 실행
# 사용법: scripts/install.sh [debug|release]   (기본 release)
set -euo pipefail

ROOT="$(cd "$(dirname "$0")/.." && pwd)"
BUILT="$ROOT/build.noindex/Islet.app"
DEST="/Applications/Islet.app"
BUNDLE_ID="com.islet.app"
LSREGISTER="/System/Library/Frameworks/CoreServices.framework/Frameworks/LaunchServices.framework/Support/lsregister"

"$ROOT/scripts/build-app.sh" "${1:-release}"

# 실행 중인 Islet 종료 (정상 종료 요청 → 5초 안에 안 끝나면 강제 종료).
# 프로세스 이름(-x Islet)으로 찾는다. -f 로 경로를 찾으면 그 문자열이 들어간 다른 셸 명령까지 죽일 수 있다.
if pgrep -x Islet >/dev/null; then
  echo "실행 중인 Islet 종료 중…"
  # 응답 없는 앱에 quit 을 보내면 AppleScript 가 오래 기다리므로 백그라운드로 보내고 기다리지 않는다.
  (osascript -e "tell application id \"$BUNDLE_ID\" to quit" >/dev/null 2>&1 &)
  for _ in $(seq 1 25); do
    pgrep -x Islet >/dev/null || break
    sleep 0.2
  done
  pkill -x Islet 2>/dev/null || true
  sleep 0.5
  pkill -9 -x Islet 2>/dev/null || true
fi

echo "$DEST 에 설치 중…"
# 새 번들을 옆에 먼저 복사한 뒤 바꿔 끼운다 (중간에 실패해도 반쪽짜리 앱이 남지 않게).
STAGING="/Applications/.Islet.app.installing"
rm -rf "$STAGING"
ditto "$BUILT" "$STAGING"
if [ -e "$DEST" ] && ! rm -rf "$DEST"; then
  echo "오류: 기존 $DEST 를 지울 수 없습니다. 시스템 설정 › 개인정보 보호 및 보안 › 앱 관리에서 터미널을 허용하거나, Finder 에서 직접 휴지통으로 옮긴 뒤 다시 실행하세요." >&2
  rm -rf "$STAGING"
  exit 1
fi
mv "$STAGING" "$DEST"

# LaunchServices: /Applications 것을 등록하고, 예전 빌드 폴더 경로의 등록은 지운다 (Spotlight·열기 대상 중복 방지).
"$LSREGISTER" -f "$DEST" >/dev/null 2>&1 || true
for old in "$ROOT/build/Islet.app" "$BUILT"; do
  "$LSREGISTER" -u "$old" >/dev/null 2>&1 || true
done

# Finder 에게 실행을 맡긴다. 셸에서 open 으로 띄우면 그 셸(에이전트·터미널 세션)이 끝날 때
# 같은 프로세스 그룹으로 묶여 Islet 까지 SIGKILL 로 종료될 수 있다.
osascript -e "tell application \"Finder\" to open (POSIX file \"$DEST\" as alias)" >/dev/null 2>&1 || open "$DEST"
echo "설치 완료 및 실행: $DEST"
codesign -dr - "$DEST" 2>&1 | sed -n 's/^designated => /서명 요구사항: /p'
echo "참고: 이 Mac 전용 고정 인증서로 서명하므로 재설치해도 권한이 유지됩니다. 권한은 /Applications/Islet.app 기준으로 주세요."
echo "      (예전 버전의 공개 비밀번호 키체인에서 바뀐 첫 설치라면 권한을 한 번 다시 켜야 합니다.)"
