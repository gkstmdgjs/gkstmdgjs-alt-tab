#!/usr/bin/env bash
#
# 새 버전을 낸다. 태그를 붙이고 GitHub 릴리스까지 만든다.
#
#   ./Scripts/release.sh 0.2.0
#   SKIP_TESTS=1 ./Scripts/release.sh 0.2.0     # 급할 때만. 왜 건너뛰는지 알고 쓴다.
#
# **버전은 git 태그 하나가 답한다.** `Resources/Info.plist`는 손대지 않는다 —
# `bundle.sh`가 태그를 읽어 번들 사본에만 써넣는다.
#
# 릴리스를 만드는 이유는 노트 때문이다. 태그만 밀면 앱의 "릴리스 열기"가 소스 파일 목록으로
# 가서 무엇이 바뀌었는지 알 수 없다. 릴리스가 있으면 그 페이지가 곧 변경 이력이라
# CHANGELOG 파일을 따로 두지 않아도 된다.
set -euo pipefail

ROOT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
cd "$ROOT_DIR"

VERSION="${1:-}"
SKIP_TESTS="${SKIP_TESTS:-}"
MAIN_BRANCH="main"

fail() {
    echo "✗ $1" >&2
    exit 1
}

# MARK: - 가드

[ -n "$VERSION" ] || fail "버전을 주세요. 예: ./Scripts/release.sh 0.2.0"

# `v`를 붙여 주는 대신 거절한다. 태그는 `v0.2.0`, 인자는 `0.2.0`으로 자리를 고정해야
# 어느 쪽을 쓰는지 헷갈리지 않는다.
[[ "$VERSION" =~ ^[0-9]+\.[0-9]+\.[0-9]+$ ]] \
    || fail "'$VERSION'은 major.minor.patch 형식이 아닙니다 (v는 빼고 주세요)"

TAG="v$VERSION"

[ -z "$(git status --porcelain)" ] \
    || fail "작업 트리에 커밋하지 않은 변경이 있습니다. 먼저 정리하세요."

CURRENT_BRANCH="$(git rev-parse --abbrev-ref HEAD)"
[ "$CURRENT_BRANCH" = "$MAIN_BRANCH" ] \
    || fail "$MAIN_BRANCH 브랜치에서만 낼 수 있습니다 (지금 $CURRENT_BRANCH)"

git fetch --quiet --tags origin
[ "$(git rev-parse HEAD)" = "$(git rev-parse "origin/$MAIN_BRANCH")" ] \
    || fail "원격과 지점이 다릅니다. push하거나 pull한 뒤 다시 시도하세요."

# MARK: - 버전 검증

git rev-parse -q --verify "refs/tags/$TAG" >/dev/null \
    && fail "$TAG 는 이미 있습니다. 태그를 옮기면 받는 쪽이 어긋납니다."

# 낮은 버전을 실수로 내면 앱이 "최신"이라 답해 **조용히 무시된다.** 여기서 막는다.
LATEST_TAG="$(git tag --sort=-v:refname | head -1 || true)"
if [ -n "$LATEST_TAG" ]; then
    HIGHEST="$(printf '%s\n%s\n' "${LATEST_TAG#v}" "$VERSION" | sort -V | tail -1)"
    [ "$HIGHEST" = "$VERSION" ] \
        || fail "$VERSION 은 지금 최신인 $LATEST_TAG 보다 낮습니다."
fi

echo "▸ $TAG 를 냅니다 (직전: ${LATEST_TAG:-없음})"

# MARK: - 품질 게이트
#
# 깨진 코드에 태그가 붙으면 그것을 받은 기계가 빌드조차 못 한다. 태그는 되돌리기 번거로우니
# 붙이기 전에 확인한다.

if [ -n "$SKIP_TESTS" ]; then
    echo "⚠︎  품질 게이트를 건너뜁니다 (SKIP_TESTS)"
else
    echo "▸ 빌드"
    BUILD_LOG="$(swift build 2>&1)" || { echo "$BUILD_LOG"; fail "빌드 실패"; }
    if echo "$BUILD_LOG" | grep -q "warning:"; then
        echo "$BUILD_LOG" | grep "warning:" | head -5
        fail "경고가 있습니다. 이 저장소는 경고 0건을 유지합니다."
    fi

    echo "▸ 테스트"
    TEST_LOG="$(./Scripts/test.sh 2>&1)" || { echo "$TEST_LOG" | tail -20; fail "테스트 실패"; }
    echo "$TEST_LOG" | grep -E "Test run with" | tail -1 | sed 's/^/   /'
fi

# MARK: - 태그와 릴리스

echo "▸ 태그"
git tag "$TAG"
git push --quiet origin "$TAG"

# 바뀐 것은 지난 태그 이후의 커밋 메시지다. `[타입] 설명` 형식이라 그대로 읽을 만하다.
if [ -n "$LATEST_TAG" ]; then
    CHANGES="$(git log --format='- %s' "$LATEST_TAG..$TAG")"
else
    CHANGES="$(git log --format='- %s' "$TAG")"
fi
[ -n "$CHANGES" ] || CHANGES="- 변경 없음"

# 설치 안내를 노트마다 붙인다. **릴리스 페이지로 바로 오는 사람은 README를 거치지 않는다.**
# 여기가 비면 받아서 무엇을 해야 하는지 알 수 없고, 특히 `.app`을 첨부하지 않는 이유를
# 말하지 않으면 "받을 파일이 없다"는 질문이 반복된다.
REPO_SLUG="$(gh repo view --json nameWithOwner -q .nameWithOwner)"
REPO_NAME="${REPO_SLUG#*/}"

NOTES="$CHANGES

## 설치

\`\`\`bash
git clone --branch $TAG https://github.com/$REPO_SLUG.git
cd $REPO_NAME
./Scripts/make-cert.sh      # 최초 1회 — 자체 서명 인증서
./Scripts/install.sh        # 빌드 → 서명 → /Applications 설치 → 실행
\`\`\`

**빌드된 앱은 첨부하지 않습니다.** 자체 서명이라 내려받는 순간 Gatekeeper가 막아
\"손상되었기 때문에 열 수 없습니다\"가 뜹니다. 직접 빌드한 앱에는 그 표시가 붙지 않아
그대로 실행됩니다. 자세한 내용은 [README](https://github.com/$REPO_SLUG#-설치)에 있습니다.

필요한 것 — macOS 14 이상, Swift 6 툴체인"

echo "▸ 릴리스"
gh release create "$TAG" --title "$VERSION" --notes "$NOTES" >/dev/null

echo "✓ $TAG"
echo "  $(gh release view "$TAG" --json url -q .url)"
echo
echo "$NOTES" | sed 's/^/   /'
