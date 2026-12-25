#!/bin/bash
# Installs Ghostty terminal emulator via the community ghostty-ubuntu .deb
# releases (recommended by Ghostty for Ubuntu/Debian/Linux Mint), installs
# JetBrains Mono font if missing, and writes ~/.config/ghostty/config if one
# does not already exist.
#
# Set GHOSTTY_DEB=/path/to/ghostty.deb to install from a local .deb instead
# of downloading from GitHub Releases.
set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
DEFAULT_CONFIG="${GHOSTTY_CONFIG_SOURCE:-$SCRIPT_DIR/ghostty.config}"
CONFIG_DIR="${XDG_CONFIG_HOME:-$HOME/.config}/ghostty"
CONFIG_FILE="$CONFIG_DIR/config"
OS_RELEASE_FILE="${GHOSTTY_OS_RELEASE:-/etc/os-release}"
GITHUB_API="https://api.github.com/repos/mkasberg/ghostty-ubuntu/releases"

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

has_jetbrains_mono() {
    command -v fc-list >/dev/null 2>&1 \
        && fc-list : family 2>/dev/null | grep -i '^JetBrains Mono$' >/dev/null
}

resolve_ghostty_suffix() {
    if [ ! -f "$OS_RELEASE_FILE" ]; then
        echo "Cannot read OS release info at $OS_RELEASE_FILE." >&2
        return 1
    fi

    local ID="" VERSION_ID="" VERSION="" UBUNTU_CODENAME=""
    local UBUNTU_VERSION_ID="" DEBIAN_CODENAME="" VERSION_CODENAME=""
    # shellcheck disable=SC1090
    source "$OS_RELEASE_FILE"

    local arch
    arch="$(dpkg --print-architecture)"
    case "$arch" in
        amd64|arm64) ;;
        *)
            echo "Unsupported CPU architecture for Ghostty .deb: $arch" >&2
            return 1
            ;;
    esac

    case "${ID:-}" in
        ubuntu|pop|tuxedo|neon)
            if [[ "${VERSION_ID:-}" =~ ^(26\.10|26\.04|24\.04)$ ]]; then
                echo "${arch}_${VERSION_ID}"
                return 0
            fi
            ;;
        elementary)
            if [[ "${UBUNTU_VERSION_ID:-}" =~ ^(26\.10|26\.04|24\.04)$ ]]; then
                echo "${arch}_${UBUNTU_VERSION_ID}"
                return 0
            fi
            ;;
        debian|goldendoglinux)
            if [[ "${VERSION_CODENAME:-}" =~ ^(trixie|forky)$ ]]; then
                echo "${arch}_${VERSION_CODENAME}"
                return 0
            fi
            ;;
        linuxmint|zorin)
            if [[ "${DEBIAN_CODENAME:-}" =~ ^(trixie|forky)$ ]]; then
                echo "${arch}_${DEBIAN_CODENAME}"
                return 0
            fi
            case "${UBUNTU_CODENAME:-}" in
                noble)    echo "${arch}_24.04"; return 0 ;;
                resolute) echo "${arch}_26.04"; return 0 ;;
                stonking) echo "${arch}_26.10"; return 0 ;;
            esac
            ;;
        *)
            if [[ "${UBUNTU_VERSION_ID:-}" =~ ^(26\.10|26\.04|24\.04)$ ]]; then
                echo "${arch}_${UBUNTU_VERSION_ID}"
                return 0
            fi
            ;;
    esac

    echo "This installer is not compatible with ${ID:-unknown} ${VERSION_ID:-${VERSION:-}}." >&2
    return 1
}

fetch_url() {
    local url="$1"
    if command -v curl >/dev/null 2>&1; then
        curl -fsSL "$url"
    elif command -v wget >/dev/null 2>&1; then
        wget -q -O - "$url"
    else
        echo "Neither curl nor wget is available." >&2
        return 1
    fi
}

