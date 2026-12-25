# my-setup-tools

Just a project to maintain tools I make for my development and personal setup, on Linux Mint.

## Commands

| Command | What it does | Details |
|---|---|---|
| `cd tools-setup && ./run-all.sh` | Installs every dev tool below (git, Chrome, VS Code, Discord, CLion, Antigravity IDE, Go, NVIDIA driver, scrcpy/adb, VLC, Ghostty) in one pass, one sudo prompt. | [tools-setup/](tools-setup/) |
| `cd tools-setup && ./install-<tool>.sh` | Installs just one tool from the list above. | [tools-setup/](tools-setup/) |
| `cd ghostty-setup && sudo ./setup.sh` (and `sudo ./uninstall.sh`) | Full Ghostty + XFCE frosted-blur setup (or clean uninstall): installs Ghostty (`1.3.1` on Mint `noble`) & JetBrains Mono, applies the warm-brown Gruvbox config, swaps Xfwm4's compositor for Picom (`dual_kawase` blur), configures autostart, and wires Ghostty into XFCE "Open in Terminal" & "Open With..." context menus. | [ghostty-setup/](ghostty-setup/) |
| `mirror-tablet` | Mirrors the Samsung Galaxy Tab S9 FE's screen on this laptop over USB (presentations). Alias in `~/.bashrc` → `tablet-mirror/mirror-tablet`. | [tablet-mirror/](tablet-mirror/) |
| `cd keyboard-shortcuts && ./apply-shortcuts.sh` | Applies this machine's XFCE (xfwm4) keyboard shortcuts (window snap/maximize/move-to-monitor, Whisker menu on tap-Super) from `config.json`. | [keyboard-shortcuts/](keyboard-shortcuts/) |
| `cd wsl-bridge && ./mount-wsl.sh` / `./umount-wsl.sh` | Mounts/unmounts a Windows WSL install's filesystem (on an external SSD) so it's browsable from Linux Mint. | [wsl-bridge/](wsl-bridge/) |
| `cd misc && ./wifi.sh` | Adds WPA2-Enterprise (PEAP) wifi networks from `wifi.sh`'s (gitignored) `*_secrets.json` file via `nmcli`. | [misc/](misc/) |
| `cd captain-claw && ./launch.sh` | Launches Captain Claw (1997) at 60 FPS with authentic PC controls and full assets under Wine. | [captain-claw/](captain-claw/) |
| `cd telegram-agent-bridge && ./setup.sh` | Clones `telegram-agent-bridge` as a sibling repo, runs `uv sync`, and registers its `~/.bashrc` auto-start line (plus Telegram group/topic setup guide). | [telegram-agent-bridge/](telegram-agent-bridge/) |
| — (reference only, no command) | C++ single-file + stdin-redirect setup notes for DSA practice/presenting, used when CLion isn't available. | [cpp-dsa-setup/](cpp-dsa-setup/) |

Each folder's own README has the full details, troubleshooting, and why
things are built the way they are.
