#Requires -RunAsAdministrator
<#
  40-week-setup.ps1 — HANZ changes approved on 2026-11-30 (decisions page items 7, 11, 12).
  Run ELEVATED, once:  powershell -ExecutionPolicy Bypass -File windows\40-week-setup.ps1
  Each step is idempotent and prints what it did.

  1. Ollama as a boot-time scheduled task (S4U: runs at boot, no login, no stored password).
     The tray app's Startup shortcut is moved aside so two servers don't fight over :11434.
     Auto-update is left as is (owner chose "boot task only").
  2. Windows OpenSSH Server, key auth only, reachable from the tailnet and from the NAS's LAN IP only.
  3. vJoy uninstalled (device errors every boot; owner chose uninstall).
#>
$ErrorActionPreference = 'Stop'
$User = "$env:USERDOMAIN\$env:USERNAME"
$Ollama = "$env:LOCALAPPDATA\Programs\Ollama\ollama.exe"

# --- 1. Ollama at boot -------------------------------------------------------
Write-Host "== Ollama boot task" -ForegroundColor Cyan
$startup = [Environment]::GetFolderPath('Startup')
$lnk = Join-Path $startup 'Ollama.lnk'
if (Test-Path $lnk) {
  $bak = Join-Path $env:USERPROFILE 'HomelabCleanupBackup'
  New-Item -ItemType Directory -Force $bak | Out-Null
  Move-Item $lnk (Join-Path $bak 'Ollama.lnk.startup-bak') -Force
  Write-Host "  moved tray Startup shortcut to $bak"
}
# The env vars from ollama-env.ps1 are user-level; S4U tasks load the user profile, so they apply.
$action    = New-ScheduledTaskAction -Execute $Ollama -Argument 'serve'
$trigger   = New-ScheduledTaskTrigger -AtStartup
$principal = New-ScheduledTaskPrincipal -UserId $User -LogonType S4U -RunLevel Limited
$settings  = New-ScheduledTaskSettingsSet -AllowStartIfOnBatteries -DontStopIfGoingOnBatteries `
               -ExecutionTimeLimit ([TimeSpan]::Zero) -RestartCount 3 -RestartInterval (New-TimeSpan -Minutes 1)
Register-ScheduledTask -TaskName 'Homelab\Ollama serve' -Action $action -Trigger $trigger `
  -Principal $principal -Settings $settings -Force | Out-Null
Write-Host "  registered task 'Homelab\Ollama serve' (AtStartup, S4U as $User)"
Get-Process ollama*, 'ollama app' -ErrorAction SilentlyContinue | Stop-Process -Force
Start-ScheduledTask -TaskName 'Homelab\Ollama serve'
Start-Sleep 5
try { $v = Invoke-RestMethod http://127.0.0.1:11434/api/version -TimeoutSec 10; Write-Host "  ollama up: $($v.version)" }
catch { Write-Warning "  ollama did not answer yet; check Task Scheduler > Homelab > Ollama serve" }

# --- 2. OpenSSH Server -----------------------------------------------------
Write-Host "== OpenSSH Server" -ForegroundColor Cyan
$cap = Get-WindowsCapability -Online -Name 'OpenSSH.Server*'
if ($cap.State -ne 'Installed') { Add-WindowsCapability -Online -Name $cap.Name | Out-Null; Write-Host "  installed $($cap.Name)" }
Set-Service sshd -StartupType Automatic
$cfg = "$env:ProgramData\ssh\sshd_config"
Start-Service sshd; Stop-Service sshd   # first start generates host keys + default config
$c = Get-Content $cfg
$c = $c -replace '^#?PasswordAuthentication .*', 'PasswordAuthentication no' `
        -replace '^#?PubkeyAuthentication .*', 'PubkeyAuthentication yes'
Set-Content $cfg $c -Encoding ascii
# Admin accounts read keys from administrators_authorized_keys; make sure it exists with the right ACL.
$ak = "$env:ProgramData\ssh\administrators_authorized_keys"
if (-not (Test-Path $ak)) { New-Item -ItemType File $ak | Out-Null }
$nasKey = 'ssh-ed25519 AAAAC3NzaC1lZDI1NTE5AAAAIBrQe9jOFacZmXIKikguJzJa8J/yelXYww66N9FPdotb nasty->hanz'
if (-not (Select-String -Path $ak -SimpleMatch $nasKey -Quiet)) { Add-Content $ak $nasKey -Encoding ascii; Write-Host "  authorized the NAS key (nasty->hanz)" }
icacls $ak /inheritance:r /grant 'Administrators:F' /grant 'SYSTEM:F' | Out-Null
# Firewall: replace the default any-source rule with tailnet + NAS LAN IP only.
Get-NetFirewallRule -Name 'OpenSSH-Server-In-TCP' -ErrorAction SilentlyContinue | Disable-NetFirewallRule
Remove-NetFirewallRule -DisplayName 'Homelab SSH (tailnet + NAS)' -ErrorAction SilentlyContinue
New-NetFirewallRule -DisplayName 'Homelab SSH (tailnet + NAS)' -Direction Inbound -Protocol TCP -LocalPort 22 `
  -RemoteAddress '100.64.0.0/10','192.168.68.20' -Action Allow -Profile Any | Out-Null
Start-Service sshd
Write-Host "  sshd running, key-only, port 22 open to 100.64.0.0/10 and 192.168.68.20"
Write-Host "  test from the NAS:  ssh $env:USERNAME@100.91.105.67 hostname"

# --- 3. vJoy ---------------------------------------------------------------
Write-Host "== vJoy" -ForegroundColor Cyan
$vj = Get-ItemProperty HKLM:\Software\Microsoft\Windows\CurrentVersion\Uninstall\*, `
        HKLM:\Software\WOW6432Node\Microsoft\Windows\CurrentVersion\Uninstall\* -ErrorAction SilentlyContinue |
      Where-Object DisplayName -match 'vJoy'
if ($vj) {
  foreach ($p in $vj) {
    $u = if ($p.QuietUninstallString) { $p.QuietUninstallString } else { "$($p.UninstallString) /VERYSILENT /NORESTART" }
    Write-Host "  uninstalling $($p.DisplayName): $u"
    Start-Process cmd.exe -ArgumentList '/c', $u -Wait
  }
} else { Write-Host "  no vJoy installer entry found" }
Get-PnpDevice -FriendlyName '*vJoy*' -ErrorAction SilentlyContinue | ForEach-Object {
  pnputil /remove-device $_.InstanceId | Out-Null; Write-Host "  removed device $($_.InstanceId)" }

Write-Host "`nDone. Reboot once to prove Ollama comes up before login: from the NAS," -ForegroundColor Green
Write-Host "  curl -s http://100.91.105.67:11434/api/version   (before anyone signs in)"
