# Windows / WSL2 full runbook + findings

Everything below was run on **Windows 11 (22621) + WSL 3.0.5 (`Ubuntu-24.04`, WSL2, `mirrored`
networking)** with a **CFI-Y1001 on 6.0.0 `6.0.0-20250929.r11-rel`**, wired Ethernet on the PC, no
Wi-Fi adapter. Placeholders in examples: `<WSL_USER>`, `<WINDOWS_USER>`, `<HOST_IP>` (the PC's LAN
IP, same as `hostname -I` in WSL), `<PORTAL_IP>` (the Portal's LAN IP), `<SSID>`, `<SERIAL>` (adb
serial). `adb` on Windows lived at `C:\platform-tools\adb.exe`.

## Phase 1 — toolchain + build inside WSL (Ubuntu 24.04)

Run from the repo's `scripts/wsl/` folder. Root is needed for apt; the SDK/rust steps must run as your
user (they install to `~`).

```bash
wsl -d Ubuntu-24.04 -u root -- bash 00-apt.sh         # ~2 min
wsl -d Ubuntu-24.04 -u root -- bash 01-mitmproxy.sh   # installs mitmproxy 12.3.1 (--emudhra) to /usr/bin
wsl -d Ubuntu-24.04      -- bash 02-android-sdk.sh    # SDK 34 + NDK 26.3.11579264 (~2.4 GB)
wsl -d Ubuntu-24.04      -- bash 03-rust.sh           # rust 1.101 + aarch64-linux-android + musl target
wsl -d Ubuntu-24.04      -- bash 06-adbport.sh        # exports ANDROID_ADB_SERVER_PORT=5038 (+ANDROID_HOME)
wsl -d Ubuntu-24.04      -- bash 07-clone.sh          # ~/Q-HEN, ~/psportal-6.0.0-root
wsl -d Ubuntu-24.04      -- bash 04-build.sh          # cargo fetch --locked && make -j$(nproc)  (~5 min, 24 cores)
wsl -d Ubuntu-24.04      -- bash 05-stage-exploit.sh  # stages ~/psportal-6.0.0-root/build/www_fw73 + adbkey
```

