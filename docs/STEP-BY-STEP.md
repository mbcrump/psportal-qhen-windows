# Step-by-step: Android 15 on your PlayStation Portal (Windows PC)

Follow top to bottom. Each step tells you **where** to run it:

- 💻 **PC** = Windows PowerShell
- 🐧 **WSL** = the Ubuntu 24.04 terminal (type `wsl -d Ubuntu-24.04` in PowerShell to open it)
- 🎮 **Portal** = on the PlayStation Portal screen

Every step ends with a **✅ You should see** — don't continue until you see it.
Everything assumes the repo is cloned at `~/qhen-guide` in WSL (Step 2).

## Before you start

- [ ] Portal is a `CFI-Y1000` / `CFI-Y1001` / `CFI-Y1016` (label on the back), **not** the 128 GB models
- [ ] Portal firmware is **7.3.0 or older** — 🎮 Settings → System → System Software (6.0.0 tested)
- [ ] Windows 11 22H2 (22621) or newer with WSL2
- [ ] `adb` for Windows (Google platform-tools), e.g. `C:\platform-tools\adb.exe`
- [ ] 7-Zip installed (for ROM archives later — optional)
- [ ] PC and Portal on the **same LAN** (PC on wired Ethernet is fine, no Wi-Fi adapter needed)
- [ ] USB-C cable + charger — **put the Portal on the charger before Step 10**

### ⛔ Golden rules
1. **Never tap Download** on a Portal system update, and **never let the Portal join an unproxied
   Wi-Fi** until Android 15 is running. A Sony update can permanently close the exploits.
2. **Never factory-reset** the Portal during this process.
3. **Never unplug or power off** the Portal while it is unlocking (Step 10). It reboots 3 times.
4. Only flash what the guide says. Never flash `vbmeta`, `init_boot`, `recovery`, `boot`,
   `vendor_boot`, `dtbo`, `vendor`, `abl`, `xbl`, `tz`, `super`, `misc` — there is no EDL recovery.

---

## Step 1 — Make sure you have a fresh Ubuntu 24.04 WSL distro  🐧/💻

```powershell
wsl -l -v
```
If `Ubuntu-24.04` is not listed:

```powershell
wsl --install -d Ubuntu-24.04
```
> Don't reuse an old `Ubuntu-20.04`: its mitmproxy 4.0.4 has no `--emudhra` and its clang is too old.

✅ **You should see** `Ubuntu-24.04` in the list with `VERSION 2`.

---

## Step 2 — Clone this guide + the upstream repos into WSL  💻

```powershell
wsl -d Ubuntu-24.04 -- bash -lc "git clone https://github.com/mbcrump/psportal-qhen-windows ~/qhen-guide"
wsl -d Ubuntu-24.04 -- bash -lc "cd ~/qhen-guide/scripts/wsl && bash 07-clone.sh"
```

✅ **You should see** `/home/<you>/Q-HEN` and `/home/<you>/psportal-6.0.0-root`, then `CLONE_DONE`.

---

## Step 3 — One-time toolchain inside WSL  🐧

Open the WSL terminal (`wsl -d Ubuntu-24.04`) and run:

```bash
cd ~/qhen-guide/scripts/wsl
sudo bash 00-apt.sh          # apt packages (needs your Linux password)
sudo bash 01-mitmproxy.sh    # mitmproxy 12.3.1 into /usr/bin (has --emudhra)
bash 02-android-sdk.sh       # SDK 34 + NDK 26.3.11579264 (~2.4 GB download)
bash 03-rust.sh              # rustup + aarch64-linux-android + musl targets
bash 06-adbport.sh           # ANDROID_ADB_SERVER_PORT=5038 in ~/.bashrc
```

Then close and reopen the WSL terminal (so the new env vars apply).

