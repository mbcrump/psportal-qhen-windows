# Portal screen → OBS (and "Portal as a second monitor")

Two different things people mean by *"turn the Portal into a display"*:

| Goal | What to use | Needs |
| :--- | :--- | :--- |
| **Capture the Portal's screen in OBS** | **scrcpy** over USB-C adb (or Wi-Fi adb) → OBS **Window Capture** | `winget install Genymobile.scrcpy` on the PC, nothing on the Portal |
| **Use the Portal as an extra monitor for the PC** | **spacedesk** (Play Store) + spacedesk Windows driver → OBS **Display Capture** | spacedesk viewer on the Portal (Android 5.0+), driver on the PC |

> ⚠️ There is **no** Play Store app that makes the Portal a real display *device* for OBS's
> "Video Capture Device" source: that needs a **UVC gadget** (or DisplayPort alt-mode sink) and the
> Portal's USB-C is a plain device port — the Q-HEN kernel exposes MTP + adb + tethering only.

## A. Portal screen → OBS with scrcpy (recommended — 1080p60 over USB)

```powershell
winget install Genymobile.scrcpy                      # once
powershell -ExecutionPolicy Bypass -File scripts\windows\portal-to-obs.ps1
```

The script picks the adb device, starts scrcpy with `--window-title Portal --max-size 1920
--max-fps 60 --video-bit-rate 8M` (+ opus audio), and prints the OBS steps:

1. OBS → **Sources → + → Window Capture** → window **`Portal`**
2. **Capture method: `Windows 10 (1903 and up)`** (WGC — binds SDL windows cleanly)
3. optional audio: **+ → Application Audio Capture (BETA)** → `scrcpy.exe`

Useful switches: `-Wifi` (Wi-Fi adb, keeps the DualSense tile), `-NoAudio`, `-OnTop`,
`-VideoCodec h265`, `-BitRate 16M`, `-MaxFps 30`, `-WindowTitle <name>`.

**Skip the clicks (optional):** tick *Tools → WebSocket Server Settings → Enable WebSocket server*
(applies immediately, no restart) and run

```powershell
powershell -ExecutionPolicy Bypass -File scripts\windows\obs-add-portal-source.ps1
```

It reads the port/password from OBS's own config and creates (or updates) the Window Capture source
`Portal (scrcpy)` in the current scene, bound to `Portal:SDL_app:scrcpy.exe` with WGC (method 2).

**Portal gotchas**

- **USB-C tile vs DualSense**: the Quick Settings **"USB Hub" tile must be `USB-C`** for USB adb, and
  that disables the **built-in DualSense** (it needs `DualSense` = host mode). Either play with a
  **Bluetooth gamepad**, or use **Wi-Fi adb**: `adb tcpip 5555` once while the tile is on `DualSense`,
  then run the script with `-Wifi` — the built-in pad keeps working and the mirror still comes in
  over the LAN (~50–100 ms extra latency).
- **DRM content mirrors black** (Netflix/Disney+…): Widevine L3 only. PPSSPP, launcher and the PS
  Remote Play UI capture fine.
- Closing the console window (or Ctrl+C) stops the mirror; the scrcpy window goes away with it.
- Wi-Fi adb re-uses the key you authorized over USB — `adb devices` should show `<PORTAL_IP>:5555`
  as `device` straight away; if it says `unauthorized`, see finding 14 in the README.

### Unplug / replug: "my OBS source is gone"

It is not gone — OBS keeps the source and its scene item, it just renders **black**, because:

- **scrcpy does not reconnect.** Pulling the cable makes the mirror window vanish while the process
  often lingers window-less (`MainWindowHandle=0`, `title=''`), so a replug alone brings nothing back.
- Once a *new* scrcpy window exists, OBS re-binds to it by itself (title:class:exe still matches) —
  no clicks needed (verified: fresh scrcpy → OBS `mean luma 244.2`, `non-black 100 %`).
- Only if the source really is missing do you need `obs-add-portal-source.ps1` to recreate it.

**Leave the watcher running and it handles all of that:**

```powershell
powershell -ExecutionPolicy Bypass -File scripts\windows\portal-obs-watch.ps1
# [18:03:19] watching adb every 3s - Ctrl+C to stop (the running mirror is left alone)
# [18:03:19] Portal on adb: <SERIAL>
# [18:03:33] mirror relaunched (scrcpy pid=40660, window 'Portal')
# [18:03:33] OBS is already capturing it
```

