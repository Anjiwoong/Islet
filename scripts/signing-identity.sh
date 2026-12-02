#!/usr/bin/env bash
# Islet 서명에 쓸 코드 서명 인증서를 고르고(없으면 만들고) 환경변수용 값을 출력한다.
#
#   eval "$(scripts/signing-identity.sh)"            →  소스 빌드용 (scripts/install.sh, build-app.sh)
#   eval "$(scripts/signing-identity.sh --release)"  →  릴리스용 (scripts/release.sh, 관리자 Mac 에서만)
#   출력: SIGN_IDENTITY, SIGN_KEYCHAIN
#
# 소스 빌드용 우선순위
#  1) 키체인에 'Apple Development' 인증서가 있으면 그것
#  2) 없으면 이 Mac 전용 키체인(~/Library/Keychains/islet-local-signing.keychain-db)의 자체 서명 인증서
#     'Islet Local Signing' (없으면 처음 한 번 생성)
#
# 릴리스용: 관리자 Mac 의 전용 키체인(~/Library/Keychains/islet-release-signing.keychain-db)의
#     'Islet Release Signing'. 다른 사람의 Mac 에서 실수로 만들지 않도록 ISLET_CREATE_RELEASE_IDENTITY=1 일 때만 새로 만든다.
#     소스 빌드용과 다른 키라서, 어떤 개발자 Mac 의 키가 새어도 배포된 앱과 같은 서명을 만들 수 없다.
#
# 왜 고정 인증서가 필요한가: ad-hoc 서명(--sign -)은 designated requirement 가 cdhash 라서 다시 빌드할 때마다
# macOS 권한(TCC: 손쉬운 사용 등)이 풀린다. 같은 인증서로 서명하면 requirement 가
# 'identifier "com.islet.app" and certificate leaf = H"…"' 로 고정돼 재설치해도 권한이 유지된다.
#
# 키체인 비밀번호: Mac 마다 무작위로 만들어 로그인 키체인의 암호 항목(서비스 이름 아래 SERVICE_*)에 둔다.
# 저장소에는 비밀번호가 없다. (예전 버전은 모두에게 같은 공개 비밀번호를 썼다 — 그 키체인은 발견하면 지운다.)
# 남는 위험: 같은 Mac 에서 같은 사용자로 도는 프로그램은 security 명령으로 이 비밀번호를 읽을 수 있다.
# 키체인은 10분 뒤·잠자기 때 자동으로 잠긴다.
set -euo pipefail

MODE="local"
[ "${1:-}" = "--release" ] && MODE="release"

if [ "$MODE" = "release" ]; then
  NAME="Islet Release Signing"
  KEYCHAIN="$HOME/Library/Keychains/islet-release-signing.keychain-db"
  SERVICE="Islet release signing keychain"
else
  NAME="Islet Local Signing"
  KEYCHAIN="$HOME/Library/Keychains/islet-local-signing.keychain-db"
  SERVICE="Islet local signing keychain"
fi
LEGACY_KEYCHAIN="$HOME/Library/Keychains/islet-signing.keychain-db"

# 0) 예전 공개 비밀번호 키체인은 누구나 열 수 있으므로 지운다 (인증서가 바뀌어 권한을 다시 켜야 함).
if [ -f "$LEGACY_KEYCHAIN" ]; then
  security delete-keychain "$LEGACY_KEYCHAIN" >/dev/null 2>&1 || rm -f "$LEGACY_KEYCHAIN"
  echo "예전 서명 키체인(공개 비밀번호)을 지웠습니다. 새 인증서로 서명하므로 Islet 권한(손쉬운 사용 등)을 한 번 다시 켜야 합니다." >&2
fi

# 1) Apple Development 인증서 (소스 빌드용만)
if [ "$MODE" = "local" ]; then
  apple_dev=$(security find-identity -v -p codesigning 2>/dev/null | awk -F'"' '/Apple Development/ {print $2; exit}')
  if [ -n "${apple_dev:-}" ]; then
    echo "SIGN_IDENTITY=\"$apple_dev\""
    echo "SIGN_KEYCHAIN=\"\""
    exit 0
  fi
