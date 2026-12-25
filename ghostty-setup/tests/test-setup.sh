#!/bin/bash
# End-to-end sandboxed test for ../setup.sh.
#
# Validates:
#   1. Script existence and executability.
#   2. Full XFCE setup: invokes install-ghostty.sh, installs picom if missing,
#      writes ghostty/config, picom/picom.conf, autostart/picom.desktop,
#      disables xfwm4 compositing, sets TerminalEmulator in helpers.rc, and
#      launches picom -b.
#   3. Backup of differing pre-existing configs before updating.
#   4. Idempotency: second run leaves no duplicate entries or spurious backups.
#   5. Running under simulated sudo (SUDO_USER set) writes to the user's HOME,
#      not /root.
#   6. Non-XFCE session skips picom/xfconf/helpers cleanly.
set -uo pipefail

DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
SETUP="$DIR/setup.sh"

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

echo "# Step 1: Checking setup script existence"
check "setup.sh exists" test -f "$SETUP"
check "setup.sh is executable" test -x "$SETUP"

if [ ! -f "$SETUP" ]; then
    echo
    echo "Setup script $SETUP does not exist."
    echo "passed: $PASS  failed: $((FAIL + 1))"
    exit 1
fi

FAKE_DIR="$(mktemp -d)"
trap 'rm -rf "$FAKE_DIR"' EXIT

SYSBIN="$FAKE_DIR/sysbin"
mkdir -p "$SYSBIN"
for cmd in bash sh env dirname basename mktemp cat cp mkdir rm mv cmp diff grep sed head sort touch chmod id cut getent date tr find sleep wc; do
    if bin_path="$(command -v "$cmd" 2>/dev/null)"; then
        ln -sf "$bin_path" "$SYSBIN/$cmd"
    fi
done

setup_sandbox() {
    local sandbox="$1"
    local has_picom="${2:-no}"

    rm -rf "$sandbox"
    mkdir -p "$sandbox/home/.config/xfce4" "$sandbox/bin" "$sandbox/log"
    echo "WebBrowser=google-chrome" > "$sandbox/home/.config/xfce4/helpers.rc"
    cat <<'BASHRC' > "$sandbox/home/.bashrc"
case "$TERM" in
    xterm-color|*-256color) color_prompt=yes;;
esac
BASHRC

    cat <<EOF > "$sandbox/bin/ghostty"
#!/bin/bash
if [ "\$1" = "+validate-config" ]; then
    exit 0
fi
if [ "\$1" = "--version" ]; then
    echo "Ghostty 1.3.1"
    exit 0
fi
exit 0
EOF
    chmod +x "$sandbox/bin/ghostty"

    cat <<EOF > "$sandbox/bin/mock-install-ghostty.sh"
#!/bin/bash
echo "install-ghostty invoked HOME=\$HOME" >> "$sandbox/log/calls.log"
cfg="\${XDG_CONFIG_HOME:-\$HOME/.config}/ghostty/config"
mkdir -p "\$(dirname "\$cfg")"
if [ ! -f "\$cfg" ]; then
    echo "theme = Catppuccin Mocha" > "\$cfg"
fi
EOF
    chmod +x "$sandbox/bin/mock-install-ghostty.sh"

    cat <<EOF > "$sandbox/bin/apt-get"
#!/bin/bash
echo "apt-get \$*" >> "$sandbox/log/calls.log"
for arg in "\$@"; do
    if [ "\$arg" = "picom" ]; then
        cat <<'PICOM' > "$sandbox/bin/picom"
#!/bin/bash
echo "picom \$*" >> "$sandbox/log/calls.log"
exit 0
PICOM
        chmod +x "$sandbox/bin/picom"
    fi
done
exit 0
EOF
    chmod +x "$sandbox/bin/apt-get"

    if [ "$has_picom" = "yes" ]; then
        cat <<EOF > "$sandbox/bin/picom"
#!/bin/bash
echo "picom \$*" >> "$sandbox/log/calls.log"
exit 0
EOF
        chmod +x "$sandbox/bin/picom"
    fi

    cat <<'EOF' > "$sandbox/bin/sudo"
