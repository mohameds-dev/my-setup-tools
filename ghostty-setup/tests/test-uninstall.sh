#!/bin/bash
# End-to-end sandboxed test for ../uninstall.sh.
#
# Validates that every change made by ../setup.sh is cleanly undone:
#   1. Script existence and executability.
#   2. Stops picom, removes ghostty/picom/fonts-jetbrains-mono packages via apt-get.
#   3. Re-enables xfwm4 built-in compositing (/general/use_compositing = true).
#   4. Removes Ghostty config, Picom config, autostart entry, XFCE helper, and
#      Open-With desktop override, refreshing the desktop database.
#   5. Restores prior backup (*.bak.*) if one existed, and preserves unrelated
#      settings in helpers.rc (e.g. WebBrowser=google-chrome).
#   6. Idempotency: second run with -y exits 0 cleanly.
#   7. Simulated sudo (SUDO_USER set) targets the user's home, not /root.
set -uo pipefail

DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
UNINSTALL="$DIR/uninstall.sh"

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

echo "# Step 1: Checking uninstall script existence"
check "uninstall.sh exists" test -f "$UNINSTALL"
check "uninstall.sh is executable" test -x "$UNINSTALL"

if [ ! -f "$UNINSTALL" ]; then
    echo
    echo "Uninstall script $UNINSTALL does not exist."
    echo "passed: $PASS  failed: $((FAIL + 1))"
    exit 1
fi

FAKE_DIR="$(mktemp -d)"
trap 'rm -rf "$FAKE_DIR"' EXIT

SYSBIN="$FAKE_DIR/sysbin"
mkdir -p "$SYSBIN"
for cmd in bash sh env dirname basename mktemp cat cp mkdir rm mv cmp diff grep sed head tail sort touch chmod id cut getent date tr find rmdir ls; do
    if bin_path="$(command -v "$cmd" 2>/dev/null)"; then
        ln -sf "$bin_path" "$SYSBIN/$cmd"
    fi
done

setup_installed_sandbox() {
    local sandbox="$1"
    rm -rf "$sandbox"
    mkdir -p \
        "$sandbox/home/.config/ghostty" \
        "$sandbox/home/.config/picom" \
        "$sandbox/home/.config/autostart" \
        "$sandbox/home/.config/xfce4" \
        "$sandbox/home/.local/bin" \
        "$sandbox/home/.local/share/xfce4/helpers" \
        "$sandbox/home/.local/share/applications" \
        "$sandbox/bin" \
        "$sandbox/log"

    cp "$DIR/ghostty.config" "$sandbox/home/.config/ghostty/config"
    cp "$DIR/gtk.css" "$sandbox/home/.config/ghostty/gtk.css"
    cp "$DIR/picom.conf" "$sandbox/home/.config/picom/picom.conf"
    echo "Exec=picom" > "$sandbox/home/.config/autostart/picom.desktop"
    echo "#!/usr/bin/env python3" > "$sandbox/home/.local/bin/ghostty-blur-clip"
    sleep 30 >/dev/null 2>&1 &
    MOCK_CLIP_PID=$!
    echo "$MOCK_CLIP_PID" > "$sandbox/home/.config/ghostty/blur-clip.pid"
    echo "Exec=$sandbox/home/.local/bin/ghostty-blur-clip" > "$sandbox/home/.config/autostart/ghostty-blur-clip.desktop"
    cat <<'BASHRC' > "$sandbox/home/.bashrc"
case "$TERM" in
    xterm-color|*-256color|xterm-ghostty) color_prompt=yes;;
esac
BASHRC
    printf "WebBrowser=google-chrome\nTerminalEmulator=ghostty\n" > "$sandbox/home/.config/xfce4/helpers.rc"
    echo "[Desktop Entry]" > "$sandbox/home/.local/share/xfce4/helpers/ghostty.desktop"
    echo "[Desktop Entry]" > "$sandbox/home/.local/share/applications/com.mitchellh.ghostty.desktop"

    # Mock installed packages (ghostty, picom, fonts-jetbrains-mono)
    cat <<'EOF' > "$sandbox/installed_pkgs"
ghostty
picom
fonts-jetbrains-mono
EOF

    cat <<EOF > "$sandbox/bin/dpkg"
