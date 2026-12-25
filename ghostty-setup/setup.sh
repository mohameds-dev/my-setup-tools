#!/bin/bash
# End-to-end Ghostty + XFCE frosted-blur & context-menu setup script.
#
# Can be run either directly (`./setup.sh`) or with sudo (`sudo ./setup.sh`).
# When run with sudo, packages install directly as root while user configs,
# XFCE settings, and picom are applied for $SUDO_USER (not /root).
set -euo pipefail

DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
# shellcheck source=_common.sh
source "$DIR/_common.sh"

GHOSTTY_INSTALLER="${GHOSTTY_INSTALLER:-$DIR/../tools-setup/install-ghostty.sh}"
resolve_target_env

install_file_with_backup() {
    local src="$1"
    local dst="$2"
    local label="$3"

    mkdir -p "$(dirname "$dst")"
    if [ -f "$dst" ] && cmp -s "$src" "$dst"; then
        echo "$label already up to date at $dst."
        return 0
    fi
    if [ -f "$dst" ]; then
        local backup
        backup="${dst}.bak.$(date +%Y%m%d%H%M%S)"
        cp "$dst" "$backup"
        echo "Backed up existing $label to $backup."
    fi
    cp "$src" "$dst"
    echo "Wrote $label to $dst."
}

set_xfce_default_terminal() {
    local helpers="$TARGET_CONFIG_HOME/xfce4/helpers.rc"
    mkdir -p "$(dirname "$helpers")"
    if [ -f "$helpers" ] && grep -q '^TerminalEmulator=' "$helpers"; then
        if grep -q '^TerminalEmulator=ghostty$' "$helpers"; then
            echo "XFCE default terminal already set to ghostty in $helpers."
            return 0
        fi
        sed -i 's/^TerminalEmulator=.*/TerminalEmulator=ghostty/' "$helpers"
    else
        echo "TerminalEmulator=ghostty" >> "$helpers"
    fi
    echo "Set XFCE default terminal to ghostty in $helpers."
}

enable_bashrc_color_prompt() {
    local bashrc="$TARGET_HOME/.bashrc"
    [ -f "$bashrc" ] || return 0
    if grep -q 'xterm-color|\*-256color|xterm-ghostty)' "$bashrc"; then
        echo "Color prompt for xterm-ghostty already enabled in $bashrc."
        return 0
    fi
    if grep -q 'xterm-color|\*-256color)' "$bashrc"; then
        sed -i 's/xterm-color|\*-256color)/xterm-color|*-256color|xterm-ghostty)/' "$bashrc"
        echo "Enabled bash color prompt for xterm-ghostty in $bashrc."
    fi
}

write_xfce_terminal_helper() {
    write_if_changed "$TARGET_DATA_HOME/xfce4/helpers/ghostty.desktop" "XFCE Ghostty helper" <<'EOF'
[Desktop Entry]
Version=1.0
Icon=com.mitchellh.ghostty
Type=X-XFCE-Helper
Name=Ghostty
StartupNotify=true
X-XFCE-Binaries=ghostty;
X-XFCE-Category=TerminalEmulator
X-XFCE-Commands=%B --working-directory=inherit;
X-XFCE-CommandsWithParameter=%B -e %s;
EOF
}

write_open_with_desktop_override() {
    local app_dir="$TARGET_DATA_HOME/applications"
    write_if_changed "$app_dir/com.mitchellh.ghostty.desktop" "Ghostty Open With desktop entry" <<'EOF'
[Desktop Entry]
Version=1.0
Name=Ghostty
Type=Application
Comment=A terminal emulator
TryExec=/usr/bin/ghostty
Exec=/usr/bin/ghostty --working-directory=%f
Icon=com.mitchellh.ghostty
Categories=System;TerminalEmulator;
Keywords=terminal;tty;pty;
MimeType=inode/directory;
StartupNotify=true
StartupWMClass=com.mitchellh.ghostty
Terminal=false
DBusActivatable=false
EOF
    if command -v update-desktop-database >/dev/null 2>&1; then
        update-desktop-database "$app_dir" 2>/dev/null || true
    fi
}

write_picom_autostart() {
    write_if_changed "$TARGET_CONFIG_HOME/autostart/picom.desktop" "picom autostart entry" <<'EOF'
[Desktop Entry]
Encoding=UTF-8
Version=0.9.4
Type=Application
Name=picom
Comment=Autostart picom compositor for terminal blur
Exec=picom
OnlyShowIn=XFCE;
RunHook=0
StartupNotify=false
Terminal=false
Hidden=false
EOF
}

install_blur_clip() {
    local bin_dir="$TARGET_HOME/.local/bin"
    local bin_path="$bin_dir/ghostty-blur-clip"
    local autostart_path="$TARGET_CONFIG_HOME/autostart/ghostty-blur-clip.desktop"

    mkdir -p "$bin_dir"
    if [ ! -f "$bin_path" ] || ! cmp -s "$DIR/ghostty-blur-clip.py" "$bin_path"; then
        cp "$DIR/ghostty-blur-clip.py" "$bin_path"
        chmod +x "$bin_path"
        echo "Installed ghostty-blur-clip to $bin_path."
    else
        chmod +x "$bin_path"
        echo "ghostty-blur-clip already up to date at $bin_path."
    fi

    write_if_changed "$autostart_path" "ghostty-blur-clip autostart entry" <<EOF
[Desktop Entry]
Encoding=UTF-8
Version=0.9.4
Type=Application
Name=Ghostty Blur Clip
Comment=Clips X11 ShapeBounding to Ghostty inner bounds so picom blur has no outer margin
Exec=$bin_path
OnlyShowIn=XFCE;
RunHook=0
StartupNotify=false
Terminal=false
Hidden=false
EOF
}