#!/bin/bash
if [ "$1" = "-v" ] || [ "$1" = "-n" ]; then
    exit 0
fi
if [ "$1" = "-A" ]; then
    shift
fi
"$@"
EOF
    chmod +x "$sandbox/bin/sudo"

    cat <<EOF > "$sandbox/bin/pkill"
#!/bin/bash
echo "pkill \$*" >> "$sandbox/log/calls.log"
exit 0
EOF
    chmod +x "$sandbox/bin/pkill"

    cat <<EOF > "$sandbox/bin/pgrep"
#!/bin/bash
exit 1
EOF
    chmod +x "$sandbox/bin/pgrep"

    cat <<EOF > "$sandbox/bin/setsid"
#!/bin/bash
echo "setsid \$*" >> "$sandbox/log/calls.log"
exit 0
EOF
    chmod +x "$sandbox/bin/setsid"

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

run_setup() {
    local sandbox="$1"
    shift
    env \
        HOME="$sandbox/home" \
        XDG_CONFIG_HOME="$sandbox/home/.config" \
        XDG_DATA_HOME="$sandbox/home/.local/share" \
        XDG_CURRENT_DESKTOP="XFCE" \
        DISPLAY=":0.0" \
        PATH="$sandbox/bin:$SYSBIN" \
        GHOSTTY_INSTALLER="$sandbox/bin/mock-install-ghostty.sh" \
        "$@" \
        bash "$SETUP"
}

echo "# Step 2: Fresh XFCE install"
SB1="$FAKE_DIR/xfce"
setup_sandbox "$SB1" "no"
OUT1="$(run_setup "$SB1" 2>&1)"; RC1=$?
echo "$OUT1" | sed 's/^/    | /'
check "setup exits 0" test "$RC1" -eq 0
check "invoked install-ghostty.sh" grep -q "install-ghostty invoked" "$SB1/log/calls.log"
check "installed picom via apt-get" grep -q "apt-get install -y picom" "$SB1/log/calls.log"
check "disabled xfwm4 compositing" grep -q "xfconf-query -c xfwm4 -p /general/use_compositing" "$SB1/log/calls.log"
check "set xfwm4 placement_mode to center" grep -q "xfconf-query -c xfwm4 -p /general/placement_mode -s center" "$SB1/log/calls.log"
check "set xfwm4 placement_ratio to 100" grep -q "xfconf-query -c xfwm4 -p /general/placement_ratio -s 100" "$SB1/log/calls.log"
check "ghostty config matches repo ghostty.config" \
    cmp -s "$DIR/ghostty.config" "$SB1/home/.config/ghostty/config"
check "ghostty gtk.css matches repo gtk.css" \
    cmp -s "$DIR/gtk.css" "$SB1/home/.config/ghostty/gtk.css"
check "ghostty config uses window-decoration = auto" \
    grep -qE '^window-decoration = auto$' "$SB1/home/.config/ghostty/config"
check "ghostty config loads gtk.css" \
    grep -qE '^gtk-custom-css = gtk\.css$' "$SB1/home/.config/ghostty/config"
check "ghostty config sets frosted opacity (0.85)" \
    grep -qE '^background-opacity = 0\.85$' "$SB1/home/.config/ghostty/config"
check "picom config matches repo picom.conf" \
    cmp -s "$DIR/picom.conf" "$SB1/home/.config/picom/picom.conf"
check "picom config crops shadows per monitor (xinerama-shadow-crop)" \
    grep -qE '^xinerama-shadow-crop = true;$' "$SB1/home/.config/picom/picom.conf"
check "picom config restricts blur exclusively to Ghostty" \
    grep -qE '^\s*"class_g != '\''com\.mitchellh\.ghostty'\''"' "$SB1/home/.config/picom/picom.conf"
check "picom config excludes menus/popovers from blur" \
    bash -c 'grep -q "window_type != .normal." "$1" && grep -q "override_redirect" "$1"' _ "$SB1/home/.config/picom/picom.conf"
