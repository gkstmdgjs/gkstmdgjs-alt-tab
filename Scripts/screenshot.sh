#!/usr/bin/env bash
#
# README에 넣을 스위처 스크린샷을 찍는다.
#
#   ./Scripts/screenshot.sh                 # 전체 화면
#   ./Scripts/screenshot.sh --area          # 영역을 마우스로 지정
#
# **왜 스크립트로 두는가** — 스위처는 Option을 누르고 있는 동안에만 떠 있어서
# 평범한 캡처 단축키로는 찍을 수 없다. 지연 캡처를 걸어 두고 그동안 키를 누르고
# 있어야 한다. 그 절차를 매번 기억하는 대신 여기 담는다.
set -euo pipefail

ROOT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
OUTPUT_DIR="$ROOT_DIR/docs/images"
OUTPUT="$OUTPUT_DIR/switcher.png"

# 키를 누를 손이 도착할 시간. 3초는 짧아 놓치고, 10초는 팔이 아프다.
CAPTURE_DELAY=5

fail() {
    echo "✗ $1" >&2
    exit 1
}

pgrep -x AltTeb >/dev/null \
    || fail "AltTeb이 실행 중이 아닙니다. ./Scripts/install.sh 를 먼저 하세요."

MODE="${1:-}"
CAPTURE_ARGS=(-x -T "$CAPTURE_DELAY")
[ "$MODE" = "--area" ] && CAPTURE_ARGS=(-x -s)

mkdir -p "$OUTPUT_DIR"

cat <<GUIDE

  ⚠️  찍힌 화면에는 지금 열려 있는 다른 창도 함께 나옵니다.
      올리기 전에 반드시 열어서 확인하세요.

  1. 이 창을 뒤로 보내고 보여 주고 싶은 창들을 앞에 둡니다
  2. ⌥ Option 을 누른 채 ⇥ Tab 을 쳐서 목록을 띄웁니다
  3. 찍힐 때까지 ⌥ 를 계속 누르고 있습니다

GUIDE

if [ "$MODE" = "--area" ]; then
    echo "▸ 영역을 드래그하세요 (그 전에 스위처를 띄워 두세요)"
else
    echo "▸ ${CAPTURE_DELAY}초 뒤에 찍습니다"
fi

screencapture "${CAPTURE_ARGS[@]}" "$OUTPUT"

[ -f "$OUTPUT" ] || fail "취소되었거나 화면 기록 권한이 없습니다."

echo "✓ $OUTPUT"
echo "  $(sips -g pixelWidth -g pixelHeight "$OUTPUT" | tail -2 | tr -d ' \n' | sed 's/pixelWidth:/너비 /;s/pixelHeight:/  높이 /')"
echo
echo "  확인한 뒤 README.md 상단의 <img> 주석을 벗기세요."
