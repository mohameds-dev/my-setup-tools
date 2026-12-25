#!/bin/bash
# Shared target-user, privilege, and config helpers for setup.sh / uninstall.sh.

resolve_target_env() {
    if [ "$(id -u)" -eq 0 ] && [ -n "${SUDO_USER:-}" ] && [ "$SUDO_USER" != "root" ]; then
        TARGET_USER="$SUDO_USER"
        TARGET_HOME="$(getent passwd "$SUDO_USER" | cut -d: -f6)"
        TARGET_GROUP="$(id -gn "$SUDO_USER" 2>/dev/null || echo "$SUDO_USER")"
        TARGET_CONFIG_HOME="$TARGET_HOME/.config"
        TARGET_DATA_HOME="$TARGET_HOME/.local/share"
    else
        TARGET_USER="$(id -un)"
        TARGET_HOME="$HOME"
        TARGET_GROUP="$(id -gn)"
        TARGET_CONFIG_HOME="${XDG_CONFIG_HOME:-$HOME/.config}"
        TARGET_DATA_HOME="${XDG_DATA_HOME:-$HOME/.local/share}"
    fi
}

run_sudo() {
    if [ "$(id -u)" -eq 0 ]; then
        "$@"
    elif sudo -n true 2>/dev/null; then
        sudo "$@"
    elif [ -n "${DISPLAY:-}" ] && command -v zenity >/dev/null 2>&1; then
        local askpass
        askpass="$(mktemp)"
        cat <<'EOF' > "$askpass"
#!/bin/bash
zenity --password --title="Ghostty Setup: sudo password required" 2>/dev/null
EOF
        chmod +x "$askpass"
        SUDO_ASKPASS="$askpass" sudo -A "$@"
        local status=$?
        rm -f "$askpass"
        return $status
    else
        sudo "$@"
    fi
}

run_as_user() {
    local cmd="$1"
    if [ "$(id -u)" -eq 0 ] && [ -n "${SUDO_USER:-}" ] && [ "$SUDO_USER" != "root" ]; then
        su -s /bin/bash "$TARGET_USER" -c \
            "export HOME=$(printf '%q' "$TARGET_HOME") XDG_CONFIG_HOME=$(printf '%q' "$TARGET_CONFIG_HOME") XDG_DATA_HOME=$(printf '%q' "$TARGET_DATA_HOME") PATH=$(printf '%q' "$PATH") DISPLAY=$(printf '%q' "${DISPLAY:-}") DBUS_SESSION_BUS_ADDRESS=$(printf '%q' "${DBUS_SESSION_BUS_ADDRESS:-}"); $cmd"
    else
        bash -c "$cmd"
    fi
}

fix_ownership() {
    if [ "$(id -u)" -eq 0 ] && [ -n "${SUDO_USER:-}" ] && [ "$SUDO_USER" != "root" ]; then
        for path in "$@"; do
            [ -e "$path" ] && chown -R "$TARGET_USER:$TARGET_GROUP" "$path"
        done
    fi
}

write_if_changed() {
    local dst="$1"
    local label="$2"
    local tmp
    tmp="$(mktemp)"
    cat > "$tmp"
    mkdir -p "$(dirname "$dst")"
    if [ -f "$dst" ] && cmp -s "$tmp" "$dst"; then
        rm -f "$tmp"
        echo "$label already up to date at $dst."
        return 0
    fi
    mv "$tmp" "$dst"
    echo "Wrote $label to $dst."
}

is_xfce_session() {
    local desktop_upper
    desktop_upper="$(printf '%s' "${XDG_CURRENT_DESKTOP:-}" | tr '[:lower:]' '[:upper:]')"
    [[ "$desktop_upper" == *XFCE* ]] || [ "${GHOSTTY_FORCE_XFCE:-0}" = "1" ]
}

xfconf_set() {
    local channel="$1" prop="$2" type="$3" value="$4"
    run_as_user "xfconf-query -c $(printf '%q' "$channel") -p $(printf '%q' "$prop") -s $(printf '%q' "$value") 2>/dev/null || xfconf-query -c $(printf '%q' "$channel") -p $(printf '%q' "$prop") -n -t $(printf '%q' "$type") -s $(printf '%q' "$value")"
}
