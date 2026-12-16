# Windows Diagnosis & Maintenance — Plan

High-level skeleton for diagnosing why the Windows PC is slowing down, using a secure Tailscale bridge from this Linux laptop. Details will be filled in iteratively as we go.

---

## 1. Architecture: How the Bridge Works

Tailscale provides an encrypted peer-to-peer private network (tailnet), not a Windows remote shell by itself (Tailscale's built-in "Tailscale SSH" server only supports Linux/macOS, not Windows).

So the bridge pairs **Tailscale** (network layer) with **Windows OpenSSH Server** (execution layer):

```text
[Linux Laptop]                           [Windows PC]
  Agent runs `ssh` ──(Tailscale 100.x)──▶ OpenSSH Server (sshd)
  Reads stdout / reports                   Runs scripts in cloned repo
                                           Writes logs to reports/
```

- **Linux side (this laptop):** Tailscale is already installed. The agent runs read-only commands over `ssh` targeting the Windows PC's Tailscale IP / MagicDNS name and inspects output directly.
- **Windows side:** Tailscale client + hardened Windows OpenSSH Server + cloned `my-setup-tools` repo.

---

## 2. Core Principles: Security, Isolation, Visibility

### Security
- **Key-based SSH only:** Dedicated Ed25519 keypair (`~/.ssh/id_ed25519` → `administrators_authorized_keys`) is active. *(Pending optional hardening: explicitly uncomment/set `PasswordAuthentication no` and `PubkeyAuthentication yes` in `C:\ProgramData\ssh\sshd_config`.)*
- **Tailscale-only firewall:** `OpenSSH-Server-Tailscale` firewall rule is enabled on Windows and scoped strictly to `InterfaceAlias = Tailscale` (TCP 22 inbound).
- **Tailscale ACLs (optional):** Restrict which tailnet devices can reach port 22 on the Windows node.
- **No committed secrets:** Hostnames, Tailscale IPs, usernames, and local paths stay in gitignored `winpc_secrets.json` (`*_secrets.json` / `*.local.*`).

### Isolation
- **Read-only first:** Early iterations only observe system state; scripts make zero changes outside writing reports. (Because `winpc` logs into an Administrator-group account, strict read-only discipline in Phases 1–2 is critical.)
- **Opt-in & reversible remediation:** Cleanup/maintenance scripts (Phase 3) will support `--dry-run`, require explicit review, and avoid destructive defaults.

### Visibility
- **Structured + readable output:** Every diagnostic script emits machine-readable JSON (for trend comparison / deep inspection) plus a concise summary to stdout.
- **Timestamped local history:** Runs save artifacts to `windows-diagnosis/reports/<timestamp>/` (gitignored) with a clear manifest of what ran and when.

---

## 3. Phased Skeleton

### Phase 0 — Bridge & Repo Setup *(Bridge Complete; Optional Hardening/Clone Remaining)*
*Goal: Establish a locked-down SSH-over-Tailscale connection and verify visibility.*
- [x] **Tailscale & OpenSSH Setup:** Completed per [tailscale_passwordless_ssh_setup_guide.md](tailscale_passwordless_ssh_setup_guide.md) (`sshd` running, PowerShell 5.1 default shell, `OpenSSH-Server-Tailscale` firewall rule scoped to `Tailscale` interface).
- [x] **Passwordless SSH & SCP Verified:** `ssh -o BatchMode=yes winpc ...` and `scp` tested from Linux Mint using the `winpc` alias in `~/.ssh/config`. See [README.md](README.md) for the verified bridge commands.
- [x] **Clone Repo on Windows:** Cloned to `F:\MyProjects\my-setup-tools` (details recorded in gitignored `winpc_secrets.json`).
- [ ] **Optional SSH Hardening:** Explicitly set `PasswordAuthentication no` and `PubkeyAuthentication yes` in `C:\ProgramData\ssh\sshd_config` (currently commented/default) and restart `sshd`.

### Phase 1 — Baseline Health Snapshot (Read-Only)
*Goal: Capture a fast overview of where the bottleneck is (CPU, RAM, disk, thermal, or background load).*
- System & hardware context (OS build, uptime, power plan, pending reboot).
- CPU load, frequency/throttling hints, top CPU consumers.
- Memory pressure (physical RAM used, commit charge vs. limit, pagefile usage, top RAM consumers).
- Disk space, basic I/O queue/latency counters, top disk I/O processes.
- Snapshot comparison across runs (e.g., idle vs. sluggish moments).

### Phase 2 — Targeted Bottleneck Deep-Dive (Read-Only)
*Goal: Drill into whatever Phase 1 points to — exact scripts TBD based on Phase 1 findings.*
- Candidate areas:
  - Startup items, Scheduled Tasks, and third-party background services.
  - Windows Update, Defender scans, Search Indexer, or WMI provider host spikes.
  - Event Viewer errors/warnings (System, Application, Diagnostics-Performance).
  - Disk health (SMART / SSD wear / TRIM status) and driver/DPC latency if relevant.
  - Network/DNS stalls if slowdowns happen during network activity.

### Phase 3 — Periodic Cleanup & Maintenance (Later, Opt-In)
*Goal: Automate safe, periodic hygiene once root causes are verified.*
- Candidate areas (details TBD):
  - Disable/defer confirmed unnecessary startup tasks or bloat services (with rollback notes).
  - Periodic cache/temp cleanup (user temp, browser/dev caches, Windows Update cache) with `--dry-run` and size reporting.
  - Optional Windows Task Scheduler wrapper to run maintenance on a schedule and log results to `reports/`.

---

## 4. Resolved Facts & Open Decisions

### Resolved (from Phase 0 verification)
- **SSH access & privileges:** `winpc` connects as an Administrator-group user (`BUILTIN\Administrators` enabled in SSH session), so elevated diagnostics (Event Logs, SMART/disk counters, Task Scheduler inspection) work out of the box.
- **Host info & Windows clone path:** Stored locally in gitignored `winpc_secrets.json` (Tailscale IP, hostname, SSH user, and `windows_repo_path` under `F:\MyProjects\`).
- **Script runtime:** Default SSH shell is **Windows PowerShell 5.1** (`git.exe` is installed; `pwsh` and `python` are not on default PATH). Phase 1–2 diagnostic scripts should be written in **Windows PowerShell 5.1** for zero dependencies.
- **Bridge command reference:** Documented in [README.md](README.md).

### Open Decisions (To Review & Tweak)
- **Trigger model:** Always triggered on-demand from this laptop over `ssh winpc`, or also include a local Windows trigger to capture snapshots right when slowdowns occur?
- **Script delivery:** Pull commits in the Windows clone (`git -C <windows_repo_path> pull`) before running, or push uncommitted test scripts via `scp` during rapid iteration?
