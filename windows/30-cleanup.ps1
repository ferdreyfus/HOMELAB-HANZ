#Requires -RunAsAdministrator
<#
  HANZ cleanup after the 2026-07 drive removal (drive letters E, H, I, J gone;
  E:\Installs and old F:\Installs moved to C:\Installs; GOG games moved to G:\Games).

  REPORT ONLY by default. Nothing changes without -Apply.
      powershell -ExecutionPolicy Bypass -File windows\30-cleanup.ps1          # review
      powershell -ExecutionPolicy Bypass -File windows\30-cleanup.ps1 -Apply   # do it

  Run elevated from the account that owns the profile (HKCU must be NAndo's).
  Every run writes a report to %USERPROFILE%\HomelabCleanupBackup\. With -Apply,
  everything except Plex/Jellyfin data is backed up there first (see UNDO at the end).

  Sections:
    1 Environment + PATH entries pointing at missing folders
    2 Services whose binary is missing
    3 Non-Microsoft scheduled tasks whose program is missing
    4 Shell folders on missing drives (Captures -> Videos\Captures)
    5 Shortcuts: repoint moved targets, delete orphans
    6 Installed-apps entries: repoint moved, remove orphans
    7 Plex + Jellyfin: uninstall and delete data
    8 Firewall rules for programs that no longer exist (runs after 7)
    9 Report only: Steam, Store/Xbox apps on O:
#>
param([switch]$Apply)

$stamp  = Get-Date -Format 'yyyyMMdd-HHmmss'
$root   = Join-Path $env:USERPROFILE 'HomelabCleanupBackup'
$Backup = Join-Path $root $stamp
New-Item -ItemType Directory -Force $Backup | Out-Null
$Report = Join-Path $root "report-$stamp.txt"
function Say([string]$s) { Add-Content -LiteralPath $Report -Value $s -Encoding UTF8; Write-Host $s }
function Section([string]$s) { Say ''; Say "=== $s" }
function Act([string]$s, [scriptblock]$do) {
  if ($Apply) { try { & $do; Say "  DONE    $s" } catch { Say "  FAILED  $s :: $($_.Exception.Message)" } }
  else { Say "  WOULD   $s" }
}

Say "HANZ cleanup  $(Get-Date -Format s)  user=$env:USERNAME  mode=$(if ($Apply) {'APPLY'} else {'REPORT ONLY'})"
Say "Backup dir: $Backup"

# ---------- helpers ----------
function Expand([string]$p) { if ($p) { [Environment]::ExpandEnvironmentVariables($p.Trim().Trim('"')) } }
function Is-DrivePath([string]$p) { $p -match '^[A-Za-z]:\\' }
function Exists([string]$p) { $e = Expand $p; (-not (Is-DrivePath $e)) -or (Test-Path -LiteralPath $e) }
function Get-ExePath([string]$cmd) {
  if (-not $cmd) { return $null }
  # Expand env vars but keep the quotes: '"C:\Program Files\x.exe" /svc' must not become 'C:\Program'.
  $cmd = [Environment]::ExpandEnvironmentVariables($cmd.Trim())
  if ($cmd -match '^"([^"]+)"') { return $Matches[1] }
  if ($cmd -match '^(.+?\.(exe|bat|cmd|ps1|lnk|dll|com|des|ico))("|\s|,|$)') { return $Matches[1] }
  return ($cmd -split ' ')[0]
}
$MoveRoots = 'C:\Installs','G:\Games','F:\Games','C:\','F:\','G:\','C:\Program Files','C:\Program Files (x86)',
             'F:\Program Files (x86)','C:\SteamLibrary\steamapps\common','G:\SteamLibrary\steamapps\common'
# Returns @{ Old=<old root>; New=<new root> } so callers can rewrite every field sharing that prefix.
function Find-Moved([string]$path) {
  $path = Expand $path
  if (-not (Is-DrivePath $path)) { return $null }
  $parts = $path.Split('\') | Where-Object { $_ }
  for ($skip = 1; $skip -lt [Math]::Min(3, $parts.Count); $skip++) {
    $tail = $parts[$skip..($parts.Count - 1)] -join '\'
    foreach ($r in $MoveRoots) {
      $cand = Join-Path $r $tail
      if ($cand -ne $path -and (Test-Path -LiteralPath $cand)) {
        return @{ Old = $path.Substring(0, $path.Length - $tail.Length).TrimEnd('\'); New = $r.TrimEnd('\') }
      }
    }
  }
  return $null
}
function Swap([string]$s, $m) {
  if ($s -and $m) {
    $i = $s.IndexOf($m.Old, [StringComparison]::OrdinalIgnoreCase)
    if ($i -ge 0) { return $s.Substring(0, $i) + $m.New + $s.Substring($i + $m.Old.Length) }
  }
  return $s
}
function RegExport([string]$psPath, [string]$name) {
  $native = $psPath -replace '^HKCU:', 'HKCU' -replace '^HKLM:', 'HKLM' -replace '^Microsoft.PowerShell.Core\\Registry::', ''
  $file = Join-Path $Backup ("reg-" + ($name -replace '[^\w.-]', '_') + '.reg')
  reg.exe export $native $file /y | Out-Null
}

# ---------- 1. Environment ----------
Section '1. Environment variables and PATH'
$envKeys = [ordered]@{ User = 'HKCU:\Environment'; Machine = 'HKLM:\SYSTEM\CurrentControlSet\Control\Session Manager\Environment' }
foreach ($scope in $envKeys.Keys) {
  $kp = $envKeys[$scope]; $key = Get-Item $kp
  if ($Apply) { RegExport $kp "env-$scope" }
  foreach ($name in $key.GetValueNames()) {
    $raw  = [string]$key.GetValue($name, $null, 'DoNotExpandEnvironmentNames')
    $kind = $key.GetValueKind($name).ToString()
    if ($name -eq 'Path') {
      $parts = $raw -split ';' | Where-Object { $_ }
      $dead  = @($parts | Where-Object { -not (Exists $_) })
      foreach ($d in $dead) {
        Act "$scope PATH: remove $d" { }
      }
      if ($dead -and $Apply) {
        $new = ($parts | Where-Object { $dead -notcontains $_ }) -join ';'
        Set-ItemProperty -Path $kp -Name Path -Value $new -Type $kind   # keeps REG_EXPAND_SZ
      }
    } elseif ($name -ne 'PSModulePath') {
      $first = ((Expand $raw) -split ';')[0].Trim()
      if ((Is-DrivePath $first) -and -not (Test-Path -LiteralPath $first)) {
        Act "$scope env: remove $name = $raw" { Remove-ItemProperty -Path $kp -Name $name }
      }
    }
  }
}

# ---------- 2. Services ----------
Section '2. Services whose program is missing'
Get-CimInstance Win32_Service | ForEach-Object {
  $exe = Get-ExePath $_.PathName
  if ((Is-DrivePath $exe) -and -not (Test-Path -LiteralPath $exe)) {
    $svc = $_.Name
    if ($Apply) { RegExport "HKLM:\SYSTEM\CurrentControlSet\Services\$svc" "service-$svc" }
    Act "delete service '$svc' ($($_.DisplayName)) -> $exe" { sc.exe delete $svc | Out-Null }
  }
}

# ---------- 3. Scheduled tasks ----------
Section '3. Scheduled tasks whose program is missing (Microsoft tasks excluded)'
Get-ScheduledTask | Where-Object { $_.TaskPath -notlike '\Microsoft\*' } | ForEach-Object {
  $t = $_
  # Per-user paths (%localappdata% etc.) can only be judged for OUR tasks; another account's would expand into our profile.
  $me  = [Security.Principal.WindowsIdentity]::GetCurrent()
  $uid = [string]$t.Principal.UserId
  $ours = (-not $uid) -or $uid -eq $me.User.Value -or $uid -eq $env:USERNAME -or $uid -eq $me.Name -or $t.TaskName -match [regex]::Escape($me.User.Value)
  $otherSid = $t.TaskName -match 'S-1-5-21-[\d-]+' -and $t.TaskName -notmatch [regex]::Escape($me.User.Value)
  foreach ($a in @($t.Actions | Where-Object Execute)) {
    if (($otherSid -or -not $ours) -and $a.Execute -match '%(localappdata|appdata|userprofile)%') {
      Say "  SKIP    task $($t.TaskPath)$($t.TaskName) belongs to another account ($uid)"; break }
    $exe = Get-ExePath $a.Execute
    if ((Is-DrivePath $exe) -and -not (Test-Path -LiteralPath $exe)) {
      if ($Apply) { Export-ScheduledTask -TaskName $t.TaskName -TaskPath $t.TaskPath |
                    Set-Content -LiteralPath (Join-Path $Backup ("task-" + ($t.TaskName -replace '[^\w.-]', '_') + '.xml')) -Encoding Unicode }
      Act "delete task $($t.TaskPath)$($t.TaskName) -> $($a.Execute)" {
        Unregister-ScheduledTask -TaskName $t.TaskName -TaskPath $t.TaskPath -Confirm:$false }
      break
    }
  }
}

# ---------- 4. Shell folders ----------
Section '4. Shell folders on missing paths'
$usfPath = 'HKCU:\Software\Microsoft\Windows\CurrentVersion\Explorer\User Shell Folders'
$defaults = @{ '{EDC0FE71-98D8-4F4A-B920-C8DC133CB165}' = '%USERPROFILE%\Videos\Captures' }   # Captures (Game Bar)
$usf = Get-ItemProperty $usfPath
foreach ($p in $usf.PSObject.Properties | Where-Object { $_.Name -notlike 'PS*' }) {
  $val = Expand $p.Value
  if ((Is-DrivePath $val) -and -not (Test-Path -LiteralPath $val)) {
    if ($defaults.ContainsKey($p.Name)) {
      $to = $defaults[$p.Name]
      if ($Apply) { RegExport $usfPath 'user-shell-folders' }
      Act "shell folder $($p.Name): $val -> $to" {
        New-Item -ItemType Directory -Force (Expand $to) | Out-Null
        Set-ItemProperty -Path $usfPath -Name $p.Name -Value $to -Type ExpandString
        Set-ItemProperty -Path 'HKCU:\Software\Microsoft\Windows\CurrentVersion\Explorer\Shell Folders' -Name $p.Name -Value (Expand $to)
      }
    } else { Say "  MANUAL  shell folder $($p.Name) -> $val (no known default)" }
  }
}

# ---------- 5. Shortcuts ----------
Section '5. Shortcuts'
$sh = New-Object -ComObject WScript.Shell
$lnkDirs = @("$env:APPDATA\Microsoft\Windows\Start Menu", "$env:ProgramData\Microsoft\Windows\Start Menu",
             [Environment]::GetFolderPath('Desktop'), "$env:PUBLIC\Desktop",
             "$env:APPDATA\Microsoft\Internet Explorer\Quick Launch\User Pinned")
$lnkFix = 0; $lnkDel = 0
foreach ($dir in $lnkDirs) {
  Get-ChildItem -LiteralPath $dir -Recurse -Filter *.lnk -Force -ErrorAction SilentlyContinue | ForEach-Object {
    $f = $_.FullName
    try { $lnk = $sh.CreateShortcut($f) } catch { return }
    $t = $lnk.TargetPath
    if (-not (Is-DrivePath $t) -or (Test-Path -LiteralPath $t)) { return }
    $short = $f.Replace($env:USERPROFILE, '~').Replace($env:ProgramData, '%ProgramData%')
    if ($Apply) {
      $dest = Join-Path $Backup ('shortcuts\' + ($f -replace ':', ''))
      New-Item -ItemType Directory -Force (Split-Path $dest) | Out-Null
      Copy-Item -LiteralPath $f -Destination $dest -Force
    }
    $m = Find-Moved $t
    if ($m) {
      $lnkFix++
      Act "repoint $short  ($t -> $(Swap $t $m))" {
        $lnk.TargetPath = Swap $t $m
        $lnk.WorkingDirectory = Swap $lnk.WorkingDirectory $m
        $lnk.IconLocation = Swap $lnk.IconLocation $m
        $lnk.Save()
      }
    } else {
      $lnkDel++
      Act "delete  $short  (target gone: $t)" { Remove-Item -LiteralPath $f -Force }
    }
  }
}
Say "  -- shortcuts: $lnkFix to repoint, $lnkDel to delete"

# ---------- 6. Installed-apps entries ----------
Section '6. Installed-apps entries (Settings > Apps)'
$uninstallRoots = 'HKLM:\Software\Microsoft\Windows\CurrentVersion\Uninstall',
                  'HKLM:\Software\WOW6432Node\Microsoft\Windows\CurrentVersion\Uninstall',
                  'HKCU:\Software\Microsoft\Windows\CurrentVersion\Uninstall'
$msiManual = @()
foreach ($ur in $uninstallRoots) {
  Get-ChildItem $ur -ErrorAction SilentlyContinue | ForEach-Object {
    $k = $_; $p = Get-ItemProperty $k.PSPath
    if (-not $p.DisplayName -or $p.SystemComponent -eq 1) { return }
    if ($p.DisplayName -match '\bPlex\b|Jellyfin') { return }   # section 7 owns these
    $isMsi = ($p.WindowsInstaller -eq 1) -or ($p.UninstallString -match 'msiexec')
    $refs = @($p.InstallLocation)
    if (-not $isMsi) { $refs += Get-ExePath $p.UninstallString }
    $refs += Get-ExePath (($p.DisplayIcon -split ',')[0])
    $refs = @($refs | ForEach-Object { Expand $_ } | Where-Object { Is-DrivePath $_ } | ForEach-Object { $_.TrimEnd('\') } | Select-Object -Unique)
    if (-not $refs -or ($refs | Where-Object { Test-Path -LiteralPath $_ })) { return }   # nothing to judge, or still alive
    $m = $null; foreach ($r in $refs) { if (-not $m) { $m = Find-Moved $r } }
    if ($m) {
      if ($Apply) { RegExport $k.PSPath "app-$($k.PSChildName)" }
      Act "repoint '$($p.DisplayName)'  ($($m.Old) -> $($m.New))" {
        foreach ($field in 'InstallLocation','UninstallString','QuietUninstallString','DisplayIcon') {
          $v = $p.$field
          if ($v) { Set-ItemProperty -LiteralPath $k.PSPath -Name $field -Value (Swap $v $m) }
        }
      }
    } elseif ($isMsi) {
      $msiManual += $p.DisplayName
      Act "msiexec /x '$($p.DisplayName)' $($k.PSChildName) (files gone; MSI remove keeps Windows Installer consistent)" {
        $proc = Start-Process msiexec.exe -ArgumentList "/x $($k.PSChildName) /qn /norestart" -Wait -PassThru
        if ($proc.ExitCode -eq 1612) {   # install source gone: Windows Installer cannot run the uninstall
          RegExport $k.PSPath "app-$($k.PSChildName)"
          Remove-Item -LiteralPath $k.PSPath -Recurse -Force
          Say "          msiexec 1612 (source gone) -> removed the Apps-list entry instead"
        } elseif ($proc.ExitCode -notin 0, 1605, 3010) { throw "msiexec exit $($proc.ExitCode) - remove via Settings > Apps" }
      }
    } else {
      if ($Apply) { RegExport $k.PSPath "app-$($k.PSChildName)" }
      Act "remove entry '$($p.DisplayName)'  (gone: $($refs -join ' | '))" { Remove-Item -LiteralPath $k.PSPath -Recurse -Force }
    }
  }
}

# ---------- 7. Plex + Jellyfin ----------
Section '7. Plex and Jellyfin (the NAS serves these now)'
foreach ($ur in $uninstallRoots) {
  Get-ChildItem $ur -ErrorAction SilentlyContinue | ForEach-Object {
    $p = Get-ItemProperty $_.PSPath
    if ($p.DisplayName -notmatch '\bPlex\b|Jellyfin') { return }
    $u = if ($p.QuietUninstallString) { $p.QuietUninstallString }
         elseif ($p.UninstallString -match 'msiexec') { "msiexec.exe /x $($_.PSChildName) /qn /norestart" }
         elseif ($p.UninstallString -match '/uninstall') { "$($p.UninstallString) /quiet" }
         else { "$($p.UninstallString) /S" }
    Act "uninstall '$($p.DisplayName)' $($p.DisplayVersion) :: $u" {
      Get-Process | Where-Object { $_.ProcessName -match 'Plex|Jellyfin' } | Stop-Process -Force -ErrorAction SilentlyContinue
      $exe = Get-ExePath $u; $argl = (Expand $u).Substring((Expand $u).IndexOf($exe) + $exe.Length).Trim().TrimStart('"').Trim()
      Start-Process -FilePath $exe -ArgumentList $argl -Wait
    }
  }
}
foreach ($rk in 'HKCU:\Software\Microsoft\Windows\CurrentVersion\Run','HKLM:\Software\Microsoft\Windows\CurrentVersion\Run','HKLM:\Software\WOW6432Node\Microsoft\Windows\CurrentVersion\Run') {
  $props = Get-ItemProperty $rk -ErrorAction SilentlyContinue
  if ($props) { $props.PSObject.Properties | Where-Object { $_.Name -match 'Plex|Jellyfin' } | ForEach-Object {
    $n = $_.Name; Act "remove autostart '$n' from $rk" { Remove-ItemProperty -Path $rk -Name $n } } }
}
$plexDirs = "$env:LOCALAPPDATA\Plex Media Server", "$env:LOCALAPPDATA\Plex", "$env:ProgramFiles\Plex", "${env:ProgramFiles(x86)}\Plex",
            'C:\Jellyfin', "$env:ProgramData\Jellyfin", "$env:LOCALAPPDATA\jellyfin", "$env:ProgramFiles\Jellyfin", "$env:APPDATA\Jellyfin"
foreach ($d in $plexDirs) {
  if (Test-Path -LiteralPath $d) {
    $gb = (Get-ChildItem -LiteralPath $d -Recurse -Force -File -ErrorAction SilentlyContinue | Measure-Object Length -Sum).Sum / 1GB
    Act ("delete folder {0}  ({1:N2} GB, NOT backed up)" -f $d, $gb) { Remove-Item -LiteralPath $d -Recurse -Force }
  }
}
foreach ($rk in 'HKCU:\Software\Plex, Inc.', 'HKLM:\Software\Jellyfin', 'HKLM:\Software\WOW6432Node\Jellyfin') {
  if (Test-Path $rk) { Act "delete registry $rk" { Remove-Item -LiteralPath $rk -Recurse -Force } }
}

# ---------- 8. Firewall ----------
Section '8. Firewall rules for programs that no longer exist (built-in Windows rules excluded)'
$filters = @{}; Get-NetFirewallApplicationFilter -All -PolicyStore PersistentStore | ForEach-Object { $filters[$_.InstanceID] = $_.Program }
$deadRules = Get-NetFirewallRule -PolicyStore PersistentStore | Where-Object {
  $prog = $filters[$_.Name]
  ($_.Group -notlike '@*') -and $prog -and (Is-DrivePath (Expand $prog)) -and -not (Test-Path -LiteralPath (Expand $prog))
}
$deadRules | ForEach-Object { [pscustomobject]@{ Name = $_.Name; DisplayName = $_.DisplayName; Direction = $_.Direction; Action = $_.Action; Program = $filters[$_.Name] } } |
  Export-Csv -LiteralPath (Join-Path $root "firewall-dead-$stamp.csv") -NoTypeInformation -Encoding UTF8
$byDrive = $deadRules | Group-Object { (Expand $filters[$_.Name]).Substring(0, 1).ToUpper() } | ForEach-Object { "$($_.Name):$($_.Count)" }
Say "  $(@($deadRules).Count) rules (by drive: $($byDrive -join ' ')). Full list: $root\firewall-dead-$stamp.csv"
$deadRules | Group-Object DisplayName | Sort-Object Count -Descending | ForEach-Object { Say ("    {0,3}x {1}" -f $_.Count, $_.Name) }
if ($deadRules) {
  if ($Apply) { netsh advfirewall export (Join-Path $Backup 'firewall-policy.wfw') | Out-Null }
  Act "remove $(@($deadRules).Count) firewall rules" { $deadRules | Remove-NetFirewallRule }
}

# ---------- 9. Report only ----------
Section '9. For you to check (no changes made)'
$steam = Get-ItemProperty HKCU:\Software\Valve\Steam -ErrorAction SilentlyContinue
Say "  Steam exe: $($steam.SteamExe)  exists=$(Test-Path -LiteralPath ($steam.SteamExe -replace '/','\'))"
$vdf = Join-Path ($steam.SteamPath -replace '/','\') 'steamapps\libraryfolders.vdf'
if (Test-Path -LiteralPath $vdf) { Select-String -LiteralPath $vdf -Pattern '"path"' | ForEach-Object { Say "  Steam library: $($_.Line.Trim())" } }
Say '  Steam libraries on disk: C:\SteamLibrary, G:\SteamLibrary  (add any missing via Steam > Settings > Storage)'
$onO = Get-AppxPackage -AllUsers -ErrorAction SilentlyContinue | Where-Object { $_.InstallLocation -like 'O:\*' }
Say "  Store/Xbox apps installed on O: : $(@($onO).Count)"
$onO | ForEach-Object { Say "    $($_.Name)  $($_.InstallLocation)" }
foreach ($d in 'O:\XboxGames','O:\Program Files','O:\WindowsApps') {
  if (Test-Path -LiteralPath $d) {
    $gb = (Get-ChildItem -LiteralPath $d -Recurse -Force -File -ErrorAction SilentlyContinue | Measure-Object Length -Sum).Sum / 1GB
    Say ("  {0}: {1:N2} GB" -f $d, $gb)
  }
}

Section 'UNDO'
Say "  Registry:  double-click / reg import any $Backup\reg-*.reg"
Say "  Tasks:     Register-ScheduledTask -Xml (Get-Content $Backup\task-<name>.xml -Raw) -TaskName <name>"
Say "  Shortcuts: copies under $Backup\shortcuts\ (original paths, colon removed)"
Say "  Firewall:  netsh advfirewall import `"$Backup\firewall-policy.wfw`"  (replaces the WHOLE policy)"
Say "  Plex/Jellyfin data is not backed up by design."
Say ''
Say "Report: $Report"
