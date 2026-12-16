# windows-diagnosis

Diagnose slowdowns on a Windows PC from this Linux laptop over a private **Tailscale + hardened OpenSSH** bridge, then build safe, opt-in periodic maintenance scripts once root causes are clear.

> **Current Status:** Bridge live (`ssh winpc` and `scp` verified) and repo cloned on Windows (`F:\MyProjects\my-setup-tools`). Ready for optional Phase 0 SSH hardening and **Phase 1** read-only diagnostics. See [PLAN.md](PLAN.md) for the full roadmap and `winpc_secrets.json` (gitignored) for local host details.

## Purpose & Approach

1. **Security & Isolation:** Traffic stays inside Tailscale (Windows Firewall restricts TCP 22 to the `Tailscale` interface), authentication uses passwordless Ed25519 SSH keys, and diagnostic phases (Phases 1–2) are strictly read-only.
2. **Visibility:** Commands and scripts run directly via `ssh winpc` (returning stdout/JSON straight to the terminal or CLI agent) and save timestamped runs to `reports/` (gitignored).
3. **Zero Extra Windows Dependencies:** The default SSH shell on the Windows host is **Windows PowerShell 5.1** (`git.exe` is installed; `python` and `pwsh` are not on PATH), so diagnostic scripts target PowerShell 5.1.

## Bridge Commands (Linux → Windows)

Setup follows [tailscale_passwordless_ssh_setup_guide.md](tailscale_passwordless_ssh_setup_guide.md) (already completed on both machines using the `winpc` host alias in `~/.ssh/config`).

### Run a PowerShell command on Windows
```bash
# Quick read-only smoke test (single-quote PowerShell to avoid bash $ expansion)
ssh -o BatchMode=yes winpc '$PSVersionTable.PSVersion.ToString(); hostname; (Get-Service sshd).Status'

# Inspect top CPU processes
ssh winpc 'Get-Process | Sort-Object CPU -Descending | Select-Object -First 10 Name,Id,CPU,WS'
```

### Transfer files with `scp`
```bash
# Copy a script from Linux to Windows
scp ./diagnose/snapshot.ps1 winpc:C:/Users/<WINDOWS_USERNAME>/Desktop/

# Pull a report from Windows back to Linux
scp winpc:C:/path/to/report.json ./windows-diagnosis/reports/
```

### Other bridge utilities (from the setup guide)
- **Mount Windows user directory via SSHFS:** `sshfs winpc:C:/Users/<WINDOWS_USERNAME> ~/win_drive`
- **Launch a visible GUI app on the active Windows desktop** (bypasses SSH Session 0 isolation): `ssh winpc 'schtasks /create /tn "LaunchGUI" /tr "notepad.exe" /sc once /st 00:00 /it /f; schtasks /run /tn "LaunchGUI"'`

## Files & Planned Layout

- [PLAN.md](PLAN.md) — Current progress, architecture, security/isolation principles, and phased roadmap.
- [tailscale_passwordless_ssh_setup_guide.md](tailscale_passwordless_ssh_setup_guide.md) — Completed Tailscale + OpenSSH setup guide.
- `winpc_secrets.json` *(gitignored)* — Local Windows host info (Tailscale IP, hostname, SSH user, and Windows repo path under `F:\MyProjects\`).
- `diagnose/` *(upcoming)* — Read-only PowerShell 5.1 diagnostic scripts (Phases 1–2).
- `maintain/` *(upcoming)* — Opt-in, `--dry-run`-capable periodic cleanup & tuning scripts (Phase 3).
- `reports/` *(gitignored)* — Timestamped diagnostic outputs and run logs.