# --- 1. Install Ghostty + JetBrains Mono ------------------------------------
if [ ! -f "$GHOSTTY_INSTALLER" ]; then
    echo "Missing Ghostty installer at $GHOSTTY_INSTALLER." >&2
    exit 1
fi
HOME="$TARGET_HOME" XDG_CONFIG_HOME="$TARGET_CONFIG_HOME" GHOSTTY_CONFIG_SOURCE="$DIR/ghostty.config" bash "$GHOSTTY_INSTALLER"

# --- 2. Install curated Ghostty config & Open With desktop entry ------------
install_file_with_backup \
    "$DIR/ghostty.config" \
    "$TARGET_CONFIG_HOME/ghostty/config" \
    "Ghostty config"

install_file_with_backup \
    "$DIR/gtk.css" \
    "$TARGET_CONFIG_HOME/ghostty/gtk.css" \
    "Ghostty GTK CSS"

write_open_with_desktop_override
enable_bashrc_color_prompt

# --- 3. XFCE frosted blur (picom) & Open in Terminal integration ------------
if is_xfce_session; then
    if ! command -v picom >/dev/null 2>&1; then
        echo "Installing picom..."
        run_sudo apt-get update -qq
        run_sudo apt-get install -y picom
    else
        echo "picom is already installed."
    fi

    if command -v xfconf-query >/dev/null 2>&1; then
        xfconf_set "xfwm4" "/general/use_compositing" "bool" "false"
        xfconf_set "xfwm4" "/general/placement_mode" "string" "center"
        xfconf_set "xfwm4" "/general/placement_ratio" "int" "100"
        echo "Disabled xfwm4 compositing and set centered window placement."
    fi

    install_file_with_backup \
        "$DIR/picom.conf" \
        "$TARGET_CONFIG_HOME/picom/picom.conf" \
        "picom config"

    write_picom_autostart
    install_blur_clip
    write_xfce_terminal_helper
    set_xfce_default_terminal

    if [ -n "${DISPLAY:-}" ]; then
        fix_pid_file="$TARGET_CONFIG_HOME/ghostty/xfwm4-fix.pid"
        if [ -f "$fix_pid_file" ]; then
            run_as_user "kill \"\$(cat $(printf '%q' "$fix_pid_file"))\" 2>/dev/null || true"
            rm -f "$fix_pid_file"
        fi
        rm -f "$TARGET_CONFIG_HOME/autostart/ghostty-xfwm4-fix.desktop" "$TARGET_HOME/.local/bin/ghostty-xfwm4-fix"
        run_as_user "pkill -x picom 2>/dev/null || true; i=0; while pgrep -x picom >/dev/null 2>&1 && [ \$i -lt 20 ]; do sleep 0.1; i=\$((i + 1)); done; picom -b --config $(printf '%q' "$TARGET_CONFIG_HOME/picom/picom.conf")"
        echo "Started picom in the background."
        clip_pid_file="$TARGET_CONFIG_HOME/ghostty/blur-clip.pid"
        run_as_user "if [ -f $(printf '%q' "$clip_pid_file") ]; then kill \"\$(cat $(printf '%q' "$clip_pid_file"))\" 2>/dev/null || true; rm -f $(printf '%q' "$clip_pid_file"); fi; setsid -f $(printf '%q' "$TARGET_HOME/.local/bin/ghostty-blur-clip") >/dev/null 2>&1 < /dev/null"
        echo "Started ghostty-blur-clip in the background."
    else
        echo "No DISPLAY detected -- skipped starting picom and ghostty-blur-clip now (will start on next login)."
    fi

    fix_ownership \
        "$TARGET_CONFIG_HOME/ghostty" \
        "$TARGET_CONFIG_HOME/picom" \
        "$TARGET_CONFIG_HOME/autostart" \
        "$TARGET_CONFIG_HOME/xfce4" \
        "$TARGET_HOME/.local/bin" \
        "$TARGET_DATA_HOME/xfce4" \
        "$TARGET_DATA_HOME/applications" \
        "$TARGET_HOME/.bashrc"
else
    echo "Non-XFCE desktop (${XDG_CURRENT_DESKTOP:-unknown}) -- skipping xfwm4/picom setup."
    fix_ownership "$TARGET_CONFIG_HOME/ghostty" "$TARGET_DATA_HOME/applications" "$TARGET_HOME/.bashrc"
fi

# --- 4. Validate Ghostty config ---------------------------------------------
if command -v ghostty >/dev/null 2>&1; then
    run_as_user "ghostty +validate-config"
    echo "Validated Ghostty config."
fi

echo "Ghostty setup complete."
