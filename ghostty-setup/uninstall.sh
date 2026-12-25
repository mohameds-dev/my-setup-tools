#!/bin/bash
# Clean uninstaller for ghostty-setup.
# Undoes every package, config, XFCE compositor/helper setting, autostart
# entry, and desktop integration added by ./setup.sh.
set -euo pipefail

DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
# shellcheck source=_common.sh
source "$DIR/_common.sh"

AUTO_CONFIRM=false
while [ $# -gt 0 ]; do
    case "$1" in
        -y|--yes)
            AUTO_CONFIRM=true
            shift
            ;;
        -h|--help)
            echo "Usage: $0 [-y|--yes]"
            echo "Removes Ghostty, picom, fonts-jetbrains-mono, configs, autostart, and XFCE/desktop integrations."
            exit 0
            ;;
        *)
            echo "Unknown option: $1" >&2
            exit 1
            ;;
    esac
done

resolve_target_env

if [ "$AUTO_CONFIRM" = false ]; then
    echo "This will remove Ghostty, picom, fonts-jetbrains-mono, their configs under $TARGET_HOME, and restore xfwm4 compositing."
    read -r -p "Proceed with uninstall? [y/N] " response
    case "$response" in
        [yY][eE][sS]|[yY]) ;;
        *) echo "Aborted."; exit 0 ;;
    esac
fi

restore_or_remove_config() {
    local cfg="$1"
    local label="$2"
    local parent
    parent="$(dirname "$cfg")"

    if [ -f "$cfg" ]; then
        rm -f "$cfg"
        echo "Removed $label at $cfg."
    fi

    local latest_bak=""
    latest_bak="$(find "$parent" -maxdepth 1 -name "$(basename "$cfg").bak.*" 2>/dev/null | sort | tail -n 1 || true)"
    if [ -n "$latest_bak" ] && [ -f "$latest_bak" ]; then
        mv "$latest_bak" "$cfg"
        echo "Restored $label backup from $latest_bak."
    elif [ -d "$parent" ]; then
        rmdir "$parent" 2>/dev/null || true
    fi
}

unset_xfce_default_terminal() {
    local helpers="$TARGET_CONFIG_HOME/xfce4/helpers.rc"
    if [ -f "$helpers" ] && grep -qE '^TerminalEmulator=(ghostty|debian-x-terminal-emulator)$' "$helpers"; then
        sed -i '/^TerminalEmulator=\(ghostty\|debian-x-terminal-emulator\)$/d' "$helpers"
        echo "Removed Ghostty TerminalEmulator setting from $helpers."
    fi
}

# --- 1. Stop picom & blur-clip, re-enable xfwm4 built-in compositing --------
if command -v pkill >/dev/null 2>&1; then
    run_as_user "pkill -x picom 2>/dev/null || true"
fi
CLIP_PID_FILE="$TARGET_CONFIG_HOME/ghostty/blur-clip.pid"
if [ -f "$CLIP_PID_FILE" ]; then
    run_as_user "kill \"\$(cat $(printf '%q' "$CLIP_PID_FILE"))\" 2>/dev/null || true"
    rm -f "$CLIP_PID_FILE"
    echo "Stopped ghostty-blur-clip watcher."
fi

if is_xfce_session && command -v xfconf-query >/dev/null 2>&1; then
    xfconf_set "xfwm4" "/general/use_compositing" "bool" "true"
    xfconf_set "xfwm4" "/general/placement_ratio" "int" "20"
    echo "Re-enabled xfwm4 built-in compositing and restored default placement_ratio (20)."
fi

# --- 2. Remove user configs, autostart, XFCE helper, Open With desktop ------
restore_or_remove_config "$TARGET_CONFIG_HOME/ghostty/gtk.css" "Ghostty GTK CSS"
restore_or_remove_config "$TARGET_CONFIG_HOME/ghostty/config" "Ghostty config"
restore_or_remove_config "$TARGET_CONFIG_HOME/picom/picom.conf" "picom config"

for f in \
    "$TARGET_CONFIG_HOME/autostart/picom.desktop" \
    "$TARGET_CONFIG_HOME/autostart/picom-1.desktop" \
    "$TARGET_CONFIG_HOME/autostart/ghostty-blur-clip.desktop" \
    "$TARGET_HOME/.local/bin/ghostty-blur-clip"; do
    if [ -f "$f" ]; then
        rm -f "$f"
        echo "Removed $f."
    fi
done

HELPER_DESKTOP="$TARGET_DATA_HOME/xfce4/helpers/ghostty.desktop"
if [ -f "$HELPER_DESKTOP" ]; then
    rm -f "$HELPER_DESKTOP"
    echo "Removed XFCE helper $HELPER_DESKTOP."
    rmdir "$TARGET_DATA_HOME/xfce4/helpers" 2>/dev/null || true
    rmdir "$TARGET_DATA_HOME/xfce4" 2>/dev/null || true
fi

unset_xfce_default_terminal

BASHRC="$TARGET_HOME/.bashrc"
if [ -f "$BASHRC" ] && grep -q 'xterm-color|\*-256color|xterm-ghostty)' "$BASHRC"; then
    sed -i 's/xterm-color|\*-256color|xterm-ghostty)/xterm-color|*-256color)/' "$BASHRC"
    echo "Reverted xterm-ghostty color prompt entry in $BASHRC."
fi

APP_DESKTOP="$TARGET_DATA_HOME/applications/com.mitchellh.ghostty.desktop"
if [ -f "$APP_DESKTOP" ]; then
    rm -f "$APP_DESKTOP"
    echo "Removed desktop override $APP_DESKTOP."
    if command -v update-desktop-database >/dev/null 2>&1; then
        update-desktop-database "$TARGET_DATA_HOME/applications" 2>/dev/null || true
    fi
fi

# --- 3. Remove installed apt packages ---------------------------------------
REMOVE_PKGS=()
for pkg in ghostty picom fonts-jetbrains-mono; do
    if dpkg -s "$pkg" >/dev/null 2>&1; then
        REMOVE_PKGS+=("$pkg")
    fi
done

if [ "${#REMOVE_PKGS[@]}" -gt 0 ]; then
    echo "Removing packages: ${REMOVE_PKGS[*]}..."
    run_sudo apt-get remove -y "${REMOVE_PKGS[@]}"
else
    echo "Packages (ghostty, picom, fonts-jetbrains-mono) are already removed."
fi

echo "Ghostty uninstall complete."
