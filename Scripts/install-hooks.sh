#!/usr/bin/env bash
#
# 이 저장소의 커밋·push를 gkstmdgjs 계정으로만 남기도록 git hook을 설치한다.
#
# hook은 `.git/hooks/`에 살고 **git으로 추적되지 않는다** — 클론해도 따라오지 않으므로
# 새 기계에서는 이 스크립트를 한 번 돌려야 한다.
#
#   ./Scripts/install-hooks.sh
#
set -euo pipefail

ROOT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
HOOKS_DIR="$ROOT_DIR/.git/hooks"

# 공개 저장소에 실제 주소를 남기지 않기 위해 GitHub noreply를 쓴다. 계정 연결은 동일하다.
EXPECTED_NAME="gkstmdgjs"
EXPECTED_EMAIL="85277920+gkstmdgjs@users.noreply.github.com"

if [ ! -d "$HOOKS_DIR" ]; then
    echo "git 저장소가 아닙니다: $ROOT_DIR"
    exit 1
fi

echo "▸ git 신원 고정 (--local)"
git -C "$ROOT_DIR" config --local user.name "$EXPECTED_NAME"
git -C "$ROOT_DIR" config --local user.email "$EXPECTED_EMAIL"

# 커밋하는 순간 막는다. 잘못 쌓은 뒤 되돌리는 것보다 그 자리에서 걸리는 편이 싸다.
echo "▸ pre-commit"
cat > "$HOOKS_DIR/pre-commit" <<HOOK
#!/bin/sh
EXPECTED="$EXPECTED_EMAIL"
actual="\$(git config user.email)"
if [ "\$actual" != "\$EXPECTED" ]; then
    echo "커밋 거부 — user.email이 '\$actual' 입니다."
    echo "이 저장소는 gkstmdgjs로만 커밋합니다. 되돌리려면:"
    echo "  git config --local user.email \"\$EXPECTED\""
    exit 1
fi
HOOK

# 트레일러 하나가 기여자 목록을 늘린다. 실제로 \`Co-Authored-By\`가 붙은 커밋들 때문에
# 쓰지도 않은 계정이 Contributors에 올라왔고, 지우려고 저장소를 다시 만들어야 했다.
echo "▸ commit-msg"
cat > "$HOOKS_DIR/commit-msg" <<'HOOK'
#!/bin/sh
if grep -qi '^Co-Authored-By:' "$1"; then
    echo "커밋 거부 — 메시지에 Co-Authored-By 트레일러가 있습니다."
    echo "이 저장소는 gkstmdgjs 단독으로만 기록합니다. 그 줄을 지우고 다시 커밋하세요."
    exit 1
fi
HOOK

# 마지막 방어선. pre-commit은 \`--author\` 지정이나 rebase로 비켜 갈 수 있으므로,
# **실제로 올라갈 커밋들**의 author와 committer를 여기서 다시 본다.
echo "▸ pre-push"
cat > "$HOOKS_DIR/pre-push" <<HOOK
#!/bin/sh
EXPECTED="$EXPECTED_EMAIL"
ZERO="0000000000000000000000000000000000000000"
status=0

while read -r _local_ref local_sha _remote_ref remote_sha; do
    # 브랜치 삭제는 검사할 커밋이 없다.
    [ "\$local_sha" = "\$ZERO" ] && continue

    if [ "\$remote_sha" = "\$ZERO" ]; then
        range="\$local_sha"          # 원격에 없던 ref — 조상 전체를 본다
    else
        range="\$remote_sha..\$local_sha"
    fi

    bad="\$(git log --format='%h %ae %ce' "\$range" | awk -v e="\$EXPECTED" '\$2 != e || \$3 != e { print \$1 }')"
    if [ -n "\$bad" ]; then
        echo "push 거부 — gkstmdgjs 이외의 신원이 섞인 커밋:"
        echo "\$bad" | sed 's/^/  /'
        echo "고치려면: git rebase --root --exec 'git commit --amend --no-edit --reset-author'"
        status=1
    fi

    # 트레일러도 여기서 마지막으로 본다. rebase나 amend로 되살아난 것을 잡는다.
    if git log --format='%B' "\$range" | grep -qi '^Co-Authored-By:'; then
        echo "push 거부 — Co-Authored-By 트레일러가 남은 커밋이 있습니다."
        echo "고치려면: git filter-branch -f --msg-filter 'sed \"/^Co-Authored-By:/d\"' -- --all"
        status=1
    fi
done

exit \$status
HOOK

chmod +x "$HOOKS_DIR/pre-commit" "$HOOKS_DIR/commit-msg" "$HOOKS_DIR/pre-push"

echo "✓ 설치 완료 — $(git -C "$ROOT_DIR" config user.name) <$(git -C "$ROOT_DIR" config user.email)>"