Expected artifacts after `04-build.sh` — upstream commit `ee3b3bf` (*"Fix instructions and use build
dir."*) moved the outputs into `build/`:

```
build/host/qhen_serve        build/host/qhen_ota_build      build/host/qhen_validate
build/android/qhen_unlock    build/android/qhen_pup_decrypt
build/android/qhen_init      build/android/qhen_unlock_init
android/apps/qhen_app/QHen.apk (+4 overlay apks)   android/qhen_kmod/build/bengal/qhen.ko
```

Older Q-HEN revisions keep the same binaries next to their crates (`host/qhen_serve/qhen_serve`,
`android/qhen_unlock/qhen_unlock`, …). `scripts/wsl/_qhen_bin.sh` resolves **both** layouts, and
`04-build.sh` prints where each artifact actually ended up.

`05-stage-exploit.sh` output ends with `staged …/www_fw73 (fw73 DEX 49460 B, local adbkey injected)`
and the folder holds `index.html root_adb.js root_adb_payload.js root_ui.js v8prim.js`.

### Finding: old default WSL distro
The default distro here was `Ubuntu-20.04` with **mitmproxy 4.0.4** (no `--emudhra`), clang 10 and
glibc 2.31 — too old for the NDK r26 / modern Rust toolchain. Use a fresh **Ubuntu 24.04** distro
(clang 18, glibc 2.39, JDK 21). Nothing in 20.04 was modified.

### Finding: `ANDROID_ADB_SERVER_PORT=5038`
`adb start-server` in WSL **hangs forever** with:

```
F adb : main.cpp:165 could not install *smartsocket* listener: Address already in use
```

because Windows `adb.exe` owns `127.0.0.1:5037` and **mirrored networking shares loopback** with
WSL. `ss`/`/proc/net/tcp` inside WSL show *no* listener on 5037 (it is a Windows-side socket).
Fix: a different server port for the Linux adb:

```bash
export ANDROID_ADB_SERVER_PORT=5038      # in ~/.bashrc, and in any non-interactive script
adb start-server                          # * daemon not running; starting now at tcp:5038
```

Note `bash -lc` does **not** apply `~/.bashrc` exports for non-interactive shells (Ubuntu's `.bashrc`
returns early), so scripts that call `adb` must export the variable themselves.

## Phase 2 — firewall: the thing that silently blocks you

Two independent layers block inbound `:8080`:

1. **WSL Hyper-V firewall** — `Get-NetFirewallHyperVVMSetting` shows `DefaultInboundAction = Block`
   for the WSL VM creator `{40E0AC32-46A5-438A-A0B2-2B479E8F2E90}` (only ICMP/mDNS have default
   allow rules).
2. **Windows Defender Firewall** — enabled on all profiles, implicit default inbound = Block, and
   `<HOST_IP>` is a Windows-owned address.

`allow-qhen-8080.ps1` (elevated) adds **both**, scoped to the LAN subnet:

```powershell
New-NetFirewallHyperVRule -Name 'Q-HEN-qhen_serve-8080' -DisplayName 'Q-HEN qhen_serve (TCP 8080, LAN)' `
  -Direction Inbound -Protocol TCP -LocalPorts '8080' -RemoteAddresses '10.0.0.0/24' -Action Allow `
  -VMCreatorId '{40E0AC32-46A5-438A-A0B2-2B479E8F2E90}'

New-NetFirewallRule -DisplayName 'Q-HEN qhen_serve (TCP 8080, LAN)' `
  -Direction Inbound -Protocol TCP -LocalPort 8080 -RemoteAddress 10.0.0.0/24 -Profile Private -Action Allow
```

### Finding: host cannot probe itself
`Test-NetConnection <HOST_IP> -Port 8080` from the PC (and even `127.0.0.1`) returns **False even
after the rules**, and so do unrelated pre-allowed ports (e.g. RustDesk 21115/21117). The host→WSL
loopback relay is not wired in this environment. The only meaningful test is the Portal hitting
`<HOST_IP>:8080` — which succeeded once the rules existed (`ss -tnp` in WSL shows
`ESTAB <HOST_IP>:8080 <PORTAL_IP>:xxxxx users:(("mitmdump",...))`).

## Phase 3 — serve + Portal network config

```powershell
wsl -d Ubuntu-24.04 -- bash /home/<wsluser>/qhen-serve.sh     # qhen-serve.sh in scripts/wsl/
```

```
[*] Starting mitmdump in proxy mode (Ctrl+C to stop)...
[+] Configure HTTP proxy on Portal: <HOST_IP>:8080      <-- <HOST_IP> from `hostname -I` in WSL
```

Because WSL is `mirrored`, `hostname -I` **is** the Windows LAN IP — the Portal reaches it directly.
(If you prefer AP mode you must run on a native Linux host with an AP-capable Wi-Fi adapter; a
Windows PC with no Wi-Fi cannot do it.)

### Finding: `Set Up Manually` is at the bottom of the list
On the Portal: **Settings → Network → Set Up Internet Connection**. Tapping an SSID **auto-connects
and never shows proxy fields**. Instead **scroll to the bottom** past all scanned networks and tap
**`+ Set Up Manually`** (same entry as on PS5).

Fill in (values from the tested LAN):

| Field | Value |
| :--- | :--- |
| SSID | your Wi-Fi name (`<SSID>`) |
| Security | `WPA2-PSK` (check your router: `netsh wlan show profile name=<ssid>` → WPA2-Personal) |
| Password | your Wi-Fi password |
| IP Address Settings | `Automatic` |
| DNS Settings | `Automatic` |
| Proxy Server | `Use` → Address `<HOST_IP>` → Port `8080` |

Gotchas:
- With `Proxy = Use` two rows appear (Address, Port) and the confirm button (**Save / Connect /
  Done**, label varies) is **below the fold** — dismiss the on-screen keyboard, then scroll the form
  to the bottom.
- Going "back" prompts *this will discard* — that is the cancel path, harmless; redo the form.
- Do **not** pick an ESP32 soft-AP profile (e.g. `PSPortalJailbreak`, `192.168.4.1`) — that's the
  other (ESP32) route and does not use `qhen_serve`.
- If it saves but the Portal's connection test fails, that is normal — the proxy intercepts Sony's
  update/telemetry.

## Phase 4 — jailbreak

Portal browser (Settings → Legal Notices → Other Documents → tap a link, or the PSN sign-in page) →
tap **Jailbreak**. The page freezes on "Jailbreaking…" — normal. Watch the host:

```
[REPORT] raw.verdict: SHELL_OK via=root_adb libbase=… restored=true …
```

If it fails (`verdict` not `SHELL_OK`): reboot the Portal **before** retrying (repeated attempts degrade
the GPU state). Cold-boot success is ~2/3.

## Phase 5 — root ADB (from WSL, Linux adb on 5038)

```bash
export ANDROID_ADB_SERVER_PORT=5038
adb connect <PORTAL_IP>:5555          # the address seen in `ss -tnp | grep 8080` / router leases
adb devices -l                         # <PORTAL_IP>:5555 device product:bengal_515 model:Bengal_for_arm64
adb shell id                           # uid=0(root) context=u:r:su:s0
adb shell getprop ro.debuggable        # 1  (the re-arm fix in the current psportal-6.0.0-root)
```

Historical note: an earlier `psportal-6.0.0-root` had `svc=0` / `adb root refused` on 6.0.0
(Q-HEN issue #1). With the current repo the `ro.debuggable` re-arm works — the exploit log's early
`raw.root.markers: s2=0 uid0=0` poll can be misleading; check `adb shell id` instead.

## Phase 6 — decrypt the 8.0.0 PUP on-device (3.5 GB download, ~6 min)

```bash
wsl -d Ubuntu-24.04 -- bash scripts/wsl/10-decrypt.sh      # PORTAL_IP env var; ~10 min
```

On-device it prints `[*] Output: /data/ota_package/PS_Portal_remote_player_8.0.0.zip (1257.1 MB)`,
decrypts in ~360 s at ~3.4 MB/s, then `adb pull`s 1.32 GB back at ~2.1 MB/s (2.1 MB/s over wireless
adb is normal) and deletes the device copy.

Verify locally:

```python
zipfile.ZipFile('PS_Portal_remote_player_8.0.0.zip')   # 7 entries, payload.bin ~1.318 GB,
                                                       # testzip() -> None
```

### Finding: why the decrypt works in `--proxy` mode
`qhen_pup_decrypt` (Rust/`ureq`) ignores the Android system proxy, so it fetches
`dwc.dl.playstation.net` directly instead of going through `qhen_serve` — whose PUP guard would
otherwise 404 a `> 6.0.0` PUP (Q-HEN issue #8, AP-mode only). If you ever need it, `qhen_pup_decrypt`
also accepts a local `.pup` path (download it on the host, `adb push`, then `-i /data/local/tmp/x.pup`).

## Phase 7 — bootloader unlock (DESTRUCTIVE, ×3 reboots)

```bash
wsl -d Ubuntu-24.04 -- bash scripts/wsl/11-unlock-dryrun.sh   # read-only preflight first
wsl -d Ubuntu-24.04 -- bash scripts/wsl/11-unlock.sh          # the real thing — keep it on the charger
```

Dry run prints `[+] Preflight OK: _b -> _a (pairs: 23, super: 7 partitions / 3.1 GB, free: 2.9 GB,
lp_slots: 3, boot_attr54: 0x77, wipe_data: false)` and `Dry run complete; no bytes were written`.

The real run syncs the inactive slot `_b → _a`, writes patched `init_boot_a`, `recovery_a`,
`vbmeta_system_a`, `vbmeta_a`, verifies `Cold AVB OK on _a (key: AOSP testkey_rsa4096 …)`, atomically
switches `_b → _a (boot_a: 0x77)`, and reboots (`UNLOCK_CMD_RC=0`). The Portal wipes data and leaves
the network (its saved Wi-Fi is gone) — don't chase it on ping. It will show *"Your device has loaded
a different operating system"* at every boot from now on.

## Phase 8 — build the Android 15 GSI OTA (host)

```bash
wsl -d Ubuntu-24.04 -- bash scripts/wsl/12-build-gsi.sh       # ~3-4 min
```

Log highlights: `Verified METADATA_HASH + FILE_HASH`, `Extracted 3 verified firmware images (Android
15: 8.0.0-20261116.r1-relkey-dwc-rel)`, `Selected GSI: Official Google Android 15 GSI with GMS`,
downloads `gsi_gms_arm64-exp-…zip` (~1.5 GB, ~11 MB/s), then `Finalized & signed OTA ZIP` →
`PS_Portal_remote_player_8.0.0_gsi.zip` (1,262,619,881 B).

## Phase 9 — recovery + sideload from **Windows** (USB is invisible to WSL)

On the Portal: power fully off → hold **Volume Up** + press **Power** → recovery menu → Volume keys
to move, Power to select → **Apply update from ADB**. Plug USB-C into the PC, then:

```powershell
powershell -ExecutionPolicy Bypass -File scripts\windows\sideload-gsi.ps1
# or manually:
adb devices -l                      # <SERIAL>   sideload  product:bengal_515 model:Bengal_for_arm64
adb sideload C:\Users\<you>\PS_Portal_remote_player_8.0.0_gsi.zip
```

The transfer slows as it goes (~11 % → ~0.3 %/s) because the Portal applies as it receives; ~4 min
total for 1.26 GB. `sideload exit=0` → on the Portal choose **Reboot system now**. First boot of
Android 15 takes a few minutes.

## Phase 10 — Android 15 GSI first steps

- Join Wi-Fi **normally** now (the Sony updater is gone). Skip Google sign-in if you like.
- **USB adb on the GSI needs**: Settings → About → tap *Build number* 7× → Developer options →
  **USB debugging ON**; then Quick Settings → **“USB Hub” tile → `USB-C`** (defaults to `DualSense`,
  i.e. USB host mode — the PC sees nothing); then accept *Allow USB debugging?* on the Portal.
  Windows then shows `USB\VID_18D1&PID_4E11` and `adb devices` → `device product:bengal_515
  model:PlayStation_Portal`. Toggle the tile back to `DualSense` to get the built-in controller and
  PS Link audio back (this drops USB adb).
- `adb install` needs a path on the **Windows** side (the WSL repo lives on `\\wsl.localhost\…`,
  which Windows `adb.exe` cannot always open).
- **Re-authorizing adb after a GSI flash (finding 14)**: `adb mdns services` still showed the old
  transport `adb-<SERIAL> _adb._tcp <PORTAL_IP>:5555`, but connecting gave
  `failed to authenticate to <PORTAL_IP>:5555` and `adb devices` → `unauthorized` — from the Windows
  key *and* from the WSL adb (34.0.4-debian) key alike, because fresh userdata means an empty
  `adb_keys`. With the USB Hub tile on `USB-C`, Windows only enumerated
  `USB\VID_18D1&PID_4EE1` = **WPD / MTP** (compatible IDs `USB\MS_COMP_MTP`,
  `USB\COMPAT_VID_18D1&Class_06&SubClass_01&Prot_01`, service `WUDFWpdMtp`) — no ADB interface, so the
  *Allow USB debugging?* dialog cannot show no matter how often you re-plug. Flipping **USB debugging
  off → on** and re-plugging made it enumerate `USB\VID_18D1&PID_4E11` and `adb devices` showed
  `<SERIAL> device product:bengal_515 model:PlayStation_Portal` (this time the RSA prompt appeared and
  was accepted). Also `adb disconnect <PORTAL_IP>:5555` so only one transport is listed — two entries
  (one `device`, one `unauthorized`) make a bare `adb get-state` fail with "more than one device".
  `register-play-protect.ps1` now picks the serial itself, and polls `get-state` (re-issuing
  `adb connect`) after `adb root`, because `adb wait-for-device` never returns once a Wi-Fi transport
  has been torn down by the adbd restart.
- **“Device isn't Play Protect certified”** is expected, not a broken flash: the GSI ships GMS, but the
  Portal's build fingerprint isn't in Google's OEM database. Upstream README → *Play Protect
  Certification (GMS)*: each install registers its own **decimal GSF Android ID** at
  <https://www.google.com/android/uncertified/>.
  Read it with root adb:
  `adb root` then
  `adb shell "grep android_id /data/user/0/com.google.android.gms/shared_prefs/Checkin.xml"` →
  `<string name="android_id">…</string>` (19 decimal digits). Then force the verdict instead of waiting
  for the ~24 h `noncompliant_sync` job: broadcast `android.server.checkin.CHECKIN` + secret code
  `2432546` to `com.google.android.gms`, force-stop and delete every
  `/data/user/0/*/cache/gmscompliance.pb` plus
  `/data/user/0/com.google.android.gms/files/gmscompliance/shared/cache.pb`, reopen the Play Store.
  `scripts/windows/register-play-protect.ps1` does all of it (ID → clipboard + browser, `-Apply` = the
  check-in + cache clear, run through a pushed `.sh` so PowerShell quoting never reaches the device
  shell). The exemption survives `fastboot flash system`/slot reflashes; a **factory reset mints a new
  ID**, so register again.

## Phase 11 — PPSSPP + ROMs

- Install PPSSPP from the **Play Store** (v2.0.2 / versionCode 200020000 at time of writing). There is
  no APK on the PPSSPP GitHub releases; the F-Droid APK (`org.ppsspp.ppsspp_200020000.apk`) **cannot
  update** a Play-signed install: `INSTALL_FAILED_UPDATE_INCOMPATIBLE: Existing package
  org.ppsspp.ppsspp signatures do not match newer version`.
- Disable the on-screen overlay so the controller is used: `/sdcard/PSP/SYSTEM/ppsspp.ini`
  ```ini
  [Control]
  ShowTouchControls = False
  ```
  (same as PPSSPP → Settings → Controls → **On-screen touch controls**). Works with a partial ini.
  Built-in DualSense feeds the game as a standard pad once the USB Hub tile is back on `DualSense`.
- ROMs: `/sdcard/PSP/ISO/*.iso` (or Browse in PPSSPP). PPSSPP reads ISO and CSO.
- **ROM downloads labelled `.zip` were 7-Zip** (`37 7a bc af 27 1c`, LZMA2) → `7z x 'X.zip' -o<dir>`.
  Windows' `ZipFile::OpenRead` fails with *End of Central Directory record could not be found* on
  these.
- **`adb push` truncates big files silently** (finding 7). Evidence: pushing `Exit (USA).iso`
  (135,593,984 B) printed `1 file pushed, 0 skipped. 81.8 MB/s (135593984 bytes in 1.581s)` but
  `ls /sdcard/PSP/ISO` was empty (and `/data/local/tmp/exit.iso` was **364,544 B**); a 50 MB test
  file arrived complete. Also: `>50 MB` pushes to `/sdcard` (FUSE) → nothing appears; and `adb.exe`
  sometimes fails to open a path PowerShell *can* read (`opening … locally failed: No such file or
  directory`) — running through `cmd /c "adb.exe push …"` works.
  **Workaround (`push-large-file.ps1`)**: split into ≤45 MB parts → `adb push` each to
  `/data/local/tmp` → check `stat -c %s` matches → on-device
  `cat part >> /sdcard/…/name.iso` (first with `>`) → delete the part → final `md5sum` compare.
  Peak extra storage = one part. Verified: `godofwar.iso` 1,747,714,048 B md5
  `558241ad68feda59c7537b8a7b04588c`, `gtavcs.iso` 1,696,006,144 B md5
  `f3734cd9ef8fa3f8daf07d0550481092`, `exit-usa.iso` 135,593,984 B md5
  `051b16a23d8b2afe2c00359f23e355ba` — all matched the host files.
- Storage is tight: `/data` is 6.3 GB; Android + GMS ~2 GB; those three ISOs filled it to 5.4 GB used
  (≈ 719 MB free). Prefer CSO or fewer games.
- PowerShell quirks while scripting all this: `$var:` in a double-quoted string is a parse error (use
  `${var}:`); `Start-Process -File x.ps1 -ArgumentList '-Iso','"C:\path with spaces.iso"'` silently
  breaks → use a tiny wrapper .ps1 with single-quoted literals; a `|` or `>` inside a string passed
  to `adb shell` must not go through nested PowerShell quoting (put the command in a `.cmd`/`.ps1`
  file or use `2>$null` + `Out-String`); adb writes its progress to **stderr**, which PowerShell
  turns into a `NativeCommandError`.

## Troubleshooting quick table

| Symptom | Cause / fix |
| :--- | :--- |
| `adb start-server` hangs in WSL | 5037 owned by Windows adb → `ANDROID_ADB_SERVER_PORT=5038` |
| Portal: "cannot connect" with proxy set | firewall rules missing (Phase 2), wrong HOST_IP, or router Wi‑Fi↔Ethernet isolation |
| `Test-NetConnection <HOST_IP> -Port 8080` = False | expected in mirrored mode — ignore, test from the Portal |
| Portal Wi‑Fi screen has no proxy field | you tapped the SSID; use `+ Set Up Manually` at the bottom, scroll the form |
| Jailbreak page frozen, no `SHELL_OK` | reboot the Portal and retry (cold-boot is ~2/3) |
| `adb root refused` / `uid=2000` | pull the current `psportal-6.0.0-root`, re-stage, reboot, re-jailbreak |
| `adb devices` empty while on Android | GSI needs USB debugging + **USB Hub tile → USB-C** + RSA accept |
| `INSTALL_FAILED_UPDATE_INCOMPATIBLE` on PPSSPP | Play-signed already installed; update via Play Store |
| “Device isn't Play Protect certified” | expected on a GMS GSI → register the GSF Android ID (`register-play-protect.ps1`, then `-Apply`) |
| `adb push` "succeeds" but file missing/short | use `push-large-file.ps1` (chunked, md5 verified) |
| `zip` won't open, "End of Central Directory" | it's a 7-Zip archive → `7z x` |

## Environment this was verified on

- Windows 11 Pro build 22621, WSL 3.0.5.0, kernel 6.18.58.1, `Ubuntu-24.04` (mirrored networking),
  24 cores / 15 GB RAM. Docker Desktop present but not used.
- Portal: CFI-Y1001, 6.0.0 `6.0.0-20250929.r11-rel`; Ethernet host IP `<HOST_IP>`, Portal `<PORTAL_IP>`
- WSL toolchain: clang 18.1.3, JDK 21.0.13, rustc 1.101.0, NDK 26.3.11579264, build-tools 34.0.0,
  mitmproxy 12.3.1, Linux adb 34.0.4; Windows platform-tools `adb.exe`; 7-Zip 26.07