#!/bin/bash
if [ "\$1" = "-s" ]; then
    grep -qx "\$2" "$sandbox/installed_pkgs" 2>/dev/null
    exit \$?
fi
/usr/bin/dpkg "\$@"
EOF
    chmod +x "$sandbox/bin/dpkg"

    cat <<EOF > "$sandbox/bin/ghostty"
#!/bin/bash
exit 0
EOF
    chmod +x "$sandbox/bin/ghostty"

    cat <<EOF > "$sandbox/bin/picom"
#!/bin/bash
exit 0
EOF
    chmod +x "$sandbox/bin/picom"

    cat <<EOF > "$sandbox/bin/apt-get"
#!/bin/bash
echo "apt-get \$*" >> "$sandbox/log/calls.log"
for arg in "\$@"; do
    sed -i "/^\${arg}\$/d" "$sandbox/installed_pkgs" 2>/dev/null || true
    [ "\$arg" = "ghostty" ] && rm -f "$sandbox/bin/ghostty"
    [ "\$arg" = "picom" ] && rm -f "$sandbox/bin/picom"
done
exit 0
EOF
    chmod +x "$sandbox/bin/apt-get"

    cat <<'EOF' > "$sandbox/bin/sudo"
#!/bin/bash
if [ "$1" = "-v" ] || [ "$1" = "-n" ]; then exit 0; fi
if [ "$1" = "-A" ]; then shift; fi
"$@"
EOF
    chmod +x "$sandbox/bin/sudo"

    cat <<EOF > "$sandbox/bin/pkill"
#!/bin/bash
echo "pkill \$*" >> "$sandbox/log/calls.log"
exit 0
EOF
    chmod +x "$sandbox/bin/pkill"

# Mock kill removed: Step 2 uses a real background sleep PID.

    cat <<EOF > "$sandbox/bin/xfconf-query"
#!/bin/bash
echo "xfconf-query \$*" >> "$sandbox/log/calls.log"
exit 0
EOF
    chmod +x "$sandbox/bin/xfconf-query"

    cat <<EOF > "$sandbox/bin/update-desktop-database"
#!/bin/bash
echo "update-desktop-database \$*" >> "$sandbox/log/calls.log"
exit 0
EOF
    chmod +x "$sandbox/bin/update-desktop-database"
}

run_uninstall() {
    local sandbox="$1"
    shift
    env \
        HOME="$sandbox/home" \
        XDG_CONFIG_HOME="$sandbox/home/.config" \
        XDG_DATA_HOME="$sandbox/home/.local/share" \
        XDG_CURRENT_DESKTOP="XFCE" \
        DISPLAY=":0.0" \
        PATH="$sandbox/bin:$SYSBIN" \
        "$@" \
        bash "$UNINSTALL" -y
}

echo "# Step 2: Clean uninstall removes all setup artifacts"
SB1="$FAKE_DIR/clean"
setup_installed_sandbox "$SB1"
OUT1="$(run_uninstall "$SB1" 2>&1)"; RC1=$?
echo "$OUT1" | sed 's/^/    | /'
check "uninstall exits 0" test "$RC1" -eq 0
check "stopped picom" grep -q "pkill -x picom" "$SB1/log/calls.log"
check "removed ghostty package via apt-get" grep -q "apt-get remove -y .*ghostty" "$SB1/log/calls.log"
check "removed picom package via apt-get" grep -q "apt-get remove -y .*picom" "$SB1/log/calls.log"
check "removed fonts-jetbrains-mono via apt-get" grep -q "apt-get remove -y .*fonts-jetbrains-mono" "$SB1/log/calls.log"
check "re-enabled xfwm4 compositing" grep -q "xfconf-query -c xfwm4 -p /general/use_compositing -s true" "$SB1/log/calls.log"
check "restored xfwm4 placement_ratio to 20" grep -q "xfconf-query -c xfwm4 -p /general/placement_ratio -s 20" "$SB1/log/calls.log"
check "removed ghostty config" test ! -e "$SB1/home/.config/ghostty/config"
check "removed ghostty gtk.css" test ! -e "$SB1/home/.config/ghostty/gtk.css"
check "removed picom config" test ! -e "$SB1/home/.config/picom/picom.conf"
check "removed picom autostart desktop" test ! -e "$SB1/home/.config/autostart/picom.desktop"
check "removed ghostty-blur-clip binary" test ! -e "$SB1/home/.local/bin/ghostty-blur-clip"
check "removed ghostty-blur-clip autostart desktop" test ! -e "$SB1/home/.config/autostart/ghostty-blur-clip.desktop"
check "stopped ghostty-blur-clip watcher" bash -c '! kill -0 "$1" 2>/dev/null' _ "$MOCK_CLIP_PID"
check "removed ghostty-blur-clip pid file" test ! -e "$SB1/home/.config/ghostty/blur-clip.pid"
check "removed XFCE helper ghostty.desktop" test ! -e "$SB1/home/.local/share/xfce4/helpers/ghostty.desktop"
check "removed Open With desktop override" test ! -e "$SB1/home/.local/share/applications/com.mitchellh.ghostty.desktop"
check "refreshed desktop database" grep -q "update-desktop-database $SB1/home/.local/share/applications" "$SB1/log/calls.log"
check "removed TerminalEmulator from helpers.rc" bash -c '! grep -q "^TerminalEmulator=" "$1"' _ "$SB1/home/.config/xfce4/helpers.rc"
check "preserved WebBrowser in helpers.rc" grep -qE '^WebBrowser=google-chrome$' "$SB1/home/.config/xfce4/helpers.rc"
check "reverted xterm-ghostty in bashrc" bash -c '! grep -q "xterm-ghostty" "$1"' _ "$SB1/home/.bashrc"
check "kept original bashrc color_prompt rule" grep -qE 'xterm-color\|\*-256color\)' "$SB1/home/.bashrc"