check "picom config halves fade duration (0.06 step)" \
    bash -c 'grep -qE "^fade-in-step = 0\.06;$" "$1" && grep -qE "^fade-out-step = 0\.06;$" "$1"' _ "$SB1/home/.config/picom/picom.conf"
check "installed ghostty-blur-clip helper" test -x "$SB1/home/.local/bin/ghostty-blur-clip"
CLIP_AUTO="$SB1/home/.config/autostart/ghostty-blur-clip.desktop"
check "created ghostty-blur-clip autostart entry" test -f "$CLIP_AUTO"
check "ghostty-blur-clip autostart points to user bin" \
    grep -qE "^Exec=$SB1/home/\.local/bin/ghostty-blur-clip$" "$CLIP_AUTO"

AUTO="$SB1/home/.config/autostart/picom.desktop"
check "autostart picom.desktop created" test -f "$AUTO"
check "autostart uses Exec=picom (no tilde or duplicate Exec=)" grep -qE '^Exec=picom$' "$AUTO"
check "autostart is enabled (Hidden=false)" grep -qE '^Hidden=false$' "$AUTO"
check "started picom daemon with config path" \
    grep -q "picom -b --config $SB1/home/.config/picom/picom.conf" "$SB1/log/calls.log"

HELPERS="$SB1/home/.config/xfce4/helpers.rc"
check "helpers.rc preserves WebBrowser=google-chrome" grep -qE '^WebBrowser=google-chrome$' "$HELPERS"
check "helpers.rc sets TerminalEmulator=ghostty" \
    grep -qE '^TerminalEmulator=ghostty$' "$HELPERS"

HELPER_DESKTOP="$SB1/home/.local/share/xfce4/helpers/ghostty.desktop"
check "XFCE helper ghostty.desktop created" test -f "$HELPER_DESKTOP"
check "XFCE helper sets X-XFCE-Category=TerminalEmulator" \
    grep -qE '^X-XFCE-Category=TerminalEmulator$' "$HELPER_DESKTOP"
check "XFCE helper sets X-XFCE-Binaries=ghostty;" \
    grep -qE '^X-XFCE-Binaries=ghostty;$' "$HELPER_DESKTOP"

APP_DESKTOP="$SB1/home/.local/share/applications/com.mitchellh.ghostty.desktop"
check "app desktop override created for Open With" test -f "$APP_DESKTOP"
check "app desktop includes MimeType=inode/directory;" \
    grep -qE '^MimeType=.*inode/directory' "$APP_DESKTOP"
check "app desktop disables DBusActivatable so %f is passed" \
    grep -qE '^DBusActivatable=false$' "$APP_DESKTOP"
check "update-desktop-database was called" \
    grep -q "update-desktop-database $SB1/home/.local/share/applications" "$SB1/log/calls.log"
check "bashrc enables color_prompt for xterm-ghostty" \
    grep -qE 'xterm-color\|\*-256color\|xterm-ghostty\)' "$SB1/home/.bashrc"

echo "# Step 3: Backup of differing config + idempotency"
# Step 2 backed up mock-install-ghostty's default config; clean those backups and re-run.
rm -f "$SB1/home/.config/ghostty/"*.bak.*
OUT2="$(run_setup "$SB1" 2>&1)"; RC2=$?
echo "$OUT2" | sed 's/^/    | /'
check "second run exits 0" test "$RC2" -eq 0
check "second run creates no backup when configs already match" \
    test -z "$(find "$SB1/home/.config/ghostty" -name '*.bak.*' 2>/dev/null)"
check "helpers.rc has exactly one TerminalEmulator line" \
    test "$(grep -c '^TerminalEmulator=' "$HELPERS")" -eq 1
check "bashrc does not duplicate xterm-ghostty on re-run" \
    test "$(grep -o 'xterm-ghostty' "$SB1/home/.bashrc" | wc -l)" -eq 1

