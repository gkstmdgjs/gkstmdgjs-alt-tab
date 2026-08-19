#!/usr/bin/env bash
#
# Resources/AppIcon.jpeg 로 앱 아이콘(.icns)을 만든다.
#
# 원본 그림을 바꾼 뒤 이 스크립트만 다시 돌리면 모든 크기가 새로 생성된다.
# macOS는 아이콘을 강하게 캐시하므로, 바꿔도 Dock이나 Finder에 그대로면
# `killall Dock` 또는 재로그인이 필요할 수 있다.
#
set -euo pipefail

ROOT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
SOURCE="$ROOT_DIR/Resources/AppIcon.jpeg"
OUTPUT="$ROOT_DIR/Resources/AppIcon.icns"

if [ ! -f "$SOURCE" ]; then
    echo "원본이 없습니다: $SOURCE"
    exit 1
fi

WORK_DIR="$(mktemp -d)"
trap 'rm -rf "$WORK_DIR"' EXIT
ICONSET="$WORK_DIR/AppIcon.iconset"
mkdir -p "$ICONSET"

# 아이콘은 정사각형이어야 한다. 원본이 이미 정사각형이면 이 단계는 그대로 통과하고,
# 아니면 짧은 변 기준으로 가운데를 잘라 맞춘다.
SHORT_SIDE="$(sips -g pixelHeight -g pixelWidth "$SOURCE" \
    | awk '/pixel/ { print $2 }' | sort -n | head -1)"
SQUARE="$WORK_DIR/square.png"

echo "▸ 정사각형으로 자르는 중 (${SHORT_SIDE}x${SHORT_SIDE})"
# 확장자만 바꾸면 sips는 JPEG 데이터를 그대로 쓴다. iconutil은 진짜 PNG를 요구하므로
# 형식을 명시해서 변환한다.
sips -s format png -c "$SHORT_SIDE" "$SHORT_SIDE" "$SOURCE" --out "$SQUARE" > /dev/null

# Retina 대응을 위해 한 변마다 1배와 2배를 모두 넣어야 한다.
echo "▸ 크기별 이미지 생성"
for SIZE in 16 32 128 256 512; do
    sips -z "$SIZE" "$SIZE" "$SQUARE" \
        --out "$ICONSET/icon_${SIZE}x${SIZE}.png" > /dev/null
    sips -z "$((SIZE * 2))" "$((SIZE * 2))" "$SQUARE" \
        --out "$ICONSET/icon_${SIZE}x${SIZE}@2x.png" > /dev/null
done

echo "▸ icns 묶는 중"
iconutil --convert icns "$ICONSET" --output "$OUTPUT"

echo "✓ $OUTPUT"