✅ **You should see**
- `mitmdump --version` → `Mitmproxy: 12.3.1`
- `02-android-sdk.sh` ends with `NDK_OK: .../aarch64-linux-android33-clang` and `SDK_DONE`
- `03-rust.sh` ends with `RUST_DONE`
- `06-adbport.sh` ends with `BASHRC_DONE`
- `which mitmdump adb rustc` all resolve

> ⚠️ **Do not skip `06-adbport.sh`.** Windows `adb.exe` owns `127.0.0.1:5037`; because WSL shares
> loopback, Linux `adb start-server` otherwise hangs with `Address already in use`.

---

## Step 4 — Build Q-HEN and stage the exploit  🐧

> ℹ️ **Upstream moved the build outputs into `build/`** (Q-HEN commit `ee3b3bf`). If you cloned
> `Q-HEN` before that, run `git -C ~/Q-HEN pull --ff-only` first. Either way works: `04-build.sh`
> resolves **both** layouts (`build/host/…` + `build/android/…` and the older
> `host/<name>/<name>` / `android/<name>/<name>` paths), so you don't need to care which revision
> you have. Just check the `--- artifacts:` block prints a path for each binary (and not `MISSING`).

Still in the WSL terminal:

```bash
cd ~/qhen-guide/scripts/wsl
bash 04-build.sh          # cargo fetch --locked && make -j  (~5 min)
bash 05-stage-exploit.sh  # stages ~/psportal-6.0.0-root/build/www_fw73 + injects your adb key
```

✅ **You should see**
- `04-build.sh` prints one line per artifact with its resolved path (`build/host/qhen_serve`,
  `build/host/qhen_ota_build`, `build/host/qhen_validate`, `build/android/qhen_unlock`,
  `build/android/qhen_pup_decrypt`, `build/android/qhen_init`, `build/android/qhen_unlock_init`),
  then the APKs / `qhen.ko`, then `BUILD_DONE`
  (older Q-HEN revisions put them beside their crates: `host/qhen_serve/qhen_serve`, … — the script
  handles both)
- `05-stage-exploit.sh` prints `staged …/www_fw73 (fw73 DEX 49460 B, local adbkey injected)` and the
  folder contains `index.html root_adb.js root_adb_payload.js root_ui.js v8prim.js`, then `STAGE_DONE`

---

## Step 5 — Open the firewall (once, elevated)  💻

In an **Administrator** PowerShell, from `C:\Users\<you>\qhen-guide` (clone the repo on Windows too,
or copy the `scripts\windows` folder):

```powershell
powershell -ExecutionPolicy Bypass -File scripts\windows\allow-qhen-8080.ps1
```

If you haven't cloned the repo on Windows: `git clone https://github.com/mbcrump/psportal-qhen-windows`
and edit `scripts\windows\config.ps1` (copy of `config.example.ps1`) with your `adb.exe` path,
`WSL_DISTRO`, `WSL_USER`, `LAN_CIDR` (e.g. `10.0.0.0/24`).

✅ **You should see** `added Hyper-V rule …` / `added Windows Firewall rule …` and both rules listed
with `Action : Allow`, `Enabled : True`, `LocalPorts : 8080`.

> 💡 `Test-NetConnection <HOST_IP> -Port 8080` from the PC will still say False — that's expected in
> WSL mirrored networking. The Portal is the real test (Step 7).

---

## Step 6 — Start `qhen_serve` and leave it running  💻

Either keep the WSL terminal open and run `bash ~/qhen-guide/scripts/wsl/qhen-serve.sh`, or from
PowerShell:

```powershell
wsl -d Ubuntu-24.04 -- bash /home/<WSL_USER>/qhen-guide/scripts/wsl/qhen-serve.sh
```

✅ **You should see**
```
[*] Starting mitmdump in proxy mode (Ctrl+C to stop)...
[+] Configure HTTP proxy on Portal: <HOST_IP>:8080
```
Write down `<HOST_IP>:8080` — that's `<HOST_IP>` = the PC's LAN IP (same as `hostname -I` in WSL).
**Keep this window running** through Steps 7–9.

---

## Step 7 — Point the Portal at the proxy  🎮

