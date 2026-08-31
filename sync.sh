#!/usr/bin/env bash
# gvo-skills/sync.sh — One-command sync for any environment
# Usage: ./sync.sh [--force] [--strict]
#
#   --force   allow a merge pull instead of fast-forward-only (manual use only)
#   --strict  exit non-zero when the pull fails (default is exit 0, so a broken
#             sync can never block a Claude session from starting)
set -euo pipefail

FORCE=0
STRICT=0
for arg in "$@"; do
    case "$arg" in
        --force)  FORCE=1 ;;
        --strict) STRICT=1 ;;
        *) echo "unknown option: $arg" >&2; exit 2 ;;
    esac
done

REPO_DIR="$(cd "$(dirname "$0")" && pwd)"
SKILLS_LINK="$HOME/.claude/skills"
SYNC_FAILED=0

echo "=== gvo-skills sync ==="
echo "Repo:   $REPO_DIR"
echo "Target: $SKILLS_LINK"
echo ""

# 1. Pull latest from remote
echo "[1/3] Pulling latest..."
cd "$REPO_DIR"
if git remote get-url origin &>/dev/null; then
    if [ "$FORCE" = "1" ]; then
        pull_cmd=(git pull --no-rebase origin main)
    else
        pull_cmd=(git pull --ff-only origin main)
    fi

    # Capture stderr rather than discarding it. A silent failure here left the
    # Windows checkout frozen from 2026-08-06 to 2026-08-31 (583 failed runs):
    # git's real explanation went to /dev/null and the warning scrolled past.
    if pull_out="$("${pull_cmd[@]}" 2>&1)"; then
        echo "$pull_out" | sed 's/^/  /'
    else
        SYNC_FAILED=1
        echo "  !! SYNC FAILED — this checkout is NOT up to date."
        echo "  !! repo: $REPO_DIR"
        echo "  !! git said:"
        echo "$pull_out" | sed 's/^/  !!   /'

        git fetch origin main --quiet 2>/dev/null || true
        ahead="$(git rev-list --count origin/main..HEAD 2>/dev/null || echo '?')"
        behind="$(git rev-list --count HEAD..origin/main 2>/dev/null || echo '?')"
        dirty="$(git status --porcelain 2>/dev/null | grep -vc '^??' || true)"
        echo "  !! state: ${ahead} local commit(s) not on origin, ${behind} missing, ${dirty} uncommitted"

        if [ "$ahead" != "0" ] && [ "$ahead" != "?" ]; then
            echo "  !! CAUSE: this checkout has commits origin does not, so it cannot fast-forward."
            echo "  !!   inspect : git -C $REPO_DIR log --oneline origin/main..HEAD"
            echo "  !!   keep    : git -C $REPO_DIR push origin main"
            echo "  !!   discard : git -C $REPO_DIR tag archive/pre-reset HEAD && git -C $REPO_DIR reset --hard origin/main"
        elif [ "$dirty" != "0" ]; then
            echo "  !! CAUSE: uncommitted local changes are blocking the pull."
            echo "  !!   inspect : git -C $REPO_DIR status"
        else
            echo "  !! CAUSE: not a divergence or local edits — read git's message above."
        fi
    fi
else
    echo "  SKIP: no remote configured yet"
fi

# 2. Verify symlink
echo "[2/3] Checking symlink..."
if [ -L "$SKILLS_LINK" ]; then
    current_target="$(readlink -f "$SKILLS_LINK")"
    expected_target="$(readlink -f "$REPO_DIR/skills")"
    if [ "$current_target" = "$expected_target" ]; then
        echo "  OK: $SKILLS_LINK -> $REPO_DIR/skills"
    else
        echo "  NOTE: $SKILLS_LINK -> $current_target (not this checkout)"
        echo "        Expected if this environment has more than one checkout;"
        echo "        run setup.sh only if that link is genuinely wrong."
    fi
elif [ -d "$SKILLS_LINK" ]; then
    echo "  WARN: $SKILLS_LINK is a real directory, not a symlink"
    echo "  Run setup.sh to migrate"
else
    echo "  MISSING: $SKILLS_LINK does not exist"
    echo "  Run setup.sh to create"
fi

# 3. Inventory
echo "[3/3] Skill inventory:"
skill_count=$(find "$REPO_DIR/skills" -maxdepth 2 -name "SKILL.md" | wc -l)
# grep -c exits 1 on zero matches even when the file exists, so a bare
# `|| echo "?"` printed BOTH the count and a stray "?".
if [ -f "$REPO_DIR/skills/nexus/registry.json" ]; then
    registry_count=$(grep -c '^      "name":' "$REPO_DIR/skills/nexus/registry.json" || true)
else
    registry_count="?"
fi
echo "  SKILL.md files:    $skill_count"
echo "  Registry entries:  $registry_count"
echo ""

if [ "$SYNC_FAILED" = "1" ]; then
    echo "SYNC INCOMPLETE — the skills in this checkout are stale. See the !! lines above."
    if [ "$STRICT" = "1" ]; then
        exit 1
    fi
    exit 0
fi

echo "Done."
