# ghostty-setup

Reproduces the complete **Ghostty** terminal setup on Linux Mint (XFCE):
native `.deb` installation, **JetBrains Mono** font, a warm eye-friendly
espresso-tinted **Gruvbox Material Dark** config, **Picom** `dual_kawase`
frosted background blur, autostart wiring, and default-terminal integration.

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

## What's in here

| File | What it does |
|---|---|
| `setup.sh` | Master setup script. Installs Ghostty + `fonts-jetbrains-mono` via `../tools-setup/install-ghostty.sh`, applies `ghostty.config`, adds the `Open With` desktop override, disables `xfwm4` compositing, installs/starts `picom` with `picom.conf`, adds XFCE autostart, registers Ghostty for `Open in Terminal`, and validates the config. |
| `uninstall.sh` | Clean uninstaller (`-y`/`--yes` to skip confirmation). Reverses every step in `setup.sh`: stops `picom`, re-enables `xfwm4` compositing, removes configs (restoring any `*.bak.*` backups), removes autostart/helper/desktop entries, and removes `ghostty`, `picom`, and `fonts-jetbrains-mono`. |
| `_common.sh` | Shared target-user (`$SUDO_USER`), privilege, and file helpers sourced by `setup.sh` and `uninstall.sh`. |
| `ghostty.config` | Current Ghostty config (`~/.config/ghostty/config`). |
| `gtk.css` | Custom GTK4 CSS (`~/.config/ghostty/gtk.css`) stripping the 61px CSD shadow padding while keeping the headerbar and `+` tab button. |
| `picom.conf` | Current Picom config (`~/.config/picom/picom.conf`) with GLX + `dual_kawase` blur tuned for Ghostty. |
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

### 3. The `_GTK_FRAME_EXTENTS` + giant floating blurred box trap
Two subtle X11/GTK4 quirks interact here:
1. Ghostty is a GTK4 app with client-side decorations by default, so its X11
   window sets `_GTK_FRAME_EXTENTS` (a ~61px invisible drop-shadow margin).
   Picom's sample config has `"_GTK_FRAME_EXTENTS@:c"` in
   `blur-background-exclude`, which **disables blur for Ghostty completely**.
   `picom.conf` exempts Ghostty:
   ```ini
   "_GTK_FRAME_EXTENTS@:c && class_g != 'com.mitchellh.ghostty'"
   ```
2. Exempting Ghostty while keeping GTK4's default CSD `box-shadow` causes
   Picom to blur that 61px shadow margin—producing a **larger blurred
   rectangle floating behind the terminal**. Meanwhile, switching to
   `window-decoration = server` hides Ghostty's `+` tab button and triggers an
   Xfwm4 bug where maximizing shifts the 24px server titlebar off-screen at
   `y = -24`.
3. The fix is `window-decoration = auto` paired with `gtk-custom-css = gtk.css`,
   which sets `box-shadow: none; margin: 0;` on `window.csd`: it keeps the
   integrated GTK4 titlebar (`+` new-tab button, tab overview, window controls)
   cleanly visible when maximized (`_GTK_FRAME_EXTENTS = 0`) and eliminates the
   61px blurred shadow halo.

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
  frosted depth without making text behind the window distracting.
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
