#!/usr/bin/env bash
#
# 빌드한 앱을 /Applications에 설치하고 실행한다.
#
#   ./Scripts/install.sh
#
# **이 프로젝트는 설치본 하나만 쓴다.** 개발 중 확인도 /Applications에 설치해서 한다.
# TCC(손쉬운 사용·화면 기록)는 앱의 경로도 식별에 쓰므로, 실행 위치가 둘이면 권한을
# 두 벌 줘야 하고 어느 쪽에 줬는지 헷갈린다.
set -euo pipefail

ROOT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
APP_NAME="AltTeb"
STAGING="$ROOT_DIR/build/$APP_NAME.app"
TARGET="/Applications/$APP_NAME.app"

fail() {
    echo "✗ $1" >&2
    exit 1
}

FIRST_INSTALL=true
[ -d "$TARGET" ] && FIRST_INSTALL=false

"$ROOT_DIR/Scripts/bundle.sh"

[ -d "$STAGING" ] || fail "번들이 없습니다: $STAGING"
[ -w /Applications ] || fail "/Applications에 쓸 수 없습니다. 관리자 계정으로 실행하세요."

echo "▸ 설치"
pkill -x "$APP_NAME" 2>/dev/null || true
# 지운 뒤 새로 넣는다. 덮어쓰면 옛 파일이 남아 서명이 깨진다.
rm -rf "$TARGET"
# ditto는 코드 서명과 확장 속성을 보존한다. cp -R은 그러지 못한다.
ditto "$STAGING" "$TARGET"
codesign --verify "$TARGET" 2>&1 | sed 's/^/   /' || fail "서명 검증 실패"

open "$TARGET"
echo "✓ $TARGET"

if [ "$FIRST_INSTALL" = true ]; then
    cat <<'NOTICE'

  ── 처음 설치했습니다 ──

  응용 프로그램 · Launchpad · Spotlight에서 AltTeb으로 찾을 수 있습니다.

  권한(손쉬운 사용·화면 기록)과 로그인 항목은 **그대로 이어집니다.** TCC는 경로만이 아니라
  코드 서명으로도 앱을 식별하고, 로그인 등록은 번들 ID를 따라 옮겨 갑니다(실측 —
  docs/verified-system-behaviors.md). 다만 고정 인증서 없이 ad-hoc으로 서명했다면
  다시 줘야 할 수 있습니다. ./Scripts/make-cert.sh 를 쓰는 이유입니다.

  시스템 설정 › 개인정보 보호 및 보안 목록에 옛 경로(build 폴더) 항목이 남아 있으면
  빼도 됩니다.

NOTICE
fi