On the Portal: **Settings → Network → Set Up Internet Connection** → **scroll to the bottom of the
network list** → tap **`+ Set Up Manually`** (do **not** tap your Wi-Fi name — that auto-connects and
never shows proxy fields).

| Field | Value |
| :--- | :--- |
| SSID | your Wi-Fi name |
| Security | `WPA2-PSK` |
| Password | your Wi-Fi password |
| IP Address Settings | `Automatic` |
| DNS Settings | `Automatic` |
| Proxy Server | `Use` → Address `<HOST_IP>` → Port `8080` |

Dismiss the keyboard, scroll the form to the bottom, tap **Save/Connect/Done**.
"A connection test failed" can be normal — the proxy is intercepting Sony's traffic.

✅ **You should see** in the `qhen_serve` window:
`[*] Fetching info.json: https://dwc.dl.playstation.net/...` (or mitmproxy lines appear).

---

## Step 8 — Jailbreak  🎮

Open the Portal's embedded browser: **Settings → Legal Notices → Other Documents → tap any link**
(or the PSN sign-in page). Tap **Jailbreak** once. The page freezes on "Jailbreaking…" — normal.

✅ **You should see** in the `qhen_serve` window:
```
[REPORT] raw.verdict: SHELL_OK via=root_adb ...
```
If it does not say `SHELL_OK`: **reboot the Portal, retry** (cold-boot success is ~2/3; reboot before
each retry).

---

## Step 9 — Root ADB + decrypt the 8.0.0 firmware  🐧

Find the Portal's IP (it appears in the `qhen_serve` log / mitmproxy lines, or your router's lease
list) and then in the WSL terminal:

```bash
export ANDROID_ADB_SERVER_PORT=5038
adb connect <PORTAL_IP>:5555
adb shell id          # expect: uid=0(root) ... context=u:r:su:s0
adb shell getprop ro.debuggable   # expect: 1
```

Now decrypt the 8.0.0 firmware on-device and pull it back (~10 min):

```bash
PORTAL_IP=<PORTAL_IP> bash ~/qhen-guide/scripts/wsl/10-decrypt.sh
```

✅ **You should see**
- `[*] Output: /data/ota_package/PS_Portal_remote_player_8.0.0.zip (1257.1 MB)` and a progress bar
- `[+] Decrypted to … in 363.3s.`
- `DECRYPT_RC=0`, then `1 file pulled … (1318124738 bytes …)`, then `DECRYPT_DONE`
- `~/Q-HEN/PS_Portal_remote_player_8.0.0.zip` (~1.32 GB) exists

---

## Step 10 — Unlock the bootloader  ⚠️ DESTRUCTIVE  🐧

> **Plug the Portal into the charger now.** This wipes all Portal data, switches the active slot and
> reboots the Portal 3 times by itself — **never unplug it or power it off** while it runs.
> After this, every boot shows *“Your device has loaded a different operating system”* — intended.

First the read-only preflight (writes nothing):

```bash
PORTAL_IP=<PORTAL_IP> bash ~/qhen-guide/scripts/wsl/11-unlock-dryrun.sh
```

✅ **You should see**
```
[+] Preflight OK: _b -> _a (pairs: 23, super: 7 partitions / 3.1 GB, free: 2.9 GB, ... wipe_data: false)
[+] Dry run complete; no bytes were written to storage
DRYRUN_RC=0
```

Now the real thing:

```bash
PORTAL_IP=<PORTAL_IP> bash ~/qhen-guide/scripts/wsl/11-unlock.sh
```

✅ **You should see**
```
[+] Synced firmware _b -> _a (updated: 18, identical: 1, patched_next: 4)
[+] Cold AVB OK on _a (key: AOSP testkey_rsa4096, rollback: 0, ...)
[+] Atomically switched active slot _b -> _a (boot_a: 0x77)
[*] Syncing filesystems and rebooting...
UNLOCK_CMD_RC=0
```
The Portal wipes itself and **leaves the network** (saved Wi-Fi is gone) — pings stopping is normal.
Wait for it to finish rebooting (a few minutes).

