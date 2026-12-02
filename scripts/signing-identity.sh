#!/usr/bin/env bash
# Islet 서명에 쓸 코드 서명 인증서를 고르고(없으면 만들고) 환경변수용 값을 출력한다.
#
#   eval "$(scripts/signing-identity.sh)"   →  SIGN_IDENTITY, SIGN_KEYCHAIN 설정
#
# 우선순위
#  1) 키체인에 'Apple Development' 인증서가 있으면 그것
#  2) 없으면 Islet 전용 키체인(~/Library/Keychains/islet-signing.keychain-db)의
#     자체 서명 인증서 'Islet Local Signing' (없으면 처음 한 번 생성)
#
# 왜 필요한가: ad-hoc 서명(--sign -)은 designated requirement 가 cdhash 라서 다시 빌드할 때마다
# macOS 권한(TCC: 손쉬운 사용 등)이 다른 앱으로 보고 허용을 무효로 한다. 같은 인증서로 서명하면
# requirement 가 'identifier "com.islet.app" and certificate leaf = H"…"' 로 고정돼 재설치해도 권한이 유지된다.
#
# 전용 키체인은 스크립트가 정한 비밀번호로 잠금 해제하므로 로그인 키체인 비밀번호나 승인 창이 필요 없다.
# (로컬 개발용 자체 서명 인증서라 비밀번호가 노출돼도 위험은 이 인증서로 서명하는 것뿐이다.)
set -euo pipefail

NAME="Islet Local Signing"
KEYCHAIN="$HOME/Library/Keychains/islet-signing.keychain-db"
KEYCHAIN_PASSWORD="islet-local-signing"

# 1) Apple Development 인증서
apple_dev=$(security find-identity -v -p codesigning 2>/dev/null | awk -F'"' '/Apple Development/ {print $2; exit}')
if [ -n "${apple_dev:-}" ]; then
  echo "SIGN_IDENTITY=\"$apple_dev\""
  echo "SIGN_KEYCHAIN=\"\""
  exit 0
fi

# 2) 전용 키체인의 자체 서명 인증서
if [ ! -f "$KEYCHAIN" ]; then
  security create-keychain -p "$KEYCHAIN_PASSWORD" "$KEYCHAIN" >/dev/null
  security set-keychain-settings "$KEYCHAIN" # 자동 잠금 끄기 (시간 제한 없음)
fi
security unlock-keychain -p "$KEYCHAIN_PASSWORD" "$KEYCHAIN"

hash_of() {
  security find-certificate -c "$NAME" -Z "$KEYCHAIN" 2>/dev/null | awk '/SHA-1 hash:/ {print $3; exit}'
}

if [ -z "$(hash_of)" ]; then
  echo "'$NAME' 인증서를 만듭니다 (처음 한 번)…" >&2
  TMP="$(mktemp -d)"
  trap 'rm -rf "$TMP"' EXIT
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
  /usr/bin/openssl req -x509 -newkey rsa:2048 -nodes -days 3650 \
    -keyout "$TMP/key.pem" -out "$TMP/cert.pem" -config "$TMP/openssl.cnf" 2>/dev/null
  /usr/bin/openssl pkcs12 -export -inkey "$TMP/key.pem" -in "$TMP/cert.pem" \
    -name "$NAME" -out "$TMP/identity.p12" -passout pass:islet 2>/dev/null
  security import "$TMP/identity.p12" -k "$KEYCHAIN" -P islet -T /usr/bin/codesign >/dev/null
  # codesign 이 승인 창 없이 개인 키를 쓸 수 있게.
  security set-key-partition-list -S apple-tool:,apple:,codesign: -s -k "$KEYCHAIN_PASSWORD" "$KEYCHAIN" >/dev/null 2>&1
fi

echo "SIGN_IDENTITY=\"$(hash_of)\""
echo "SIGN_KEYCHAIN=\"$KEYCHAIN\""