download_file() {
    local url="$1"
    local dest="$2"
    if command -v curl >/dev/null 2>&1; then
        curl -fsSL -o "$dest" "$url"
    elif command -v wget >/dev/null 2>&1; then
        wget -q -O "$dest" "$url"
    else
        echo "Neither curl nor wget is available." >&2
        return 1
    fi
}

resolve_ghostty_deb_url() {
    local suffix="$1"
    local api_url="$GITHUB_API/latest"
    local pattern="https://github\.com/mkasberg/ghostty-ubuntu/releases/download/[^[:space:]\"/]+/ghostty_[^[:space:]\"/_]+_${suffix}\.deb"

    if [[ "$suffix" == *_24.04 ]]; then
        # Ubuntu 24.04 (Noble) is incompatible with Ghostty 1.4+; use 1.3.1.
        api_url="$GITHUB_API?per_page=100"
        pattern="https://github\.com/mkasberg/ghostty-ubuntu/releases/download/1\.3\.1[^[:space:]\"/]*/ghostty_[^[:space:]\"/_]+_${suffix}\.deb"
    fi

    local url
    url="$(fetch_url "$api_url" | grep -oE "$pattern" | head -n 1 || true)"
    if [ -z "$url" ]; then
        echo "Failed to resolve Ghostty .deb URL for target '$suffix' from $api_url." >&2
        return 1
    fi
    echo "$url"
}

install_ghostty_config() {
    if [ -f "$CONFIG_FILE" ]; then
        echo "Existing Ghostty config preserved at $CONFIG_FILE."
        return 0
    fi
    mkdir -p "$CONFIG_DIR"
    cp "$DEFAULT_CONFIG" "$CONFIG_FILE"
    echo "Wrote Ghostty config to $CONFIG_FILE."
}

GHOSTTY_INSTALLED=false
if command -v ghostty >/dev/null 2>&1; then
    GHOSTTY_INSTALLED=true
fi

FONT_INSTALLED=false
if has_jetbrains_mono; then
    FONT_INSTALLED=true
fi

CONFIG_PRESENT=false
if [ -f "$CONFIG_FILE" ]; then
    CONFIG_PRESENT=true
fi

if [ "$GHOSTTY_INSTALLED" = true ] && [ "$FONT_INSTALLED" = true ] && [ "$CONFIG_PRESENT" = true ]; then
    echo "Ghostty is already installed ($(ghostty --version 2>/dev/null | sed -n '1p' || echo 'ghostty')) and configured at $CONFIG_FILE."
    exit 0
fi

TMP_DEB=""
cleanup() {
    if [ -n "$TMP_DEB" ]; then
        rm -f "$TMP_DEB"
    fi
}
trap cleanup EXIT

APT_UPDATED=false
ensure_apt_updated() {
    if [ "$APT_UPDATED" = false ]; then
        run_sudo apt-get update -qq
        APT_UPDATED=true
    fi
}

if [ "$GHOSTTY_INSTALLED" = false ]; then
    DEB_PATH="${GHOSTTY_DEB:-}"
    if [ -z "$DEB_PATH" ]; then
        SUFFIX="$(resolve_ghostty_suffix)"
        DEB_URL="$(resolve_ghostty_deb_url "$SUFFIX")"
        TMP_DEB="$(mktemp --suffix=.deb)"
        echo "Downloading Ghostty ($SUFFIX) from $DEB_URL..."
        download_file "$DEB_URL" "$TMP_DEB"
        DEB_PATH="$TMP_DEB"
    elif [ ! -f "$DEB_PATH" ]; then
        echo "GHOSTTY_DEB file not found: $DEB_PATH" >&2
        exit 1
    fi

    echo "Installing Ghostty via apt-get..."
    ensure_apt_updated
    run_sudo apt-get install -y "$DEB_PATH"
fi

if [ "$FONT_INSTALLED" = false ]; then
    echo "Installing JetBrains Mono font (fonts-jetbrains-mono)..."
    ensure_apt_updated
    run_sudo apt-get install -y fonts-jetbrains-mono
fi

install_ghostty_config
echo "Ghostty setup complete ($(ghostty --version 2>/dev/null | sed -n '1p' || echo 'ghostty'))."
