#!/bin/bash
# End-to-end test for ../install-ghostty.sh.
#
# Validates:
#   1. Script existence and executability.
#   2. Distro/architecture resolution (e.g. Linux Mint noble -> 24.04 1.3.1 .deb,
#      Ubuntu 26.04 -> latest .deb) without executing remote shell scripts.
#   3. Installation of Ghostty .deb and JetBrains Mono font via apt-get.
#   4. Creation of ~/.config/ghostty/config with expected defaults.
#   5. Idempotency and preservation of existing user config on re-run.
#   6. Graceful failure on unsupported OS or architecture.
set -uo pipefail

DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
INSTALLER="$DIR/install-ghostty.sh"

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
trap 'rm -rf "$FAKE_DIR"' EXIT

# Build a clean PATH with standard utilities excluding `ghostty`, so tests
# behave identically whether or not Ghostty is already installed on the host.
SYSBIN="$FAKE_DIR/sysbin"
mkdir -p "$SYSBIN"
for cmd in bash sh env dirname basename mktemp cat cp mkdir rm mv grep sed head sort seq touch chmod id; do
    if bin_path="$(command -v "$cmd" 2>/dev/null)"; then
        ln -sf "$bin_path" "$SYSBIN/$cmd"
    fi
done

setup_sandbox() {
    local sandbox="$1"
    local os_id="${2:-linuxmint}"
    local version_id="${3:-22.3}"
    local ubuntu_codename="${4:-noble}"
    local arch="${5:-amd64}"

    rm -rf "$sandbox"
    mkdir -p "$sandbox/home" "$sandbox/config" "$sandbox/bin" "$sandbox/log"

    cat <<EOF > "$sandbox/os-release"
NAME="$os_id"
ID=$os_id
VERSION_ID="$version_id"
UBUNTU_CODENAME=$ubuntu_codename
EOF

    cat <<EOF > "$sandbox/bin/dpkg"
#!/bin/bash
if [ "\$1" = "--print-architecture" ]; then
    echo "$arch"
    exit 0
fi
/usr/bin/dpkg "\$@"
EOF
    chmod +x "$sandbox/bin/dpkg"

    cat <<EOF > "$sandbox/bin/fc-list"
#!/bin/bash
if [ -f "$sandbox/font-installed" ]; then
    echo "JetBrains Mono"
    for i in \$(seq 1 5000); do
        echo "DejaVu Sans \$i"
    done
fi
EOF
    chmod +x "$sandbox/bin/fc-list"

    cat <<EOF > "$sandbox/bin/apt-get"
#!/bin/bash
echo "apt-get \$*" >> "$sandbox/log/commands.log"
for arg in "\$@"; do
    case "\$arg" in
        *.deb)
            cat <<'GHOSTTY' > "$sandbox/bin/ghostty"
#!/bin/bash
if [ "\$1" = "--version" ]; then
    echo "Ghostty 1.3.1"
    exit 0
fi
if [ "\$1" = "+validate-config" ]; then
    exit 0
fi
exit 0
GHOSTTY
            chmod +x "$sandbox/bin/ghostty"
            ;;
        fonts-jetbrains-mono)
            touch "$sandbox/font-installed"
            ;;
    esac
done
exit 0
EOF
    chmod +x "$sandbox/bin/apt-get"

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

    cat <<EOF > "$sandbox/bin/curl"
#!/bin/bash
echo "curl \$*" >> "$sandbox/log/curl.log"
out=""
url=""
while [ \$# -gt 0 ]; do
    case "\$1" in
        -o|-O)
            if [ "\$1" = "-o" ]; then out="\$2"; shift; fi
            ;;
        http*)
            url="\$1"
            ;;
    esac
    shift
done
if [[ "\$url" == *"releases?per_page="* ]]; then
    cat <<'JSON'
[
  {
    "tag_name": "1.4.0-0-ppa2",
    "assets": [
      {"browser_download_url": "https://github.com/mkasberg/ghostty-ubuntu/releases/download/1.4.0-0-ppa2/ghostty_1.4.0-0.ppa2_amd64_26.04.deb"}
    ]
  },
  {
    "tag_name": "1.3.1-0-ppa2",
    "assets": [
      {"browser_download_url": "https://github.com/mkasberg/ghostty-ubuntu/releases/download/1.3.1-0-ppa2/ghostty_1.3.1-0.ppa2_amd64_24.04.deb"},
      {"browser_download_url": "https://github.com/mkasberg/ghostty-ubuntu/releases/download/1.3.1-0-ppa2/ghostty_1.3.1-0.ppa2_arm64_24.04.deb"}
    ]
  }
]
JSON
elif [[ "\$url" == *"releases/latest"* ]]; then
    cat <<'JSON'
{
  "tag_name": "1.4.0-0-ppa2",
  "assets": [
    {"browser_download_url": "https://github.com/mkasberg/ghostty-ubuntu/releases/download/1.4.0-0-ppa2/ghostty_1.4.0-0.ppa2_amd64_26.04.deb"},
    {"browser_download_url": "https://github.com/mkasberg/ghostty-ubuntu/releases/download/1.4.0-0-ppa2/ghostty_1.4.0-0.ppa2_arm64_26.04.deb"}
  ]
}
JSON
else
    echo "downloaded:\$url" > "$sandbox/log/downloaded_url"
    if [ -n "\$out" ]; then
        echo "fake-deb-content" > "\$out"
    else
        echo "fake-deb-content" > "\$(basename "\$url")"
    fi
fi
EOF
    chmod +x "$sandbox/bin/curl"

    cat <<EOF > "$sandbox/bin/wget"
