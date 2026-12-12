# HANZ — Handoff & runbook

**Host:** `HANZ` — Ryzen 5 5600X, 32 GB, RTX 3080 Ti 12 GB, Windows 11 Pro 10.0.26200.
**Tailnet:** `hanz` = **`100.91.105.67`**, unattended mode. NAS `nasty` = `100.83.67.9`, Mac = `100.85.120.21`.
**LAN (new house, since 2026-11-24):** Wi-Fi `casa-kali`, same Deco, so still `192.168.68.0/22`. HANZ is
`192.168.68.52` since 2026-12-08 (was `.57` — DHCP, **not reserved**, board item i15), `nasty` is `.20`. ⚠️ **HANZ's Wi-Fi is weak**: 40% signal, 1.5–6 MB/s,
300 ms pings under load (the 250 GB `F:` copy took 8 h). Cable it for any bulk transfer. Use the tailnet
name/IP only; never hardcode the LAN address.
**Not on the tailnet yet:** MacBook Air, Steam Deck.

---

## Current state — 2026-11-27

| | |
|---|---|
| Tailscale | ✅ 1.104.5, `--unattended` (comes up before login). Path to `nasty` is **direct** on the shared LAN |
| Ollama | ✅ 0.40.19, native Windows, `:11434`. Runs as boot task `\Homelab\Ollama serve` (AtStartup, S4U as `FDPC`) since 2026-11-30; tray Startup shortcut removed. ✅ **Proven by the 2026-12-09 reboot:** booted 10:08:48, Ollama up 10:09:07 in session 0, before any sign-in. Env (`OLLAMA_FLASH_ATTENTION=1`, `OLLAMA_KV_CACHE_TYPE=q8_0`, host, keep-alive) are user vars read by the task; `windows/ollama-env.ps1` now restarts the task, not the tray app |
| Ollama firewall | ✅ allow `100.64.0.0/10`, block RFC1918 — verified from `nasty`: tailnet `200`, LAN `000` |
| HANZ → NAS SSH | ✅ `ssh nasty@100.83.67.9` (Tailscale SSH). ACL is `check` mode → browser re-auth **several times a day**. **Owner decided 2026-11-30: switch to `accept` for own devices** (admin console, not done yet) |
| NAS → HANZ SSH | ✅ since 2026-11-30: `ssh FDPC@100.91.105.67` (or the LAN IP). ⚠️ The Windows account is **`FDPC`**, not NAndo (the profile folder is `C:\Users\NAndo`). OpenSSH Server, key-only, port 22 open only to `100.64.0.0/10` + `192.168.68.20`; NAS key `nasty->hanz` in `administrators_authorized_keys` |
| SVM | ✅ back on (verified 2026-11-30: `VirtualizationFirmwareEnabled=True`, hypervisor present) |
| WSL2 | ✅ `Ubuntu` starts (kernel 6.18.58). User `nando` (sudo) created 2026-11-30 and set as default in `/etc/wsl.conf` with systemd on. ⚠️ set its password: `wsl -u root passwd nando` |
| Broken-path cleanup | ✅ 2026-11-11 via `windows/30-cleanup.ps1` (see below) |
| Plex / Jellyfin | ✅ removed from HANZ (NAS is the only media server) |
| Pagefile | ✅ system-managed on `C:` (set 11-12, active since the move reboot) |
| Resizable BAR | ❌ still off on 2026-11-30 — BAR1 = 256 MiB. BIOS (Gigabyte): *Settings → IO Ports → Above 4G Decoding + Re-Size BAR*. Do it in the Bazzite BIOS visit |
| Ollama boot task / vJoy | ✅ `windows/40-week-setup.ps1` run elevated by the owner 2026-11-30: boot task registered and running, vJoy gone, sshd up (rows above) |
| Power plan | ✅ Balanced (the BIOS reset left it on Power saver; changed 2026-11-30) |
| GPU tuning | MSI Afterburner 4.6.6; AORUS ENGINE removed from Startup (shortcut in `HomelabCleanupBackup\startup-disabled`). Not finalised — see "GPU undervolt" |
| opencode | ✅ 1.2.15 → `ollama/qwen3:14b-32k` (`~/.config/opencode/opencode.json`; old config `.bak-20261130`) |
| AI front door (on `nasty`) | ✅ 12-04 Open WebUI https://nasty.tail7920e5.ts.net:8444 · ✅ 12-04 bot `/ask` `/think` `/new` `/ai` · ✅ 12-08 LiteLLM router `stacks/ai` (`127.0.0.1:4000`, not on the tailnet yet). All use this box's Ollama via the tailnet IP. Details: NAS HANDOFF "Pick up here — 2026-12-04" |
| `/ask` availability | ⏳ Fails whenever HANZ is off/asleep or the tailnet path breaks (12-08: path went via the `mia` DERP relay, then direct again). Proposed: CPU fallback model on `nasty` via LiteLLM (owner's OK pending), then sleep + Wake-on-LAN once cabled |
| NAS shares | ✅ 2026-12-09: *This PC → Network locations* has `nasty - Media`, `nasty - Roms`, `nasty - Downloads` → `\\192.168.68.20\<share>` (folders in `%APPDATA%\Microsoft\Windows\Network Shortcuts`). All three read-only on the NAS side. First open asks for the Samba login (`nasty` + its Samba password); tick "Remember my credentials" |
| Beszel agent | ⏳ not installed. The install was blocked for Claude by the permission check (admin + downloaded script). Owner runs it: see NAS HANDOFF 2026-12-09, then adds HANZ in Beszel (Add System, host `100.91.105.67`, port `45876`) |
| Sleep on AC | ✅ Never (sleep and hibernate = 0) |
| Ethernet / WoL | ⏸ deferred — **the NAS cannot wake this box** |
| Bazzite | ⏸ not installed; target disk is the 860 EVO (`O:`, empty) |

### Disks (2026-11-12, all SMART `Healthy`)

| Letter | Disk | Use |
|---|---|---|
| `C:` | HS-SSD-FUTURE Lite 2 TB | OS, `C:\Installs`, `C:\SteamLibrary`, `C:\XboxGames` |
| `G:` | AGI 1 TB `TerabithiaSSD` | `G:\SteamLibrary`, `G:\Games\GOG Games` |
| `F:` | 850 EVO 250 GB `chunkyboilives` | archive of an old system disk — **copied + verified on NAS 2026-11-25**. Owner is wiping it (11-25) for the airgapped Debian laptop |
| `O:` | 860 EVO M.2 500 GB `emdoctu` | empty, reserved for Bazzite |

Drives `E:`, `H:`, `I:`, `J:` were removed — anything referencing them is stale.

## Run order (Windows)

```powershell
# elevated — firewall first, so the listener is never LAN-exposed
powershell -ExecutionPolicy Bypass -File windows\10-ollama.ps1
# normal user — env vars, restarts Ollama
powershell -ExecutionPolicy Bypass -File windows\ollama-env.ps1
# elevated — dead-path cleanup. Report-only unless -Apply; backups + report in %USERPROFILE%\HomelabCleanupBackup
powershell -ExecutionPolicy Bypass -File windows\30-cleanup.ps1 [-Apply]
```

Verify from the NAS (expect a version, then `000` — substitute the **current** LAN IP after the move):

```bash
curl -s http://100.91.105.67:11434/api/version
curl -s -m 5 -o /dev/null -w '%{http_code}\n' http://<hanz-lan-ip>:11434/api/version
```

### Cleanup run 2026-11-11 (summary)

Report: `C:\Users\NAndo\HomelabCleanupBackup\report-20261111-122000.txt` (+ rerun `-122536`).
Removed dead `PYTHONHOME`, `NVM_SYMLINK`, 12 PATH entries; service `npggsvc`; 6 scheduled tasks;
fixed the Captures shell folder; 28 shortcuts repointed, 51 deleted; 10 uninstall entries repointed,
~53 removed; Plex + Jellyfin uninstalled (~8.7 GB); 703 firewall rules for missing programs removed
(CSV + `netsh` export kept for undo).

## Benchmarks

`python bench/bench.py <model>` appends to `bench/results.jsonl`. Run the **same
model, same script** on Bazzite before choosing the primary AI OS. Close games
and Apollo streams first — VRAM in use skews the result.

Windows baseline: `qwen3:14b` — **69 tok/s** gen, 10.2/12 GB VRAM, 100 % GPU (72 tok/s on driver 610.88, 11-29).

| Model (Windows, driver 610.88) | gen tok/s | VRAM | Notes |
|---|---|---|---|
| `qwen3:8b` | ~119 | 7.1 GB | fast path |
| `qwen3:14b` | ~72 | 10.1 GB | general default |
| `qwen2.5-coder:14b` | ~69 | 9.7 GB | quick code completions |
| `qwen3:30b` (MoE) | ~39 | 11.9 GB | partial CPU offload |
| `qwen3-coder:30b` (MoE) | ~35 | 11.0 GB | **recommended coding default** (12-04); stronger than the 14B coder |

Also installed: `nomic-embed-text` (Open WebUI document embeddings). Nothing locally is near frontier
(Opus-class) models; hardware tiers and costs were discussed 2026-11-30 (board item i86).

### GPU undervolt (2026-11-30, RTX 3080 Ti, Gigabyte) — not finalised

| `qwen3:14b` bench | tok/s | avg W | peak °C | avg MHz |
|---|---|---|---|---|
| Stock (370 W limit) | 72.2 | 332 | 82 | 1704 |
| Power limit 75 % (278 W) | 65.3 | 272 | 73 | 1165 |
| 75 % + curve 1800 MHz @ 875 mV | 64.2 | 274 | 74 | 1213 |

LLM inference is memory-bound and power-capped: at 75 % the core sits ~725 mV, below the curve's flat
point, so the curve does nothing for AI — only the power limit matters. The curve should help in games.
Next: try 85 %, game-test 20–30 min, then save profile 1 and enable apply-at-startup. ⚠️ The current
saved profile 1 is a broken early attempt (−250 offset) — overwrite it, don't load it.
Idle fan sits at ~60 % at 45 °C — consider a custom fan curve.

### Local models for agents

`qwen3:14b-32k` (built from `windows/qwen3-14b-32k.Modelfile`) and `qwen3:14b-16k`. The desktop holds ~1.6 GB
VRAM (dwm, Firefox, Steam), so 32k spills ~16 % to CPU: **~22 tok/s**; 16k is 100 % GPU, **~64 tok/s**.
Closing Firefox/Steam frees ~1 GB.

---

## ⚠️ Known open items

1. **SVM is off → no WSL** (see state table). Needed for the game-build toolchain below. BIOS:
   ✅ Fixed by 2026-11-30. For next time, the board is a Gigabyte X570 AORUS PRO WIFI:
   *Tweaker → Advanced CPU Settings → SVM Mode = Enabled* (the old "MSI / OC" path here was wrong).
2. **Ollama only runs after login.** Per-user tray app (Startup-folder shortcut). After a reboot — including
   Windows Update restarts, like the one on 2026-11-12 — remote AI is down until someone signs in. Fix:
   a Task Scheduler `ollama serve` at boot, and drop the tray app. Needed before the NAS router depends on HANZ.
   Ollama also **self-updates on restart** (API down ~60 s).
3. **`F:` archive → NAS.** ✅ Copied 2026-11-24/25 to `nasty:/srv/media/Archive/hanz-F/` (tar over Tailscale SSH,
   8 h 17 m on Wi-Fi, because WSL was down). **Verified:** the SHA-256 lists of all 195,348 files are identical.
   Lists: `nasty:/srv/media/Archive/hanz-F.sha256` and `%USERPROFILE%\HomelabCleanupBackup\F-*.sha256`.
   The owner said (11-25) they would wipe it after checking `F:\Blockchains` for wallet files; confirm it's done
   and that it went to the airgapped laptop.
4. **Steam libraries.** Steam was reinstalled at `C:\Program Files (x86)\Valve`; add `C:\SteamLibrary` and
   `G:\SteamLibrary` in Steam → Settings → Storage.
5. **Xbox / Store install location** → `C:` (Settings → System → Storage → *Where new content is saved*, and
   Xbox app → Settings → Install options → `C:\XboxGames`). `O:` will be wiped for Bazzite. Confirm it is done.
6. **vJoy device in Error state** (`vjoy 514` in the System log every boot). Reinstall vJoy if a game or
   DS4Windows setup needs it; otherwise uninstall it.
7. **Resizable BAR is off** (see state table). A gaming gain only; it does not affect Ollama.
8. **No Wake-on-LAN** until Ethernet is cabled. Sleep is already *Never* on AC.
9. **NAS → HANZ SSH**: Windows OpenSSH server + the NAS's key (the NAS has no keypair yet — see HOMELAB-NAS HANDOFF).
10. **Router on the NAS**: `stacks/ai/` (LiteLLM + Open WebUI) belongs in HOMELAB-NAS. Point it at `hanz:11434`.
11. **Ollama has no auth.** The firewall is the only control. Never route `:11434` through cloudflared;
    expose AI publicly, if ever, only via LiteLLM/Open WebUI with keys.
12. **Game builds → Steam Deck** (asked 2026-11-24, not started). Pick a language/engine first, then install the
    toolchain (needs WSL → item 1), and choose a transfer path: Steam Deck on the tailnet + `scp`/Syncthing, or
    the existing Samba share on `nasty` (see HOMELAB-NAS "Sharing a directory to the Steam Deck").
13. **Add the MacBook Air and the Steam Deck to Tailscale.** Neither is on the tailnet yet.

### Done in the 2026-11-24 → 27 session (rest is in the NAS handoff)

- Reconnected after the move: tailnet up, Ollama firewall re-verified from `nasty` (tailnet 200, LAN 000).
- `F:` archived to `nasty` and SHA-256 verified (item 3).
- NAS storage cleanup (AHS, old games, Switch/3DS ROM dedupe + consolidation, snapshot prune, 372 → 688 GiB
  free) — recorded in `nas/HANDOFF.md` on `nasty`, "Pick up here — 2026-11-27".

### Benign log noise (ignore)

- `DistributedCOM 10010`, `Firewall 2042 Config Read Failed`, `Downloaded Maps Manager 7023`.
- `Kernel-Boot 124 VSM not initialized` — only from before SVM was enabled (2026-11-09).
- `Kernel-Power 41` on 2026-11-09 21:46 — the hard power-off during the BIOS/SVM change, not a fault.
- `WindowsUpdateClient 20` `0x80246007` (NVIDIA/Logitech/LG driver downloads) — transient; WU retries.

## After the move — checklist ✅ done 2026-11-24

1. ✅ Signed in; Ollama up.
2. ✅ Wi-Fi `casa-kali`; `nasty` online, direct path.
3. ✅ `curl -s http://100.91.105.67:11434/api/version` from the NAS answers; LAN probe `000`.
4. ✅ Same `192.168.68.0/22` LAN (the Deco moved too) — nothing needed changing.
