# Q-HEN (Android 15 on PlayStation Portal) — Windows / WSL2 field notes + scripts

A practical, **field-tested on Windows 11 + WSL2** companion to
[TheOfficialFloW/Q-HEN](https://github.com/TheOfficialFloW/Q-HEN) and
[milh0usec/psportal-6.0.0-root](https://github.com/milh0usec/psportal-6.0.0-root).
The upstream README assumes a native Linux host. This repo documents what actually happens when the
host is a Windows PC: build in **WSL2 (Ubuntu 24.04)**, serve the proxy from WSL, and drive the Portal
from **Windows `adb.exe`** over USB.

Verified end-to-end on a **CFI-Y1001, firmware 6.0.0 (`6.0.0-20250929.r11-rel`)**:
build → proxy → jailbreak `SHELL_OK` → root ADB → 8.0.0 PUP decrypt → bootloader unlock → Android 15
GSI sideload → PPSSPP with a ROM.

> 👉 **New here? Start with [docs/STEP-BY-STEP.md](docs/STEP-BY-STEP.md)** — a numbered walkthrough
> (Step 1 … 14) that says where to run each command (PC / WSL / Portal) and ends every step with a
> *"You should see"* checkpoint. This README is the summary + findings; the step-by-step is what to
> actually do, in order.

> ⚠️ **No warranty, real brick risk.** Q-HEN has no EDL/firehose recovery. Never flash or erase
> `vbmeta`, `init_boot`, `recovery`, `boot`, `vendor_boot`, `dtbo`, `vendor`, `abl`, `xbl`, `tz`,
> `super`, `misc`. Only `system`/`vbmeta_system` (both slots), `userdata`, `cache` are safe once Q-HEN
> is installed on the same base firmware. Unlocking wipes the device and permanently shows
> *“Your device has loaded a different operating system”*. **Never let the Portal join unproxied
> Wi-Fi** (or take a system update) until Android 15 is installed. Never factory-reset mid-process.

## What's here

```
README.md                  this guide + every gotcha we hit on Windows
docs/STEP-BY-STEP.md       numbered walkthrough (Step 1..14) with "You should see" checkpoints
docs/WINDOWS-FINDINGS.md   the details behind each finding (with evidence/commands)
docs/PORTAL-TO-OBS.md      mirror the Portal into OBS (scrcpy) / use it as a second monitor (spacedesk)
scripts/wsl/               bash helpers (run inside WSL Ubuntu 24.04)
scripts/windows/           PowerShell helpers (run on Windows)
```

## Prerequisites

| Item | Notes |
| :--- | :--- |
| Portal | `CFI-Y1000/Y1001/Y1016`, firmware ≤ 7.3.0 (6.0.0 tested) |
| Windows 11 22H2+ (22621+) | with **WSL2** (WSL ≥ 3.0, `networkingMode=mirrored` is the default) |
| WSL distro | **Ubuntu 24.04** — *not* 20.04 (old mitmproxy 4.0.4 without `--emudhra`, old clang) |
| `adb` on Windows | e.g. `platform-tools` (this guide uses `C:\platform-tools\adb.exe`) |
| 7-Zip on Windows | PSP ROM archives are often 7-Zip inside despite a `.zip` name |
| Wired Ethernet on the PC | No Wi-Fi adapter needed: use `qhen_serve --proxy` (proxy mode) |
| USB-C cable + charger | for recovery sideload and to keep the Portal powered during unlock |

## TL;DR runbook (Windows host)

```powershell
# 1. One-time toolchain inside WSL (Ubuntu 24.04) — ~15 min
wsl -d Ubuntu-24.04 -u root -- bash scripts/wsl/00-apt.sh          # apt packages (as root)
wsl -d Ubuntu-24.04 -u root -- bash scripts/wsl/01-mitmproxy.sh    # mitmproxy 12.3.1 -> /usr/bin
wsl -d Ubuntu-24.04      -- bash scripts/wsl/02-android-sdk.sh     # SDK 34 + NDK 26.3.11579264
wsl -d Ubuntu-24.04      -- bash scripts/wsl/03-rust.sh            # rustup + 2 targets
wsl -d Ubuntu-24.04      -- bash scripts/wsl/06-adbport.sh         # ANDROID_ADB_SERVER_PORT=5038
wsl -d Ubuntu-24.04      -- bash scripts/wsl/07-clone.sh           # Q-HEN + psportal-6.0.0-root
wsl -d Ubuntu-24.04      -- bash scripts/wsl/04-build.sh           # cargo fetch + make -j
wsl -d Ubuntu-24.04      -- bash scripts/wsl/05-stage-exploit.sh   # stage www_fw73 + inject adbkey

# 2. Firewall (once, ELEVATED): Hyper-V firewall + Windows Firewall, TCP 8080 from the LAN
powershell -ExecutionPolicy Bypass -File scripts\windows\allow-qhen-8080.ps1

# 3. Serve (keep running) — prints the address to type into the Portal
wsl -d Ubuntu-24.04 -- bash /home/<wsluser>/qhen-serve.sh
#   [+] Configure HTTP proxy on Portal: <HOST_IP>:8080
```

Then: point the Portal at the proxy → Jailbreak → `SHELL_OK` → root adb → decrypt → unlock → build
GSI → sideload from Windows. The full walkthrough with checkpoints is
[docs/STEP-BY-STEP.md](docs/STEP-BY-STEP.md); raw evidence/commands are in
[docs/WINDOWS-FINDINGS.md](docs/WINDOWS-FINDINGS.md).

## The Windows-specific findings (the point of this repo)

| # | Finding | Fix / workaround |
| :- | :--- | :--- |
| 1 | **WSL uses `mirrored` networking** now → the distro shares the Windows LAN IP; `hostname -I` in WSL equals the PC's LAN IP. | `qhen_serve --proxy` prints the right address; no portproxy needed. |
| 2 | **Windows `adb.exe` owns `127.0.0.1:5037`**. In mirrored networking the Linux `adb` can't bind 5037 → `adb start-server` **hangs** (EADDRINUSE retry loop). | Export `ANDROID_ADB_SERVER_PORT=5038` in `~/.bashrc` **and** in every non-interactive script (`bash -lc` does not load `.bashrc` for non-interactive shells). |
| 3 | **WSL Hyper-V firewall defaults to `Block` inbound** (and Windows Defender Firewall is on too). Nothing outside WSL can reach `:8080` — the Portal gets no reply. | Add a Hyper-V rule (`New-NetFirewallHyperVRule`, `-VMCreatorId {40E0AC32-46A5-438A-A0B2-2B479E8F2E90}`) **and** a normal inbound rule, both LAN-scoped. `scripts/windows/allow-qhen-8080.ps1`. |
| 4 | **You can't probe it from the PC**: `Test-NetConnection <host-ip> -Port 8080` fails in mirrored mode — even for ports that already have allow rules (host→WSL loopback relay isn't wired). | Don't trust that probe; verify from the Portal. |
| 5 | **`Set Up Manually` lives at the bottom of the Portal's Wi-Fi list**, not inside the SSID screen — and tapping an SSID auto-connects with **no** proxy fields. | Scroll past the scanned SSIDs → `+ Set Up Manually` → SSID / WPA2-PSK / password → IP+Security Automatic → Proxy `Use` → `<HOST_IP>`:`8080`. With `Proxy = Use` the form grows two rows, so the confirm button (Save/Connect/Done) is below the fold: dismiss the keyboard and scroll. Back = discard (harmless, just redo). |
| 6 | **adb over USB needs three things on the Android 15 GSI**: Developer options → USB debugging ON; Quick Settings **“USB Hub” tile → `USB-C`** (it defaults to `DualSense` = host mode, PC sees nothing); accept the RSA prompt. | `USB\VID_18D1&PID_4E11` appears; `adb devices` → `device product:bengal_515 model:PlayStation_Portal`. |
| 7 | **`adb push` of big files silently truncates** over this USB link: 141 MB printed `1 file pushed` but landed as 364 KB (a 50 MB file was fine). | Push ≤ 45 MB parts to `/data/local/tmp`, append on-device to `/sdcard/...`, then `md5sum`. `scripts/windows/push-large-file.ps1` (same logic in `scripts/wsl/`). |
| 8 | **PSP “.zip” downloads are often 7-Zip** inside (`Type = 7z`, LZMA2). | `7z x file.zip -o<dir>`; `scripts/windows/extract-rom.ps1`. |
| 9 | **PPSSPP**: install from the **Play Store** (the GSI has GMS). An F-Droid APK can't update a Play-signed install (`INSTALL_FAILED_UPDATE_INCOMPATIBLE`). Turn off the touch overlay via `/sdcard/PSP/SYSTEM/ppsspp.ini` → `[Control] ShowTouchControls = False`; the built-in DualSense only feeds games when the **USB Hub tile is back on `DualSense`** (which drops USB adb). | `scripts/windows/disable-ppsspp-touch.ps1` or PPSSPP → Settings → Controls → On-screen touch controls. |
| 10 | **Windows and WSL usernames can differ** (e.g. `C:\Users\<WINDOWS_USER>` vs WSL user `<WSL_USER>`). | Use `$env:USERPROFILE` / `~`, never hardcoded paths. |
| 11 | **The default WSL distro may be an old Ubuntu** (20.04: mitmproxy 4.0.4 without `--emudhra`, clang 10, glibc 2.31). | Use a fresh `Ubuntu-24.04`; leave the old distro alone. |
| 12 | **Upstream Q-HEN moved its build outputs into `build/`** (commit `ee3b3bf` "…use build dir."): `build/host/qhen_serve`, `build/host/qhen_ota_build`, `build/host/qhen_validate`, `build/android/qhen_unlock`, `build/android/qhen_pup_decrypt`, `build/android/qhen_init`, `build/android/qhen_unlock_init`. Older revisions kept them beside the crates (`host/qhen_serve/qhen_serve`, …) — anything that hard-codes the old paths breaks (issue #1). | `scripts/wsl/_qhen_bin.sh` resolves both layouts; `04-build.sh`, `qhen-serve.sh`, `10-decrypt.sh`, `11-unlock-dryrun.sh`, `12-build-gsi.sh` all use it. |
| 13 | **A GMS GSI isn't Play Protect certified** → *“Device isn't Play Protect certified”* in the Play Store / Google sign-in, because the Portal's fingerprint isn't in Google's OEM database. | Register this install's **decimal GSF Android ID** at <https://www.google.com/android/uncertified/> (root adb → `Checkin.xml`), then force a check-in + drop the compliance caches: `scripts/windows/register-play-protect.ps1` (then `-Apply`). Survives `fastboot flash system` / slot reflashes; a **factory reset mints a new ID** → register again. |
| 14 | **Authorizing adb on a freshly flashed GSI**: the Portal still advertised its old Wi-Fi transport (`adb-<SERIAL>  _adb._tcp  <PORTAL_IP>:5555`) but stayed **`unauthorized`** — `failed to authenticate` with *both* the Windows key and the WSL key (fresh userdata ⇒ empty `adb_keys`), while with the USB Hub tile on `USB-C` Windows enumerated **`USB\VID_18D1&PID_4EE1` = WPD/MTP only** (no ADB interface → the *Allow USB debugging?* dialog can never appear). | `Developer options → USB debugging` **off → on**, then **re-plug the USB-C cable**: the Portal re-enumerates as `USB\VID_18D1&PID_4E11` and `adb devices` shows `<SERIAL> device product:bengal_515 model:PlayStation_Portal` (answer the RSA prompt once). `adb disconnect <PORTAL_IP>:5555` to drop the stale TCP transport first. `register-play-protect.ps1` detects the serial itself and re-issues `adb connect` when `adb root` kills a Wi-Fi transport. |

## Scripts

### `scripts/wsl/` (inside WSL Ubuntu 24.04)

| Script | What it does |
| :--- | :--- |
| `00-apt.sh` | apt prerequisites from the Q-HEN README (run as root) |
| `01-mitmproxy.sh` | installs mitmproxy 12.3.1 into `/usr/bin` (has `--emudhra`) |
| `02-android-sdk.sh` | Android SDK: `build-tools;34.0.0`, `platforms;android-34`, `ndk;26.3.11579264` |
| `03-rust.sh` | rustup + `aarch64-linux-android` + `aarch64-unknown-linux-musl` |
| `04-build.sh` | `cargo fetch --locked` + `make -j$(nproc)` in `~/Q-HEN`; prints each artifact's resolved path (handles both `build/host`+`build/android` and the old in-tree layout) |
| `_qhen_bin.sh` | helper: `qhen_bin <name>` resolves a Q-HEN binary across both layouts |
| `05-stage-exploit.sh` | `stage_fw73_variant(with_apk=False)` + inject `~/.android/adbkey.pub`, apply the `ro.debuggable` patch |
| `06-adbport.sh` | adds `ANDROID_ADB_SERVER_PORT=5038` + `ANDROID_HOME` to `~/.bashrc` |
| `07-clone.sh` | clones Q-HEN + `psportal-6.0.0-root` into `$HOME` |
| `qhen-serve.sh` | runs `qhen_serve --proxy --web-dir …/build/www_fw73` (prints `<HOST_IP>:8080`) |
| `10-decrypt.sh` | pushes `qhen_pup_decrypt`, decrypts the 8.0.0 PUP on-device, pulls the `.zip` |
| `11-unlock-dryrun.sh` | read-only preflight: `qhen_unlock --install --dry-run` |
| `11-unlock.sh` | the destructive `qhen_unlock --install` (bootloader unlock, 3 reboots) |
| `12-build-gsi.sh` | `qhen_ota_build --gsi -i …8.0.0.zip -o …_gsi.zip` |

The adb scripts (`10-decrypt.sh`, `11-unlock*.sh`) read the Portal address from the `PORTAL_IP` env var
and abort if it is unset — set it to the address `qhen_serve` prints for the Portal, e.g.
`PORTAL_IP=<PORTAL_IP> bash scripts/wsl/10-decrypt.sh`.

### `scripts/windows/` (PowerShell on the PC)

| Script | What it does |
| :--- | :--- |
| `allow-qhen-8080.ps1` | **Run elevated.** Adds the Hyper-V firewall rule + Windows Firewall rule for TCP 8080, LAN-scoped |
| `remove-qhen-8080.ps1` | **Run elevated.** Removes both rules |
| `sideload-gsi.ps1` | Copies the GSI zip from the WSL path and runs `adb.exe sideload` (device must be in recovery → *Apply update from ADB*) |
| `push-large-file.ps1` | The chunked large-file push (≤45 MB parts → `/data/local/tmp` → append on device → `md5sum` verify) |
| `extract-rom.ps1` | Extracts a (possibly 7-Zip-disguised-as-zip) ROM archive |
| `disable-ppsspp-touch.ps1` | Writes `[Control] ShowTouchControls = False` into `/sdcard/PSP/SYSTEM/ppsspp.ini` |
| `register-play-protect.ps1` | Fixes *“Device isn't Play Protect certified”*: reads the decimal GSF Android ID over root adb, copies it + opens the uncertified page; `-Apply` forces the GMS check-in and clears the compliance caches |
| `portal-to-obs.ps1` | Mirrors the Portal into OBS: starts scrcpy with a stable window title (`Portal`, 1920×1080@60, opus audio) for OBS **Window Capture** (WGC); `-Wifi` uses Wi-Fi adb so the DualSense tile keeps working — see [docs/PORTAL-TO-OBS.md](docs/PORTAL-TO-OBS.md) |
| `obs-add-portal-source.ps1` | Optional: creates/updates the OBS **Window Capture** source `Portal (scrcpy)` (WGC, bound to `Portal:SDL_app:scrcpy.exe`) over obs-websocket v5 — needs *Tools → WebSocket Server Settings → Enable* |
| `portal-obs-watch.ps1` | Keeps the mirror alive across **USB unplug/replug**: scrcpy doesn't reconnect (it lingers window-less → OBS goes black, which looks like "my source is gone"). Polls adb, relaunches `portal-to-obs.ps1` when the Portal returns, then re-registers the OBS source *only* if `obs-verify-portal.ps1` says it's black/missing. `-IntervalSec`, `-Wifi`, `-Serial`, `-NoAudio`, `-Once` |
| `obs-verify-portal.ps1` | Proves OBS is really rendering the mirror: screenshots the OBS source over obs-websocket **and** the Portal over adb, prints `mean luma` / `non-black %` for both and names the culprit (OBS-bright = fine, OBS-black + Portal-bright = minimized window / dead HWND, both black = Portal asleep). Exit 0/1 |

Leave a `scripts/windows/config.ps1` (see `config.example.ps1`) pointing at your `adb.exe`, WSL distro
name and WSL user; or set `$env:ADB`, `$env:WSL_DISTRO`, `$env:WSL_USER`.

## Credits

- [TheOfficialFloW/Q-HEN](https://github.com/TheOfficialFloW/Q-HEN) — Android 15 GSI, unlock, patched recovery
- [milh0usec/psportal-6.0.0-root](https://github.com/milh0usec/psportal-6.0.0-root) — temporary-root chain
- [Sy1ens/qLiteOut](https://codeberg.org/Sy1ens/qLiteOut) — original ESP32/hotspot chain
- [mhzsajan/psportaljb](https://github.com/mhzsajan/psportaljb) — the field-tested guide that documented `Set Up Manually` and the USB Hub tile quirk
- [hrydgard/ppsspp](https://github.com/hrydgard/ppsspp)

Not affiliated with Sony Interactive Entertainment. Use at your own risk on hardware you own.

## License

MIT — see [LICENSE](LICENSE).