#!/bin/bash
echo "wget \$*" >> "$sandbox/log/wget.log"
out=""
url="\${*: -1}"
while [ \$# -gt 0 ]; do
    if [ "\$1" = "-O" ]; then out="\$2"; shift; fi
    shift
done
echo "downloaded:\$url" > "$sandbox/log/downloaded_url"
if [ "\$out" = "-" ]; then
    echo "unexpected wget stdout call for \$url" >&2
    exit 1
elif [ -n "\$out" ]; then
    echo "fake-deb-content" > "\$out"
fi
EOF
    chmod +x "$sandbox/bin/wget"
}

run_in_sandbox() {
    local sandbox="$1"
    shift
    env \
        HOME="$sandbox/home" \
        XDG_CONFIG_HOME="$sandbox/config" \
        PATH="$sandbox/bin:$SYSBIN" \
        GHOSTTY_OS_RELEASE="$sandbox/os-release" \
        "$@" \
        bash "$INSTALLER"
}

echo "# Step 2: Fresh install on Linux Mint 22.3 (noble -> 24.04 1.3.1 .deb)"
SANDBOX_MINT="$FAKE_DIR/mint"
setup_sandbox "$SANDBOX_MINT" "linuxmint" "22.3" "noble" "amd64"
OUT1="$(run_in_sandbox "$SANDBOX_MINT" 2>&1)"; RC1=$?
echo "$OUT1" | sed 's/^/    | /'
check "installer exits 0" test "$RC1" -eq 0
check "selected 1.3.1 amd64_24.04 deb for Mint noble" \
    grep -q "ghostty_1.3.1-0.ppa2_amd64_24.04.deb" "$SANDBOX_MINT/log/downloaded_url"
check "installed ghostty binary is executable" test -x "$SANDBOX_MINT/bin/ghostty"
check "installed fonts-jetbrains-mono via apt-get" \
    grep -q "fonts-jetbrains-mono" "$SANDBOX_MINT/log/commands.log"

CFG="$SANDBOX_MINT/config/ghostty/config"
check "ghostty config created at XDG_CONFIG_HOME/ghostty/config" test -f "$CFG"
check "config sets font-family = JetBrains Mono" grep -qE '^font-family = JetBrains Mono$' "$CFG"
check "config sets font-size = 12" grep -qE '^font-size = 12$' "$CFG"
check "config sets window-padding-x = 10" grep -qE '^window-padding-x = 10$' "$CFG"
check "config sets window-padding-y = 10" grep -qE '^window-padding-y = 10$' "$CFG"
check "config sets background-opacity = 0.95" grep -qE '^background-opacity = 0\.95$' "$CFG"
check "config does not enable background-blur" bash -c '! grep -q "^background-blur" "$1"' _ "$CFG"
check "config sets keybind = ctrl+v=paste_from_clipboard" grep -qE '^keybind = ctrl\+v=paste_from_clipboard$' "$CFG"
check "config sets copy-on-select = clipboard" grep -qE '^copy-on-select = clipboard$' "$CFG"
check "config sets Catppuccin Mocha theme" grep -qE '^theme = Catppuccin Mocha$' "$CFG"

echo "# Step 3: Idempotency and user config preservation"
echo "# custom user setting" >> "$CFG"
OUT2="$(run_in_sandbox "$SANDBOX_MINT" 2>&1)"; RC2=$?
echo "$OUT2" | sed 's/^/    | /'
check "second run exits 0" test "$RC2" -eq 0
check "second run reports already installed" \
    bash -c 'grep -qi "already installed" <<<"$1"' _ "$OUT2"
check "second run preserves existing user config" \
    grep -q "# custom user setting" "$CFG"

echo "# Step 4: Ubuntu 26.04 resolves latest release (1.4.0)"
SANDBOX_UBU="$FAKE_DIR/ubuntu26"
setup_sandbox "$SANDBOX_UBU" "ubuntu" "26.04" "resolute" "amd64"
OUT3="$(run_in_sandbox "$SANDBOX_UBU" 2>&1)"; RC3=$?
echo "$OUT3" | sed 's/^/    | /'
check "Ubuntu 26.04 install exits 0" test "$RC3" -eq 0
check "selected 1.4.0 amd64_26.04 deb for Ubuntu 26.04" \
    grep -q "ghostty_1.4.0-0.ppa2_amd64_26.04.deb" "$SANDBOX_UBU/log/downloaded_url"

echo "# Step 5: Error handling"
SANDBOX_BAD_OS="$FAKE_DIR/bad_os"
setup_sandbox "$SANDBOX_BAD_OS" "arch" "rolling" "" "amd64"
OUT_OS="$(run_in_sandbox "$SANDBOX_BAD_OS" 2>&1)"; RC_OS=$?
check "fails gracefully on unsupported distro" test "$RC_OS" -ne 0
check "prints unsupported distro error" \
    bash -c 'grep -qi "not compatible\|unsupported" <<<"$1"' _ "$OUT_OS"

SANDBOX_BAD_ARCH="$FAKE_DIR/bad_arch"
setup_sandbox "$SANDBOX_BAD_ARCH" "linuxmint" "22.3" "noble" "mips64"
OUT_ARCH="$(run_in_sandbox "$SANDBOX_BAD_ARCH" 2>&1)"; RC_ARCH=$?
check "fails gracefully on unsupported arch" test "$RC_ARCH" -ne 0
check "prints unsupported arch error" \
    bash -c 'grep -qi "unsupported.*architecture\|failed to" <<<"$1"' _ "$OUT_ARCH"

echo
echo "passed: $PASS  failed: $FAIL"
[ "$FAIL" -eq 0 ]
