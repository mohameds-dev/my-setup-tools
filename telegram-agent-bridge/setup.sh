#!/usr/bin/env bash
# Setup script for telegram-agent-bridge:
#   1. Clones telegram-agent-bridge into the sibling projects directory (if missing)
#   2. Resolves its absolute path and runs `uv sync`
#   3. Registers (or prints) the single-instance auto-start line in ~/.bashrc
#
# Never stores or prints secrets. Safe to re-run (idempotent).

set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
SETUP_REPO_DIR="$(cd "${SCRIPT_DIR}/.." && pwd)"
PROJECTS_ROOT="$(cd "${SETUP_REPO_DIR}/.." && pwd)"

REPO_URL="${TG_BRIDGE_REPO_URL:-git@github.com:mohameds-dev/telegram-agent-bridge.git}"
BRIDGE_DIR="${TG_BRIDGE_DIR:-${PROJECTS_ROOT}/telegram-agent-bridge}"
BASHRC_FILE="${TG_BRIDGE_BASHRC:-${HOME}/.bashrc}"

PRINT_ONLY=0
SKIP_SYNC=0

usage() {
    cat <<EOF
Usage: $(basename "$0") [OPTIONS]

Clones telegram-agent-bridge next to this repository, syncs dependencies with uv,
and idempotently adds its start-bridge.sh auto-start line to ~/.bashrc.

Options:
  --print-only   Resolve/clone the repo and print the ~/.bashrc line without editing it
  --skip-sync    Skip running 'uv sync' inside telegram-agent-bridge
  -h, --help     Show this help message

Environment overrides:
  TG_BRIDGE_REPO_URL   Git URL to clone (default: ${REPO_URL})
  TG_BRIDGE_DIR        Target clone path (default: sibling ../telegram-agent-bridge)
  TG_BRIDGE_BASHRC     Shell rc file to update (default: ~/.bashrc)
EOF
}

while [[ $# -gt 0 ]]; do
    case "$1" in
        --print-only)
            PRINT_ONLY=1
            shift
            ;;
        --skip-sync)
            SKIP_SYNC=1
            shift
            ;;
        -h|--help)
            usage
            exit 0
            ;;
        *)
            echo "Unknown option: $1" >&2
            usage >&2
            exit 2
            ;;
    esac
done

if ! command -v git >/dev/null 2>&1; then
    echo "Error: git is required. Install it first (e.g. ../tools-setup/install-git.sh)." >&2
    exit 1
fi

# 1. Clone into sibling directory if not already present
if [[ -d "${BRIDGE_DIR}/.git" ]]; then
    echo "Found existing repository at: ${BRIDGE_DIR}"
elif [[ -e "${BRIDGE_DIR}" ]]; then
    echo "Error: ${BRIDGE_DIR} already exists and is not a git repository." >&2
    exit 1
else
    echo "Cloning ${REPO_URL} into ${BRIDGE_DIR}..."
    mkdir -p "$(dirname "${BRIDGE_DIR}")"
    git clone "${REPO_URL}" "${BRIDGE_DIR}"
fi

BRIDGE_DIR_ABS="$(cd "${BRIDGE_DIR}" && pwd)"
START_SCRIPT="${BRIDGE_DIR_ABS}/start-bridge.sh"

if [[ ! -f "${START_SCRIPT}" ]]; then
    echo "Error: expected ${START_SCRIPT} was not found in ${BRIDGE_DIR_ABS}." >&2
    exit 1
fi

# 2. Check runtime prerequisites and sync Python environment
export PATH="${PATH}:${HOME}/.local/bin"

if [[ "${SKIP_SYNC}" -eq 0 ]]; then
    if command -v uv >/dev/null 2>&1; then
        echo "Syncing dependencies with uv..."
        uv --directory "${BRIDGE_DIR_ABS}" sync
    else
        echo "Warning: 'uv' not found on PATH; skipping 'uv sync'." >&2
        echo "Install uv (https://docs.astral.sh/uv/) and run: uv --directory ${BRIDGE_DIR_ABS} sync" >&2
    fi
fi

if ! command -v agy >/dev/null 2>&1; then
    echo "Warning: 'agy' CLI not found on PATH. Ensure Antigravity CLI is installed before running the bridge." >&2
fi
if ! command -v flock >/dev/null 2>&1; then
    echo "Warning: 'flock' not found on PATH (from util-linux). start-bridge.sh needs flock for single-instance locking." >&2
fi

# 3. Build exact ~/.bashrc auto-start line
if [[ "${START_SCRIPT}" =~ [[:space:]] ]]; then
    BASHRC_LINE="[ -x \"${START_SCRIPT}\" ] && \"${START_SCRIPT}\""
else
    BASHRC_LINE="[ -x ${START_SCRIPT} ] && ${START_SCRIPT}"
fi

echo ""
echo "Resolved bridge path: ${BRIDGE_DIR_ABS}"
echo "Bashrc auto-start line:"
echo "  ${BASHRC_LINE}"
echo ""

if [[ "${PRINT_ONLY}" -eq 1 ]]; then
    echo "(--print-only set: ${BASHRC_FILE} was not modified.)"
else
    touch "${BASHRC_FILE}"
    if grep -qF "${START_SCRIPT}" "${BASHRC_FILE}"; then
        echo "Auto-start entry is already present in ${BASHRC_FILE} (no changes made)."
    else
        {
            echo ""
            echo "# telegram-agent-bridge auto-start (exits silently until .env is configured)"
            echo "${BASHRC_LINE}"
        } >> "${BASHRC_FILE}"
        echo "Added auto-start entry to ${BASHRC_FILE}."
    fi
fi

# 4. Remind about local-only .env setup (never write secrets here)
echo ""
if [[ -f "${BRIDGE_DIR_ABS}/.env" ]]; then
    echo "Local .env detected at ${BRIDGE_DIR_ABS}/.env."
    echo "Verify anytime with: uv --directory ${BRIDGE_DIR_ABS} run tg-bridge --check"
else
    echo "Next steps (local credentials — NEVER commit .env):"
    echo "  1. cd ${BRIDGE_DIR_ABS} && cp .env.example .env"
    echo "  2. Follow ${SCRIPT_DIR}/README.md to get TG_BOT_TOKEN, TG_ALLOWED_USER_ID, and TG_ALLOWED_CHAT_ID"
    echo "  3. Validate locally: uv --directory ${BRIDGE_DIR_ABS} run tg-bridge --check"
fi