---

## Step 11 — Build the Android 15 GSI OTA  🐧

```bash
bash ~/qhen-guide/scripts/wsl/12-build-gsi.sh      # ~3-4 min
```

✅ **You should see**
```
[+] Finalized & signed OTA ZIP in 7.06s
[+] Successfully wrote signed PlayStation Portal OTA: PS_Portal_remote_player_8.0.0_gsi.zip (1262619881 B)
GSI_DONE
```

---

## Step 12 — Recovery + sideload from **Windows**  💻 + 🎮

USB is invisible inside WSL, so this step runs on Windows.

🎮 On the Portal: **power fully off**, then hold **Volume Up** + press **Power** → Android recovery
menu → Volume keys to move, Power to select → **Apply update from ADB**. Plug USB-C into the PC.

💻 In PowerShell (Administrator not required):

```powershell
powershell -ExecutionPolicy Bypass -File scripts\windows\sideload-gsi.ps1
```

or manually:

```powershell
adb devices -l          # expect:  <SERIAL>   sideload  product:bengal_515 model:Bengal_for_arm64
adb sideload C:\Users\<you>\PS_Portal_remote_player_8.0.0_gsi.zip
```

✅ **You should see** `serving: '…_gsi.zip' (~5% … ~100%)` then **`sideload exit=0`**.
🎮 On the Portal choose **Reboot system now**. First boot of Android 15 takes a few minutes.

---

## Step 13 — Finish Android + enable USB adb (for apps/ROMs)  🎮

🎮 On the Portal (Android 15): join your Wi-Fi **normally** now (the Sony updater is gone) — pick
language, skip Google sign-in if you like.

To use `adb` while Android is running:

1. **Settings → About** → tap **Build number** 7× → "You are now a developer"
2. **Settings → System → Developer options** → **USB debugging → ON**
3. **Quick Settings → “USB Hub” tile → tap so it shows `USB-C`** (it defaults to `DualSense`, which is
   USB-host mode — the PC sees nothing)
4. Plug USB-C into the PC → on the Portal tap **Allow** on *“Allow USB debugging?”* (tick *always allow*)

✅ **You should see** on the PC: `adb devices -l` → `device product:bengal_515 model:PlayStation_Portal`

> Toggle the USB Hub tile back to **DualSense** when you're done with adb — that's what re-enables the
> built-in controller and PS Link audio (and drops USB adb).

### *“Device isn't Play Protect certified”* — register this install's GSF ID  💻

The GSI has Google Mobile Services, but the Portal isn't in Google's OEM database, so the Play Store /
Google sign-in can show **“Device isn't Play Protect certified”**. It isn't a broken install — each
install just has to register its own **decimal GSF Android ID** once (do this **before** Step 14).

```powershell
powershell -ExecutionPolicy Bypass -File scripts\windows\register-play-protect.ps1
# paste the printed ID into https://www.google.com/android/uncertified/ (the script opens it + copies the ID)
powershell -ExecutionPolicy Bypass -File scripts\windows\register-play-protect.ps1 -Apply
```

or by hand (root adb — same thing the script does):

```powershell
adb root
adb shell "grep android_id /data/user/0/com.google.android.gms/shared_prefs/Checkin.xml"
```

✅ **You should see** a **19-digit decimal ID** printed by the script (from
`<string name="android_id">…</string>`), then `CHECKIN_DONE` with `-Apply` — reopen the Play Store and
the certification warning is gone.