Every `-IntervalSec` (default 4 s) it: kills a window-less leftover scrcpy → relaunches
`portal-to-obs.ps1` as soon as a Portal is on adb → verifies the OBS source with
`obs-verify-portal.ps1` → re-registers the source **only** if OBS is black or the source is missing
(skipped when OBS's WebSocket server is off). `-Wifi`, `-Serial <PORTAL_IP>:5555`, `-NoAudio`,
`-Once` (single pass, e.g. from Task Scheduler) are supported. Ctrl+C stops the watching; the running
mirror stays up (stop it with `taskkill /im scrcpy.exe`).

Manual recovery without the watcher, in order: `portal-to-obs.ps1` → if still black/missing,
`obs-add-portal-source.ps1` → `obs-verify-portal.ps1` to confirm.

### Black frame in OBS? (all three hit us in practice)

| Cause | Fix |
| :--- | :--- |
| **The Portal's screen went to sleep** — a sleeping device mirrors as pure black | `portal-to-obs.ps1` wakes it (`input keyevent KEYCODE_WAKEUP` + `wm dismiss-keyguard`) and passes `--stay-awake --keep-active`. Check: `adb shell dumpsys power` → `mWakefulness=Awake` (observed: `mean luma 0` → `233` just by waking it) |
| **The scrcpy window is minimized** — SDL inherits the startup show-state, so a launcher started minimized yields a minimized mirror, and a minimized window captures black with WGC *and* BitBlt | the script starts scrcpy with `-WindowStyle Normal` and restores it if `IsIconic()` — starting the launcher minimized is fine (verified: `minimized=False` + `mean luma 233`) |
| scrcpy was **restarted** and OBS still holds the dead HWND | OBS skips a settings update whose `window`/`method` are unchanged → re-run `obs-add-portal-source.ps1` (it clears `window` then re-sets it) or re-pick the window in the source properties |
| DRM video (Netflix/Disney+…) | black by design — Widevine L3 only |

**Do it automatically:**

```powershell
powershell -ExecutionPolicy Bypass -File scripts\windows\obs-verify-portal.ps1
# OBS   : 'Portal (scrcpy)'  480x270  15.6 KB  mean luma 245.3/255  non-black 100%
# Portal: <SERIAL>          1920x1080 87.6 KB  mean luma 245.5/255  non-black 100%
# OK: OBS is rendering the mirror - nothing to fix.        (exit 0)
```

It grabs the OBS source frame over obs-websocket *and* the Portal's own framebuffer over adb, prints
`mean luma` / `non-black %` for both, and names the culprit — OBS bright = fine, OBS black + Portal
bright = PC-side (minimized window / dead HWND), both black = the Portal slept. `-NoDevice` skips the
adb half, `-InputName`, `-Serial`, `-Width/-Height` are overridable; exit code 0/1 so it drops
straight into a "before I go live" check.

Rule of thumb behind it: compare the **device** framebuffer with the **OBS** frame.
`adb shell screencap -p /sdcard/s.png` + `adb pull` (device) vs
`GetSourceScreenshot` over obs-websocket (OBS). If the device frame is bright and OBS is black,
it is a window/minimize/rebind problem, not the Portal.

`-AllowSleep` opts out of the wake + `--stay-awake --keep-active` (e.g. if you want a battery
Portal to sleep normally) — expect black frames when it does.

## B. Portal as a second monitor with spacedesk

1. Play Store on the Portal → *spacedesk – Display for PC+Mac* (free, Android 5.0+)
2. PC → spacedesk **Driver** from spacedesk.net (installed driver console is what makes the virtual
   display appear in Windows)
3. spacedesk Driver Console → **Communication Interfaces** → tick **USB Cable Android**, then plug
   the Portal in via USB-C → the viewer auto-connects as a spacedesk display. (LAN/Wi-Fi works too.)
   spacedesk's own caveat: *"Android USB ON disables other USB cable applications (e.g. File
   Transfer)"* — it owns the USB link, so adb/scrcpy won't run at the same time.
4. Set the viewer to the Portal's native 1920×1080, then OBS → **+ → Display Capture** → that display.

Paid alternatives on the Play Store: TwomonUSB, iDisplay. (Splashtop's *Wired XDisplay* listing is
gone.)

## C. Pure Play Store, no PC-side tool: ScreenStream

*ScreenStream* (`info.dvkr.screenstream`, free) can share the Portal screen without any PC software:

- **MJPEG in a browser** → OBS **Browser Source** at the URL it prints (1920×1080), or
- **RTSP** mode → OBS **Media Source** with the `rtsp://…` URL

It is network-based (not the USB-C port) and higher latency than scrcpy, but it needs nothing on the
PC beyond OBS.
