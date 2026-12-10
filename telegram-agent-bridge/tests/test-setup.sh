#!/usr/bin/env bash
# TDD tests for telegram-agent-bridge/setup.sh
# Runs completely in a temporary sandbox with a local bare git remote and fake .bashrc.

set -uo pipefail

TEST_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
BRIDGE_SETUP_DIR="$(cd "${TEST_DIR}/.." && pwd)"
SETUP_SCRIPT="${BRIDGE_SETUP_DIR}/setup.sh"
README_FILE="${BRIDGE_SETUP_DIR}/README.md"

PASS=0
FAIL=0

check() {
    local desc="$1"; shift
    if "$@"; then
        echo "  ok   - $desc"
        PASS=$((PASS + 1))
    else
        echo "  FAIL - $desc"
        FAIL=$((FAIL + 1))
    fi
}

echo "=== Running TDD tests for telegram-agent-bridge/setup.sh ==="

check "setup.sh exists and is executable" test -x "$SETUP_SCRIPT"
check "README.md exists" test -f "$README_FILE"

SANDBOX="$(mktemp -d)"
trap 'rm -rf "$SANDBOX"' EXIT

# Create a local bare git repository mimicking telegram-agent-bridge
SRC_REPO="$SANDBOX/src-repo"
BARE_REMOTE="$SANDBOX/telegram-agent-bridge.git"
mkdir -p "$SRC_REPO"
cat > "$SRC_REPO/pyproject.toml" <<'EOF'
[project]
name = "telegram-agent-bridge"
version = "0.1.0"
EOF
cat > "$SRC_REPO/start-bridge.sh" <<'EOF'
#!/usr/bin/env bash
exit 0
EOF
chmod +x "$SRC_REPO/start-bridge.sh"
git -C "$SRC_REPO" init -q
git -C "$SRC_REPO" config user.email "test@example.com"
git -C "$SRC_REPO" config user.name "Test User"
git -C "$SRC_REPO" add pyproject.toml start-bridge.sh
git -C "$SRC_REPO" commit -q -m "initial"
git clone -q --bare "$SRC_REPO" "$BARE_REMOTE"

# Mock uv, agy, and flock on PATH so tests do not depend on external tools/network
FAKE_BIN="$SANDBOX/bin"
UV_LOG="$SANDBOX/uv.log"
mkdir -p "$FAKE_BIN"
cat > "$FAKE_BIN/uv" <<EOF
#!/usr/bin/env bash
echo "\$*" >> "$UV_LOG"
exit 0
EOF
cat > "$FAKE_BIN/agy" <<'EOF'
#!/usr/bin/env bash
exit 0
EOF
cat > "$FAKE_BIN/flock" <<'EOF'
#!/usr/bin/env bash
exit 0
EOF
chmod +x "$FAKE_BIN/uv" "$FAKE_BIN/agy" "$FAKE_BIN/flock"

TEST_PATH="${FAKE_BIN}:${PATH}"

# 1. Fresh clone + uv sync + bashrc registration
TARGET_DIR="$SANDBOX/projects/telegram-agent-bridge"
FAKE_BASHRC="$SANDBOX/.bashrc"
mkdir -p "$SANDBOX/projects"
touch "$FAKE_BASHRC"

if [[ -x "$SETUP_SCRIPT" ]]; then
    out_run1="$(
        PATH="$TEST_PATH" \
        TG_BRIDGE_REPO_URL="$BARE_REMOTE" \
        TG_BRIDGE_DIR="$TARGET_DIR" \
        TG_BRIDGE_BASHRC="$FAKE_BASHRC" \
        "$SETUP_SCRIPT" 2>&1
    )"
    rc1=$?
    EXPECTED_LINE="[ -x ${TARGET_DIR}/start-bridge.sh ] && ${TARGET_DIR}/start-bridge.sh"

    check "first run exits 0" test "$rc1" -eq 0
    check "clones repository into target sibling path" test -d "${TARGET_DIR}/.git"
    check "runs uv sync in target directory" grep -q -- "--directory ${TARGET_DIR} sync" "$UV_LOG"
    check "writes exact auto-start line to bashrc" grep -qxF "$EXPECTED_LINE" "$FAKE_BASHRC"
    check "prints exact bashrc line in output" bash -c 'printf "%s\n" "$1" | grep -qF "$2"' _ "$out_run1" "$EXPECTED_LINE"

    # 2. Idempotent re-run: no duplicate line in bashrc, no clone failure
    out_run2="$(
        PATH="$TEST_PATH" \
        TG_BRIDGE_REPO_URL="$BARE_REMOTE" \
        TG_BRIDGE_DIR="$TARGET_DIR" \
        TG_BRIDGE_BASHRC="$FAKE_BASHRC" \
        "$SETUP_SCRIPT" 2>&1
    )"
    rc2=$?
    line_count="$(grep -cxF "$EXPECTED_LINE" "$FAKE_BASHRC" || true)"

    check "second run exits 0" test "$rc2" -eq 0
    check "bashrc auto-start line appears exactly once after re-run" test "$line_count" -eq 1

    # 3. --print-only does not modify bashrc
    PRINT_BASHRC="$SANDBOX/.bashrc_print_only"
    touch "$PRINT_BASHRC"
    out_print="$(
        PATH="$TEST_PATH" \
        TG_BRIDGE_REPO_URL="$BARE_REMOTE" \
        TG_BRIDGE_DIR="$TARGET_DIR" \
        TG_BRIDGE_BASHRC="$PRINT_BASHRC" \
        "$SETUP_SCRIPT" --print-only 2>&1
    )"
    rc_print=$?

    check "--print-only exits 0" test "$rc_print" -eq 0
    check "--print-only leaves bashrc untouched" test ! -s "$PRINT_BASHRC"
    check "--print-only outputs exact bashrc line" bash -c 'printf "%s\n" "$1" | grep -qF "$2"' _ "$out_print" "$EXPECTED_LINE"

    # 4. Non-git collision directory fails cleanly
    COLLISION_DIR="$SANDBOX/projects/non-git-dir"
    mkdir -p "$COLLISION_DIR"
    PATH="$TEST_PATH" \
    TG_BRIDGE_REPO_URL="$BARE_REMOTE" \
    TG_BRIDGE_DIR="$COLLISION_DIR" \
    TG_BRIDGE_BASHRC="$FAKE_BASHRC" \
    "$SETUP_SCRIPT" >/dev/null 2>&1
    rc_collision=$?
    check "non-git directory collision exits non-zero" test "$rc_collision" -ne 0
else
    echo "  SKIP - behavioral checks skipped until setup.sh exists"
    FAIL=$((FAIL + 1))
fi

# 5. Public-safety check: no real bot tokens in setup files
if [[ -f "$SETUP_SCRIPT" ]] && [[ -f "$README_FILE" ]]; then
    check "no Telegram bot token pattern in setup files" bash -c '! grep -qE "[0-9]{8,12}:AA[A-Za-z0-9_-]{20,}" "$1" "$2"' _ "$SETUP_SCRIPT" "$README_FILE"
fi

echo "Summary: $PASS passed, $FAIL failed"
exit "$FAIL"