> - The exemption survives `fastboot flash system` / slot reflashes, but a **factory reset mints a new
>   ID** → register again.
> - The script finds the serial itself and, after `adb root` restarts adbd, re-issues `adb connect` for
>   a Wi-Fi transport (over USB the device re-enumerates by itself); `-Serial` is only needed when
>   several devices are listed.
> - If adb reports **`unauthorized`** / `failed to authenticate`: `Developer options → USB debugging`
>   **off → on**, then **re-plug the cable** — the Portal must enumerate as `USB\VID_18D1&PID_4E11`
>   (`USB\VID_18D1&PID_4EE1` is WPD/MTP only, no ADB interface, so no prompt can appear). Run
>   `adb disconnect <PORTAL_IP>:5555` to drop a stale Wi-Fi transport. Details: finding 14 in the README.
> - No root? Open the Play Store once so GMS checks in, then retry — or read the same value in an app
>   such as *Device ID (Evozi)* as **Google Services Framework ID**.
> - In a hurry? GMS re-checks on its own (~24 h `noncompliant_sync` job), so sometimes just reopening
>   the Play Store the next day is enough.

---

## Step 14 — PPSSPP + ROMs (optional)  💻 + 🎮

1. 🎮 Install **PPSSPP** from the **Play Store** (the GSI has GMS). Don't side-load the F-Droid APK — it
   cannot update a Play-signed install (`INSTALL_FAILED_UPDATE_INCOMPATIBLE`).
2. 💻 Turn off the touch overlay so the controller is used:

   ```powershell
   powershell -ExecutionPolicy Bypass -File scripts\windows\disable-ppsspp-touch.ps1
   ```
   (that writes `[Control] ShowTouchControls = False` into `/sdcard/PSP/SYSTEM/ppsspp.ini` and restarts PPSSPP)
3. 💻 ROMs: extract the archive (they're usually 7-Zip inside even if named `.zip`) and copy the ISO:

   ```powershell
   powershell -ExecutionPolicy Bypass -File scripts\windows\extract-rom.ps1 -Archive 'C:\Users\<you>\Downloads\Game.zip'
   powershell -ExecutionPolicy Bypass -File scripts\windows\push-large-file.ps1 -Iso 'C:\Users\<you>\Downloads\Game\Game (USA).iso' -DestName 'game'
   ```
   The push script splits the file into 45 MB parts and **verifies md5** — plain `adb push` of big files
   silently truncates on this USB link.
4. 🎮 Set the **USB Hub** tile back to **DualSense**, open PPSSPP → the game is listed (or
   **Browse → `/sdcard/PSP/ISO/`**).

⚠️ `/data` is only 6.3 GB — ~2 GB is Android itself, so keep 1–3 games (prefer CSO) or you'll run out
of space.

---

## When something goes wrong

| Symptom | Fix |
| :--- | :--- |
| `adb start-server` hangs (WSL) | `ANDROID_ADB_SERVER_PORT=5038` not set → redo `06-adbport.sh`, or `export` it in your shell |
| Portal can't connect with the proxy saved | firewall rules missing (Step 5), wrong `<HOST_IP>`, or router Wi-Fi↔Ethernet isolation |
| Portal Wi-Fi screen has no proxy fields | you tapped the SSID → use `+ Set Up Manually` at the bottom (Step 7), scroll the form to the bottom |
| Jailbreak froze, no `SHELL_OK` | reboot the Portal and retry (cold-boot ~2/3) |
| `adb root refused` / `uid=2000` | re-clone `psportal-6.0.0-root`, re-run `05-stage-exploit.sh`, reboot, re-jailbreak |
| `adb devices` empty while on Android | USB debugging + USB Hub tile → USB-C + RSA prompt (Step 13) |
| “Device isn't Play Protect certified” | expected on a GMS GSI → register the GSF Android ID: `register-play-protect.ps1`, then `-Apply` (Step 13) |
| `adb push` "succeeds" but file missing/short | use `push-large-file.ps1` (Step 14) |
| `zip` won't open ("End of Central Directory") | it's a 7-Zip archive → `extract-rom.ps1` |
| Error `0x8320020A` / update check loops | don't update anything; you should be in the jailbreak page via proxy (Step 7-8) |

More detail and the raw evidence behind every fix: [WINDOWS-FINDINGS.md](WINDOWS-FINDINGS.md).
