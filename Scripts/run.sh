#!/usr/bin/env bash
#
# 빌드 → 기존 인스턴스 종료 → 실행.
#
set -euo pipefail

ROOT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
APP_NAME="AltTeb"

"$ROOT_DIR/Scripts/bundle.sh"

if pgrep -x "$APP_NAME" > /dev/null; then
    echo "▸ 실행 중인 인스턴스 종료"
    pkill -x "$APP_NAME"
    for _ in $(seq 50); do
        pgrep -x "$APP_NAME" > /dev/null || break
        sleep 0.1
    done
fi

echo "▸ 실행"
open "$ROOT_DIR/build/$APP_NAME.app"
echo
echo "로그 보기:"
echo "  log stream --predicate 'subsystem == \"com.local.altteb\"' --level debug"
