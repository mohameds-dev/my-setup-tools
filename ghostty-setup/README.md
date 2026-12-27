# ghostty-setup

Reproduces the complete **Ghostty** terminal setup on Linux Mint (XFCE):
native `.deb` installation, **JetBrains Mono** font, a warm eye-friendly
espresso-tinted **Gruvbox Material Dark** config, **Picom** `dual_kawase`
frosted background blur, autostart wiring, and default-terminal integration.

## Contents

- [Quick start](#quick-start)
- [Adjusting style](#adjusting-style)
- [What's in here](#whats-in-here)
- [Why each tweak is here (traps we hit)](#why-each-tweak-is-here-traps-we-hit)

## Quick start

Run either with `sudo` or as your normal user (it handles both cleanly—when
invoked with `sudo`, `apt-get` runs as root while configs, `xfconf-query`,
autostart, and `picom` are applied for `$SUDO_USER`, not `/root`):

```bash
cd ~/projects/my-setup-tools/ghostty-setup
sudo ./setup.sh
```

To cleanly undo everything (`ghostty`, `picom`, `fonts-jetbrains-mono`, configs,
autostart, XFCE helper/compositor changes, and desktop overrides):

```bash
cd ~/projects/my-setup-tools/ghostty-setup
sudo ./uninstall.sh
```

Both scripts are idempotent: re-running `setup.sh` leaves matching configs
untouched, backs up any differing pre-existing config as `*.bak.<timestamp>`,
and validates the final config with `ghostty +validate-config`. Re-running
`uninstall.sh` restores the latest `*.bak.*` backup (if one exists) and safely
no-ops if already removed.

## Adjusting style

`setup.sh` installs [`ghostty.config`](ghostty.config), [`gtk.css`](gtk.css), and
[`picom.conf`](picom.conf) to `~/.config/ghostty/config`, `~/.config/ghostty/gtk.css`,
and `~/.config/picom/picom.conf`. Edit the `~/.config/...` files to test changes
live, or edit the repo files and re-run `./setup.sh` (note: `./setup.sh`
restarts `picom` automatically, **but does not reload already-open Ghostty
windows**—use **`Ctrl+Shift+,`** or `pkill -USR2 -x ghostty` after running it).

- **To control blur intensity:** Edit `blur-strength` in
  `~/.config/picom/picom.conf` (`0`–`20` for `dual_kawase`, e.g. `1`–`2` light,
  `3` subtle default, `6`–`10` heavy frost; `0` falls back to `blur-size`), or
  set `blur-background = false;` to disable blur. Apply live without closing
  windows:
  ```bash
  pkill -USR1 -x picom
  ```
  *(Blur is only visible when Ghostty's `background-opacity` is below `1.0`.)*
- **To control opacity (transparency):** Edit `background-opacity` in
  `~/.config/ghostty/config` (`0.0` fully transparent to `1.0` fully opaque;
  `0.85` is a good starting point with blur). Apply live with **`Ctrl+Shift+,`**
  inside Ghostty or `pkill -USR2 -x ghostty`.
- **To control theme & background tint:** Run `ghostty +list-themes` inside
  Ghostty for an interactive preview (or `ghostty +list-themes --plain` to list
  names), then set `theme = ...` in `~/.config/ghostty/config`. Remove or edit
  `background = #231d19` to use the theme's default background or another tint.
  Apply live with **`Ctrl+Shift+,`** or `pkill -USR2 -x ghostty`.
- **To control font & padding:** Edit `font-family` (run `ghostty +list-fonts`
  to list available fonts), `font-size`, `window-padding-x`, and
  `window-padding-y` in `~/.config/ghostty/config`, then reload with
  **`Ctrl+Shift+,`** or `pkill -USR2 -x ghostty`.
- **To control shadows & fading:** Edit `shadow`, `shadow-radius`, `fading`,
  `fade-in-step`, and `fade-out-step` in `~/.config/picom/picom.conf`, then
  reload with `pkill -USR1 -x picom`.
- **To control GTK window chrome:** Edit `~/.config/ghostty/gtk.css` (currently
  strips the 61px CSD shadow padding while keeping the headerbar) and open a
  new Ghostty instance for CSS changes to take effect.
- **To validate Ghostty config syntax:** Run `ghostty +validate-config` (note:
  `window-decoration` and `gtk-custom-css` changes always require opening a new
  Ghostty window).

## What's in here

| File | What it does |
|---|---|
| `setup.sh` | Master setup script. Installs Ghostty + `fonts-jetbrains-mono` via `../tools-setup/install-ghostty.sh`, applies `ghostty.config`, adds the `Open With` desktop override, disables `xfwm4` compositing, installs/starts `picom` with `picom.conf`, adds XFCE autostart, registers Ghostty for `Open in Terminal`, and validates the config. |
| `uninstall.sh` | Clean uninstaller (`-y`/`--yes` to skip confirmation). Reverses every step in `setup.sh`: stops `picom`, re-enables `xfwm4` compositing, removes configs (restoring any `*.bak.*` backups), removes autostart/helper/desktop entries, and removes `ghostty`, `picom`, and `fonts-jetbrains-mono`. |
| `_common.sh` | Shared target-user (`$SUDO_USER`), privilege, and file helpers sourced by `setup.sh` and `uninstall.sh`. |
| `ghostty.config` | Current Ghostty config (`~/.config/ghostty/config`). |
| `gtk.css` | Custom GTK4 CSS (`~/.config/ghostty/gtk.css`) stripping the 61px CSD shadow padding while keeping the headerbar and `+` tab button. |
| `picom.conf` | Current Picom config (`~/.config/picom/picom.conf`) with GLX + `dual_kawase` blur tuned for Ghostty. |
| `ghostty-blur-clip.py` | Lightweight X11 watcher (`~/.local/bin/ghostty-blur-clip`) that sets `ShapeBounding` (keeping `ShapeInput` untouched) so Picom blurs strictly inside Ghostty's visible window with zero 12px CSD margin. |
| `tests/test-blur-clip.py` | Unit tests for `ghostty-blur-clip.py` clip-rectangle and `WM_CLASS` logic. |
| `tests/test-setup.sh` | Sandboxed end-to-end tests covering fresh XFCE install, context-menu entries, config backup & idempotency, `sudo` (`SUDO_USER`) targeting, and non-XFCE fallback. |
| `tests/test-uninstall.sh` | Sandboxed end-to-end tests covering full package/config/XFCE removal, backup restoration, idempotency, and `sudo` (`SUDO_USER`) targeting. |

## Why each tweak is here (traps we hit)

### 1. Linux Mint 22.x (`noble`) uses Ghostty `1.3.1`
- Linux Mint doesn't ship `snap` by default and Flathub doesn't carry an
  official Ghostty package, so `../tools-setup/install-ghostty.sh` pulls the
  native `.deb` directly from
  [`mkasberg/ghostty-ubuntu`](https://github.com/mkasberg/ghostty-ubuntu).
- Ubuntu `24.04` (`noble`, which Linux Mint 22.3 is based on) is incompatible
  with Ghostty `1.4+`, so the installer pins `1.3.1` on `noble`/`24.04` and
  uses the latest release on `26.04+`/Debian `trixie`+.
- `fonts-jetbrains-mono` is installed via `apt` because it isn't preinstalled
  on Mint.

### 2. Frosted blur on XFCE requires replacing Xfwm4's compositor with Picom
- **Xfwm4's built-in compositor has no blur**, and Ghostty's own
  `background-blur` option only drives blur on compositors like macOS or KDE
  Plasma.
- On XFCE/X11, real frosted blur comes from **`picom`** (`backend = "glx"`,
  `blur-background = true`, `blur-method = "dual_kawase"`, `blur-strength = 3`).
- Xfwm4's compositor must be disabled (`xfconf-query -c xfwm4 -p /general/use_compositing -s false`)
  because running two compositors causes tearing/conflicts.

### 3. The `_GTK_FRAME_EXTENTS` blur margin & `ghostty-blur-clip`
- Ghostty is a GTK4/Libadwaita app with client-side decorations (`window-decoration = auto`),
  so its X11 window reserves an invisible resize/shadow border (`_GTK_FRAME_EXTENTS`).
- `gtk.css` (`box-shadow: none; margin: 0; border-radius: 0;`) strips the
  61px shadow box, leaving only GTK4's hardcoded 12px resize border on
  unmaximized windows.
- Picom v10 blurs the full X11 `ShapeBounding` rectangle, which would blur
  that 12px margin. To keep **both** frosted blur **and** Ghostty's single
  GTK4 headerbar (`+` New Tab button, clean maximization at `1920×1044+0+0`)
  with **zero outer blur margin**, `setup.sh` installs and autostarts
  `ghostty-blur-clip` (`~/.local/bin/ghostty-blur-clip`).
- `picom.conf` excludes `class_g != 'com.mitchellh.ghostty'`,
  `window_type != 'normal'`, and `override_redirect` from blur (and Ghostty
  `override_redirect` popups from Picom shadows) so **only** Ghostty's main
  terminal windows are blurred—never other apps or in-app menus/popovers.

### 4. Autostart `.desktop` trap
- Desktop entry `Exec=` lines do **not** expand `~`, and pasting `Exec=...`
  into XFCE's GUI Command field writes `Exec=Exec=...`.
- `setup.sh` writes `~/.config/autostart/picom.desktop` with a clean
  `Exec=picom` (Picom automatically reads `~/.config/picom/picom.conf`) and
  `Hidden=false`.

### 5. Theme & readability tuning
- `theme = Gruvbox Material Dark` gives warm, low-blue-light colors (`#d4be98`
  cream text).
- `background = #231d19` overrides the theme's neutral grey (`#282828`) with a
  subtle, warm espresso brown (similar to Claude Code's dark canvas) while
  preserving the warm syntax/text palette.
- `background-opacity = 0.85` paired with `blur-strength = 3` gives subtle
  frosted blur strictly inside the terminal window.
- Live config reload inside Ghostty: **`Ctrl+Shift+,`** (note: changes to
  `window-decoration` require opening a new Ghostty window).

### 6. Centered window placement (fixing off-screen titlebar at top-left)
- Even with `xfwm4` `/general/placement_mode = center`, Xfwm4's default
  `/general/placement_ratio = 20` tells it to only center windows smaller than
  20% of the screen area. Ghostty's default `800×600` window is ~23% of a
  `1920×1080` display, so Xfwm4 falls back to smart/top-left placement—and
  with GTK4 + `window-decoration = server`, places the client area at `(0, 0)`
  which pushes the 29px titlebar off-screen at `y = -29`.
- `setup.sh` sets `/general/placement_mode = center` and
  `/general/placement_ratio = 100` so new Ghostty windows always open centered
  with their titlebar visible (`uninstall.sh` restores `placement_ratio = 20`).

### 7. Default terminal & context menu ("Open in Terminal" + "Open With...")
- Installing the `.deb` registers `/usr/bin/ghostty` for `x-terminal-emulator`
  (priority 50, so **`Ctrl+Alt+T`** uses Ghostty automatically).
- **Right-click → "Open in Terminal"** in Thunar / XFCE Desktop runs
  `exo-open --working-directory %f --launch TerminalEmulator` (from
  `~/.config/Thunar/uca.xml`). `setup.sh` installs an XFCE helper at
  `~/.local/share/xfce4/helpers/ghostty.desktop` (with
  `X-XFCE-Commands=%B --working-directory=inherit;`) and sets
  `TerminalEmulator=ghostty` in `~/.config/xfce4/helpers.rc`.
- **Right-click → "Open With..."** on folders only lists apps that declare
  `MimeType=inode/directory;`. The packaged `/usr/share/applications/com.mitchellh.ghostty.desktop`
  omits `MimeType=` and sets `DBusActivatable=true` (which skips passing `%f`
  to `Exec=`). `setup.sh` installs a user override at
  `~/.local/share/applications/com.mitchellh.ghostty.desktop` with
  `MimeType=inode/directory;`, `DBusActivatable=false`, and
  `Exec=/usr/bin/ghostty --working-directory=%f`, then runs
  `update-desktop-database`.

### 8. Bash color prompt for `TERM=xterm-ghostty`
- Linux Mint's default `~/.bashrc` only sets `color_prompt=yes` when `$TERM`
  matches `xterm-color|*-256color`, so `TERM=xterm-ghostty` falls back to a
  plain uncolored `PS1`.
- `setup.sh` adds `|xterm-ghostty` to that `case` pattern in `~/.bashrc`
  (reverted by `uninstall.sh`), restoring your colored prompt (green user +
  light-blue `#7daea3` working directory under `Gruvbox Material Dark`).
