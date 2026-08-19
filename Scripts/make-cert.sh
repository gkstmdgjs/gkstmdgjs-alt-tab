#!/usr/bin/env bash
#
# 개발용 self-signed 코드서명 인증서를 1회 생성한다. (최초 1회만 실행)
#
# 왜 필요한가:
#   macOS TCC(권한 DB)는 "코드 서명 + 번들 ID"로 앱을 식별한다.
#   ad-hoc 서명(codesign --sign -)은 빌드마다 서명이 달라지므로, 재빌드할 때마다
#   손접근성·화면 기록 권한이 초기화되어 시스템 설정에서 매번 다시 켜야 한다.
#   고정된 identity로 서명하면 권한이 재빌드를 넘어 유지된다.
#
# 실행 중 두 번의 인증 프롬프트가 뜰 수 있다:
#   1. 키체인에 인증서를 신뢰 등록할 때 (관리자 인증)
#   2. codesign이 개인키에 처음 접근할 때 ("항상 허용" 선택)
#
set -euo pipefail

CERT_NAME="${ALTTEB_SIGN_IDENTITY:-AltTeb Dev}"
KEYCHAIN="$HOME/Library/Keychains/login.keychain-db"

if security find-identity -v -p codesigning | grep -qF "$CERT_NAME"; then
    echo "✓ '$CERT_NAME' 인증서가 이미 존재합니다. 할 일이 없습니다."
    exit 0
fi

WORK_DIR="$(mktemp -d)"
trap 'rm -rf "$WORK_DIR"' EXIT

cat > "$WORK_DIR/openssl.cnf" <<EOF
[req]
distinguished_name = dn
x509_extensions    = v3
prompt             = no

[dn]
CN = $CERT_NAME

[v3]
basicConstraints = critical,CA:false
keyUsage         = critical,digitalSignature
extendedKeyUsage = critical,codeSigning
EOF

echo "▸ 인증서 생성 중 ('$CERT_NAME')"
openssl req -x509 -newkey rsa:2048 -nodes -days 7300 \
    -keyout "$WORK_DIR/key.pem" \
    -out    "$WORK_DIR/cert.pem" \
    -config "$WORK_DIR/openssl.cnf" 2>/dev/null

# security(1)는 OpenSSL 3의 기본 PKCS#12 암호화(AES-256 + PBKDF2)를 읽지 못하므로
# 3DES/SHA-1로 명시한다. 또 빈 비밀번호로 만든 p12는 MAC 검증에 실패하므로
# 임시 비밀번호를 쓴다 — p12 파일은 이 스크립트 종료 시 임시 디렉토리와 함께 삭제된다.
P12_PASSWORD="alt-teb-transient"

openssl pkcs12 -export \
    -inkey "$WORK_DIR/key.pem" \
    -in    "$WORK_DIR/cert.pem" \
    -out   "$WORK_DIR/cert.p12" \
    -keypbe PBE-SHA1-3DES -certpbe PBE-SHA1-3DES -macalg sha1 \
    -passout "pass:$P12_PASSWORD"

echo "▸ 키체인에 등록 중"
security import "$WORK_DIR/cert.p12" -k "$KEYCHAIN" -P "$P12_PASSWORD" -T /usr/bin/codesign

echo "▸ 코드서명용으로 신뢰 등록 중 (관리자 인증이 필요할 수 있습니다)"
security add-trusted-cert -r trustRoot -p codeSign -k "$KEYCHAIN" "$WORK_DIR/cert.pem"

# codesign이 개인키를 쓸 때마다 뜨는 프롬프트를 미리 없앤다. 실패해도 서명 자체는 가능하다.
if ! security set-key-partition-list \
        -S apple-tool:,apple:,codesign: -s -k "" "$KEYCHAIN" >/dev/null 2>&1; then
    echo "  (키 접근 허용 목록 설정을 건너뜁니다 — 첫 서명 시 '항상 허용'을 눌러 주세요)"
fi

echo
security find-identity -v -p codesigning
echo "✓ 완료. 이제 ./Scripts/bundle.sh 로 빌드할 수 있습니다."
