#!/usr/bin/env bash
#
# swift build 결과물을 .app 번들로 조립하고 고정 identity로 서명한다.
#
# 사용법:
#   ./Scripts/bundle.sh              # debug 빌드
#   CONFIG=release ./Scripts/bundle.sh
#
set -euo pipefail

ROOT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
APP_NAME="AltTeb"
CONFIG="${CONFIG:-debug}"
SIGN_IDENTITY="${ALTTEB_SIGN_IDENTITY:-AltTeb Dev}"

# 조립만 여기서 한다. 실행은 `install.sh`가 /Applications로 옮긴 것으로 한다 —
# 두 곳에서 띄우면 이벤트 탭이 겹쳐 Option+Tab이 두 번 동작한다.
APP_BUNDLE="$ROOT_DIR/build/$APP_NAME.app"

echo "▸ 빌드 ($CONFIG)"
swift build --package-path "$ROOT_DIR" -c "$CONFIG"
BIN_PATH="$(swift build --package-path "$ROOT_DIR" -c "$CONFIG" --show-bin-path)/$APP_NAME"

echo "▸ 번들 조립"
rm -rf "$APP_BUNDLE"
mkdir -p "$APP_BUNDLE/Contents/MacOS" "$APP_BUNDLE/Contents/Resources"
cp "$BIN_PATH" "$APP_BUNDLE/Contents/MacOS/$APP_NAME"
cp "$ROOT_DIR/Resources/Info.plist" "$APP_BUNDLE/Contents/Info.plist"
printf 'APPL????' > "$APP_BUNDLE/Contents/PkgInfo"

# 버전은 **git 태그 하나가 답한다.**
#
# 앱이 자기 버전을 Info.plist로 말하고 배포처는 태그로 말하는데, 둘을 손으로 맞추면 반드시
# 어긋난다. 태그만 밀고 plist를 안 올리면 받아서 빌드해도 옛 버전이라 "새 버전 있음"이
# 영영 사라지지 않는다. 그래서 원본 plist는 그대로 두고 **번들 안의 사본만** 태그로 덮는다.
#
# 태그가 없거나 git 저장소가 아니면(소스만 받은 경우) plist에 적힌 값을 그대로 쓴다.

# 지금 커밋에 붙은 태그를 먼저 본다. `git describe`만 쓰면 한 커밋에 태그가 둘일 때
# 어느 것을 고를지 예측할 수 없다 — lightweight 태그는 날짜가 없어 순서가 정해지지 않는다.
# `--sort=-v:refname`이 버전 역순이라 첫 줄이 가장 높은 버전이다.
TAG_VERSION="$(git -C "$ROOT_DIR" tag --points-at HEAD --sort=-v:refname 2>/dev/null | head -1 || true)"
# 태그 뒤로 커밋을 더 쌓았으면 아직 그 버전이다. 가장 가까운 조상 태그를 쓴다.
if [ -z "$TAG_VERSION" ]; then
    TAG_VERSION="$(git -C "$ROOT_DIR" describe --tags --abbrev=0 2>/dev/null || true)"
fi
TAG_VERSION="${TAG_VERSION#v}"
COMMIT_COUNT="$(git -C "$ROOT_DIR" rev-list --count HEAD 2>/dev/null || true)"

if [ -n "$TAG_VERSION" ]; then
    plutil -replace CFBundleShortVersionString -string "$TAG_VERSION" "$APP_BUNDLE/Contents/Info.plist"
    echo "   버전 $TAG_VERSION (태그)"
fi
if [ -n "$COMMIT_COUNT" ]; then
    plutil -replace CFBundleVersion -string "$COMMIT_COUNT" "$APP_BUNDLE/Contents/Info.plist"
fi

# 아이콘은 Scripts/make-icon.sh로 만든다. 없으면 기본 아이콘으로 실행된다.
if [ -f "$ROOT_DIR/Resources/AppIcon.icns" ]; then
    cp "$ROOT_DIR/Resources/AppIcon.icns" "$APP_BUNDLE/Contents/Resources/"
else
    echo "⚠︎  아이콘이 없습니다. ./Scripts/make-icon.sh 를 먼저 실행하세요."
fi

# SwiftPM이 리소스를 번들로 뽑아낸 경우 함께 복사한다 (現 없음, 향후 대비)
for resource_bundle in "$(dirname "$BIN_PATH")"/*.bundle; do
    [ -e "$resource_bundle" ] || continue
    cp -R "$resource_bundle" "$APP_BUNDLE/Contents/Resources/"
done

if security find-identity -v -p codesigning | grep -qF "$SIGN_IDENTITY"; then
    echo "▸ 서명 ('$SIGN_IDENTITY')"
    codesign --force --sign "$SIGN_IDENTITY" \
        --entitlements "$ROOT_DIR/Resources/$APP_NAME.entitlements" \
        --timestamp=none \
        "$APP_BUNDLE"
else
    echo "⚠︎  '$SIGN_IDENTITY' 인증서가 없어 ad-hoc 서명으로 대체합니다."
    echo "   재빌드할 때마다 손접근성·화면 기록 권한이 초기화됩니다."
    echo "   ./Scripts/make-cert.sh 를 먼저 실행하세요."
    codesign --force --sign - \
        --entitlements "$ROOT_DIR/Resources/$APP_NAME.entitlements" \
        "$APP_BUNDLE"
fi

codesign --verify --verbose=2 "$APP_BUNDLE" 2>&1 | sed 's/^/   /'
echo "✓ $APP_BUNDLE"