fi

# 2) 전용 키체인의 자체 서명 인증서
keychain_password() {
  security find-generic-password -a "$USER" -s "$SERVICE" -w 2>/dev/null
}

if [ ! -f "$KEYCHAIN" ]; then
  if [ "$MODE" = "release" ] && [ "${ISLET_CREATE_RELEASE_IDENTITY:-}" != "1" ]; then
    echo "릴리스 서명 키체인이 없습니다: $KEYCHAIN" >&2
    echo "관리자 Mac 에서 처음 한 번만 ISLET_CREATE_RELEASE_IDENTITY=1 로 실행해 만드세요 (docs/RELEASING.md '서명 키')." >&2
    exit 1
  fi
  PASSWORD="$(openssl rand -base64 33 | tr -d '\n')"
  # 로그인 키체인에 비밀번호 보관 (-U: 이미 있으면 교체)
  security add-generic-password -U -a "$USER" -s "$SERVICE" -l "$SERVICE" \
    -j "Islet 코드 서명 전용 키체인 비밀번호 (scripts/signing-identity.sh 가 생성)" -w "$PASSWORD" >/dev/null
  security create-keychain -p "$PASSWORD" "$KEYCHAIN" >/dev/null
  chmod 600 "$KEYCHAIN"
else
  PASSWORD="$(keychain_password || true)"
  if [ -z "$PASSWORD" ]; then
    echo "로그인 키체인에서 '$SERVICE' 비밀번호를 찾지 못했습니다. $KEYCHAIN 을 지우고 다시 실행하면 새로 만듭니다(권한 다시 켜기 필요)." >&2
    exit 1
  fi
fi
# 먼저 명령줄로 잠금을 푼다 (잠긴 키체인에 다른 security 명령을 쓰면 macOS 가 암호 입력 창을 띄우므로 순서가 중요).
security unlock-keychain -p "$PASSWORD" "$KEYCHAIN"
# 10분 동안 쓰지 않거나 잠자기 하면 다시 잠근다.
security set-keychain-settings -l -u -t 600 "$KEYCHAIN"

hash_of() {
  security find-certificate -c "$NAME" -Z "$KEYCHAIN" 2>/dev/null | awk '/SHA-1 hash:/ {print $3; exit}'
}

if [ -z "$(hash_of)" ]; then
  echo "'$NAME' 인증서를 만듭니다 (처음 한 번)…" >&2
  TMP="$(mktemp -d)"
  trap 'rm -rf "$TMP"' EXIT
  P12_PASSWORD="$(openssl rand -hex 16)"
  cat > "$TMP/openssl.cnf" <<CNF
[req]
distinguished_name = dn
x509_extensions = ext
prompt = no
[dn]
CN = $NAME
[ext]
basicConstraints = critical, CA:false
keyUsage = critical, digitalSignature
extendedKeyUsage = critical, codeSigning
CNF
  # 시스템 LibreSSL 을 써야 security import 가 읽을 수 있는 PKCS#12 가 나온다.
  /usr/bin/openssl req -x509 -newkey rsa:3072 -nodes -days 3650 \
    -keyout "$TMP/key.pem" -out "$TMP/cert.pem" -config "$TMP/openssl.cnf" 2>/dev/null
  /usr/bin/openssl pkcs12 -export -inkey "$TMP/key.pem" -in "$TMP/cert.pem" \
    -name "$NAME" -out "$TMP/identity.p12" -passout "pass:$P12_PASSWORD" 2>/dev/null
  security import "$TMP/identity.p12" -k "$KEYCHAIN" -P "$P12_PASSWORD" -T /usr/bin/codesign >/dev/null
  # codesign 이 승인 창 없이 개인 키를 쓸 수 있게.
  security set-key-partition-list -S apple-tool:,apple:,codesign: -s -k "$PASSWORD" "$KEYCHAIN" >/dev/null 2>&1
fi

echo "SIGN_IDENTITY=\"$(hash_of)\""
echo "SIGN_KEYCHAIN=\"$KEYCHAIN\""
