# Linux Mint to Windows Automation via Tailscale & OpenSSH

A concise setup guide for connecting a Linux Mint machine (and CLI agents like `agy`) to a Windows host over Tailscale using passwordless SSH key authentication.

---

## 1. Connect Both Devices to the Same Tailscale Network

### Windows
1. Install Tailscale from [tailscale.com/download](https://tailscale.com/download) and sign in via the system tray icon.
2. *(Optional)* Enable **Preferences → Run Unattended** so Tailscale connects at boot before desktop login.
3. Retrieve your Windows Tailscale IPv4 address and username in PowerShell:
   ```powershell
   $env:USERNAME
   tailscale ip -4
   ```

### Linux Mint
1. Install Tailscale and authenticate with the **exact same account** used on Windows:
   ```bash
   curl -fsSL https://tailscale.com/install.sh | sh
   sudo tailscale up
   ```
   *(If switching from a previous Tailscale account, run `sudo tailscale logout` followed by `sudo tailscale up --force-reauth`.)*
2. Verify both machines appear on the tailnet:
   ```bash
   tailscale status
   ```

---

## 2. Install & Configure OpenSSH Server on Windows

Open **PowerShell as Administrator** on Windows and run the following:

1. **Install OpenSSH Server** (via `winget` to avoid Windows Update stalls):
   ```powershell
   winget install --id Microsoft.OpenSSH.Preview -e
   ```
2. **Start the SSH service and enable auto-start:**
   ```powershell
   Start-Service sshd
   Set-Service -Name sshd -StartupType 'Automatic'
   ```
3. **Allow SSH through Windows Firewall (restricted to Tailscale):**
   ```powershell
   New-NetFirewallRule -Name "OpenSSH-Server-Tailscale" `
     -DisplayName "OpenSSH Server (Tailscale)" `
     -Enabled True -Direction Inbound -Protocol TCP -Action Allow `
     -LocalPort 22 -InterfaceAlias "Tailscale"
   ```
4. *(Optional)* **Set PowerShell as the default SSH shell:**
   ```powershell
   New-ItemProperty -Path "HKLM:\SOFTWARE\OpenSSH" `
     -Name DefaultShell `
     -Value "C:\Windows\System32\WindowsPowerShell\v1.0\powershell.exe" `
     -PropertyType String -Force
   ```

---

## 3. Configure Passwordless SSH Key Authentication

### On Linux Mint
1. Generate an Ed25519 SSH key pair (if one does not exist) and display the public key:
   ```bash
   ls ~/.ssh/id_ed25519.pub || ssh-keygen -t ed25519 -N "" -f ~/.ssh/id_ed25519
   cat ~/.ssh/id_ed25519.pub
   ```

### On Windows (Administrator PowerShell)
2. Add the Linux public key to `administrators_authorized_keys` (required when the Windows user belongs to the Administrators group) and enforce strict ACLs:
   ```powershell
   Add-Content -Force -Path "C:\ProgramData\ssh\administrators_authorized_keys" -Value "<PASTE_LINUX_PUBLIC_KEY>"
   icacls.exe "C:\ProgramData\ssh\administrators_authorized_keys" /inheritance:r /grant "Administrators:F" /grant "SYSTEM:F"
   ```

### On Linux Mint
3. Create a `winpc` host alias in `~/.ssh/config`:
   ```bash
   cat << 'EOF' >> ~/.ssh/config

   Host winpc
       HostName <WINDOWS_TAILSCALE_IP>
       User <WINDOWS_USERNAME>
       IdentityFile ~/.ssh/id_ed25519
   EOF
   chmod 600 ~/.ssh/config
   ```
4. Verify passwordless execution:
   ```bash
   ssh -o StrictHostKeyChecking=accept-new winpc "hostname"
   ```

---

## 4. Usage Examples (CLI & Agent Automation)

* **Execute remote Windows commands:**
  ```bash
  ssh winpc "Get-Process | Select-Object -First 5"
  ```
* **Transfer files to/from Windows:**
  ```bash
  scp ./script.ps1 winpc:C:/Users/<WINDOWS_USERNAME>/Desktop/
  ```
* **Mount Windows user directory on Linux Mint (via SSHFS):**
  ```bash
  sudo apt install -y sshfs
  mkdir -p ~/win_drive
  sshfs winpc:C:/Users/<WINDOWS_USERNAME> ~/win_drive
  ```
* **Launch a visible GUI app on the active Windows desktop** *(bypasses SSH Session 0 isolation)*:
  ```bash
  ssh winpc 'schtasks /create /tn "LaunchGUI" /tr "notepad.exe" /sc once /st 00:00 /it /f; schtasks /run /tn "LaunchGUI"'
  ```