echo "theme = old" > "$SB1/home/.config/ghostty/config"
OUT3="$(run_setup "$SB1" 2>&1)"; RC3=$?
check "third run after edit exits 0" test "$RC3" -eq 0
check "differing config was backed up before overwrite" \
    test -n "$(find "$SB1/home/.config/ghostty" -name 'config.bak.*' 2>/dev/null)"
check "updated config matches repo ghostty.config" \
    cmp -s "$DIR/ghostty.config" "$SB1/home/.config/ghostty/config"

echo "# Step 4: Simulated sudo invocation targets SUDO_USER home"
SB_SUDO="$FAKE_DIR/sudo_user"
setup_sandbox "$SB_SUDO" "yes"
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
cat <<EOF > "$SB_SUDO/bin/chown"
#!/bin/bash
echo "chown \$*" >> "$SB_SUDO/log/calls.log"
exit 0
EOF
chmod +x "$SB_SUDO/bin/chown"
cat <<EOF > "$SB_SUDO/bin/su"
#!/bin/bash
# Mock su -s /bin/bash fakeuser -c ... -> execute command directly in sandbox
while [ \$# -gt 0 ]; do
    if [ "\$1" = "-c" ]; then
        shift
        bash -c "\$1"
        exit \$?
    fi
    shift
done
exit 0
EOF
chmod +x "$SB_SUDO/bin/su"

OUT_SUDO="$(env HOME="/root" XDG_CONFIG_HOME="/root/.config" XDG_DATA_HOME="/root/.local/share" SUDO_USER="fakeuser" \
    XDG_CURRENT_DESKTOP="XFCE" DISPLAY=":0.0" PATH="$SB_SUDO/bin:$SYSBIN" \
    GHOSTTY_INSTALLER="$SB_SUDO/bin/mock-install-ghostty.sh" \
    bash "$SETUP" 2>&1)"; RC_SUDO=$?
echo "$OUT_SUDO" | sed 's/^/    | /'
check "sudo invocation exits 0" test "$RC_SUDO" -eq 0
check "sudo invocation wrote ghostty config to SUDO_USER home" \
    cmp -s "$DIR/ghostty.config" "$SB_SUDO/home/.config/ghostty/config"
check "sudo invocation wrote picom.conf to SUDO_USER home" \
    cmp -s "$DIR/picom.conf" "$SB_SUDO/home/.config/picom/picom.conf"
check "sudo invocation wrote XFCE helper to SUDO_USER home" \
    test -f "$SB_SUDO/home/.local/share/xfce4/helpers/ghostty.desktop"
check "sudo invocation wrote desktop override to SUDO_USER home" \
    test -f "$SB_SUDO/home/.local/share/applications/com.mitchellh.ghostty.desktop"
check "sudo invocation wrote ghostty-blur-clip to SUDO_USER home" \
    test -x "$SB_SUDO/home/.local/bin/ghostty-blur-clip"
check "sudo invocation fixed file ownership via chown" \
    grep -q "chown -R fakeuser:" "$SB_SUDO/log/calls.log"

echo "# Step 5: Non-XFCE desktop skips picom/xfconf cleanly"
SB_GNOME="$FAKE_DIR/gnome"
setup_sandbox "$SB_GNOME" "no"
OUT_GNOME="$(env HOME="$SB_GNOME/home" XDG_CONFIG_HOME="$SB_GNOME/home/.config" \
    XDG_CURRENT_DESKTOP="ubuntu:GNOME" DISPLAY=":0.0" PATH="$SB_GNOME/bin:$SYSBIN" \
    GHOSTTY_INSTALLER="$SB_GNOME/bin/mock-install-ghostty.sh" \
    bash "$SETUP" 2>&1)"; RC_GNOME=$?
check "non-XFCE exits 0" test "$RC_GNOME" -eq 0
check "non-XFCE skips picom install" bash -c '! grep -q "apt-get install -y picom" "$1"' _ "$SB_GNOME/log/calls.log"
check "non-XFCE still writes ghostty config" cmp -s "$DIR/ghostty.config" "$SB_GNOME/home/.config/ghostty/config"

echo
echo "passed: $PASS  failed: $FAIL"
[ "$FAIL" -eq 0 ]
