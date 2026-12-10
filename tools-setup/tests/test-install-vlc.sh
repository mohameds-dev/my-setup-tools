#!/bin/bash
# End-to-end test for ../install-vlc.sh.
#
# Validates:
#   1. Script existence and executability.
#   2. Installation of VLC package via apt (or isolated apt wrapper in test).
#   3. Configuration of audio and video MIME associations to vlc.desktop.
#   4. Idempotency: re-running does not fail and preserves default associations.
set -uo pipefail

DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
INSTALLER="$DIR/install-vlc.sh"

PASS=0
FAIL=0
check() {
    local desc="$1"; shift
    if "$@"; then
        echo "  ok   - $desc"; PASS=$((PASS + 1))
    else
        echo "  FAIL - $desc"; FAIL=$((FAIL + 1))
    fi
}

echo "# Step 1: Checking installer script existence"
check "installer script exists" test -f "$INSTALLER"
check "installer script is executable" test -x "$INSTALLER"

if [ ! -f "$INSTALLER" ]; then
    echo
    echo "Installer $INSTALLER does not exist."
    echo "passed: $PASS  failed: $((FAIL + 1))"
    exit 1
fi

FAKE_DIR="$(mktemp -d)"
FAKE_CONFIG="$FAKE_DIR/config"
FAKE_SHARE="$FAKE_DIR/share"
FAKE_BIN="$FAKE_DIR/bin"
mkdir -p "$FAKE_CONFIG" "$FAKE_SHARE/applications" "$FAKE_BIN"
trap 'rm -rf "$FAKE_DIR"' EXIT

# Mock apt-get and sudo to simulate package installation in non-root test environment
cat <<EOF > "$FAKE_BIN/apt-get"
#!/bin/bash
echo "mock apt-get: \$*"
if [ "\$1" = "install" ] || [ "\$2" = "install" ]; then
    touch "$FAKE_BIN/vlc"
    chmod +x "$FAKE_BIN/vlc"
    cat <<'DESKTOP' > "$FAKE_SHARE/applications/vlc.desktop"
[Desktop Entry]
Name=VLC media player
Exec=/usr/bin/vlc %U
Type=Application
MimeType=audio/mpeg;audio/flac;audio/wav;video/mp4;video/x-matroska;video/webm;
DESKTOP
fi
exit 0
EOF
chmod +x "$FAKE_BIN/apt-get"

cat <<'EOF' > "$FAKE_BIN/sudo"
#!/bin/bash
if [ "$1" = "-v" ] || [ "$1" = "-n" ]; then
    exit 0
fi
"$@"
EOF
chmod +x "$FAKE_BIN/sudo"

run_installer() {
    PATH="$FAKE_BIN:$PATH" \
    XDG_CONFIG_HOME="$FAKE_CONFIG" \
    XDG_DATA_HOME="$FAKE_SHARE" \
    XDG_DATA_DIRS="$FAKE_SHARE:/usr/share" \
    bash "$INSTALLER"
}

echo "# Step 2: Running installer"
OUT1="$(run_installer 2>&1)"; RC1=$?
echo "$OUT1" | sed 's/^/    | /'
check "installer exits 0" test "$RC1" -eq 0

MIME_FILE="$FAKE_CONFIG/mimeapps.list"
check "mimeapps.list created" test -f "$MIME_FILE"

# Verify core audio MIME types
check "audio/mpeg is set to vlc.desktop" grep -q "audio/mpeg=vlc.desktop" "$MIME_FILE"
check "audio/flac is set to vlc.desktop" grep -q "audio/flac=vlc.desktop" "$MIME_FILE"
check "audio/x-wav is set to vlc.desktop" grep -q "audio/x-wav=vlc.desktop" "$MIME_FILE"

# Verify core video MIME types
check "video/mp4 is set to vlc.desktop" grep -q "video/mp4=vlc.desktop" "$MIME_FILE"
check "video/x-matroska is set to vlc.desktop" grep -q "video/x-matroska=vlc.desktop" "$MIME_FILE"
check "video/webm is set to vlc.desktop" grep -q "video/webm=vlc.desktop" "$MIME_FILE"

echo "# Step 3: Idempotency check (second run)"
OUT2="$(run_installer 2>&1)"; RC2=$?
echo "$OUT2" | sed 's/^/    | /'
check "second run exits 0" test "$RC2" -eq 0
check "second run reports vlc is already installed or configured" \
    bash -c 'grep -qi "already installed" <<<"$1"' _ "$OUT2"

echo
echo "passed: $PASS  failed: $FAIL"
[ "$FAIL" -eq 0 ]