echo "# Step 3: Idempotency on second run"
OUT2="$(run_uninstall "$SB1" 2>&1)"; RC2=$?
check "second uninstall run exits 0" test "$RC2" -eq 0

echo "# Step 4: Restores backup config if one existed"
SB_BAK="$FAKE_DIR/backup"
setup_installed_sandbox "$SB_BAK"
echo "# user original config" > "$SB_BAK/home/.config/ghostty/config.bak.20261224120000"
OUT3="$(run_uninstall "$SB_BAK" 2>&1)"; RC3=$?
check "uninstall with backup exits 0" test "$RC3" -eq 0
check "restored ghostty config from backup" grep -q "# user original config" "$SB_BAK/home/.config/ghostty/config"

echo "# Step 5: Simulated sudo targets SUDO_USER home"
SB_SUDO="$FAKE_DIR/sudo_user"
setup_installed_sandbox "$SB_SUDO"
cat <<EOF > "$SB_SUDO/bin/id"
#!/bin/bash
if [ "\$1" = "-u" ]; then echo 0; else /usr/bin/id "\$@"; fi
EOF
chmod +x "$SB_SUDO/bin/id"
cat <<EOF > "$SB_SUDO/bin/getent"
#!/bin/bash
if [ "\$1" = "passwd" ] && [ "\$2" = "fakeuser" ]; then
    echo "fakeuser:x:1000:1000::${SB_SUDO}/home:/bin/bash"
    exit 0
fi
/usr/bin/getent "\$@"
EOF
chmod +x "$SB_SUDO/bin/getent"
cat <<EOF > "$SB_SUDO/bin/su"
#!/bin/bash
while [ \$# -gt 0 ]; do
    if [ "\$1" = "-c" ]; then shift; bash -c "\$1"; exit \$?; fi
    shift
done
exit 0
EOF
chmod +x "$SB_SUDO/bin/su"

OUT_SUDO="$(env HOME="/root" XDG_CONFIG_HOME="/root/.config" XDG_DATA_HOME="/root/.local/share" SUDO_USER="fakeuser" \
    XDG_CURRENT_DESKTOP="XFCE" DISPLAY=":0.0" PATH="$SB_SUDO/bin:$SYSBIN" \
    bash "$UNINSTALL" -y 2>&1)"; RC_SUDO=$?
check "sudo uninstall exits 0" test "$RC_SUDO" -eq 0
check "sudo uninstall removed SUDO_USER ghostty config" test ! -e "$SB_SUDO/home/.config/ghostty/config"
check "sudo uninstall removed SUDO_USER picom.conf" test ! -e "$SB_SUDO/home/.config/picom/picom.conf"

echo
echo "passed: $PASS  failed: $FAIL"
[ "$FAIL" -eq 0 ]
