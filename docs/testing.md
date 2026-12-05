# Testing

No unit tests yet (v0.1). Verification is on the real headset, driven through the remote-page API so it can be scripted.

## Headset test, 2026-11-30 (Quest 3, USB on adb :5037, user 13, headset on a desk)
Driven with `curl` against `http://127.0.0.1:5398/api/{set,start,stop,status}?t=<token>`:

| Request | Result file | Notes |
|---|---|---|
| 16:9 3200×1800 @60, 60 Mbps, wide | 3200×1800 @60, 13 s, 38 Mbps | first run; pull OK, then the app crashed on preview (SwiftUI VideoPlayer) → fixed with AVPlayerView |
| 9:16 1440×2560 @60, narrow | 1080×1920 @60, 9 s, 31 Mbps + wide source kept | ffmpeg centre crop |
| 1:1 2160×2160 @60 | 2160×2160 @60 | new tier, verified |
| 4:3 2560×1920 @60 | 2560×1920 @60 | new tier, verified |
| 3:4 1920×2560 @60 | 1920×2560 @60 | new tier, verified |

Also checked: remote page rejects requests without the token (403); frames are real content (not black); gallery thumbnails + metadata; preview playback.

### 2026-11-30 late (v0.1.1 UI)
- 16:9 3200×1800 @60 with auto-stop 1 min → 61 s, 3200×1800 @60, 36 Mbps (real passthrough content).
- Screenshots of every page (record, library + inspector, connect, remote, tools) and the menu-bar item; framing preview rendered offscreen for all 5 aspects × 2 framings.
- `adb mdns services` parses (returned no headsets: wireless debugging was off).

Not yet tested: Wi-Fi switch (`切到无线`), manual connect / pair, system-recorder HD toggle + import, the remote page inside the headset browser, adb on :5038.

## How to re-run
1. `scripts/bundle.sh --open`
2. Check the headset is free (`adb shell dumpsys power | grep mWakefulness`, ask whether someone is wearing it).
3. Token is shown in the app's remote section (stored in UserDefaults `remoteToken`).
4. `curl -X POST "http://127.0.0.1:5398/api/set?t=$T&aspect=1:1&framing=wide"`, then `/api/start`, wait, `/api/stop`, poll `/api/status` until `busy` is false.
5. Afterwards: `adb shell 'svc power stayon false; input keyevent SLEEP'` if nobody is using the headset.

### 2026-12-01 — all remaining tiers (`scripts/test-matrix.sh`)
| Request | Result |
|---|---|
| 16:9 1920×1080 @60 | 1920×1080 @60, 25 Mbps |
| 1:1 1440×1440 @60 | 1440×1440 @60, 25 Mbps |
| 3:4 1440×1920 @60 | 1440×1920 @60, 29 Mbps |
| 16:9 2560×1440 @30 | 2560×1440 @30, 21 Mbps |
| 16:9 2560×1440 @24 | 2560×1440 @24, 17 Mbps |
| 16:9 3200×1800 @60, cap 20M | 3200×1800 @60, 22 Mbps |
| 9:16 1440×2560 @30, cap 45M | 1440×2560 @30, 19 Mbps |

Every tier in `Presets.swift` is now verified. Found on the way: clips were ~3.5 s shorter than the script's window because "start" spent ~3.5 s restarting the cast service before the broadcast; the file itself was complete. Added a fast path (skip restart when caps/bitrate unchanged and the service runs for the user): start latency 3.7 s first time, 1.4 s after. `test-matrix.sh` now waits for `recording=true` before timing.

### 2026-12-01 — live cast preview (v0.2.0)
Real clicks (CGEvent, Accessibility granted by the user) in the app, headset on USB / adb :5038:
- ▶ in the hero → live in ≈3 s; 4:3 stream 1280×960 @60, 6.5 Mbps; real content (passthrough + home panel while the user wore it).
- Click 16:9 while casting → stream 1280×720, hero reshapes; 9:16 → 540×960; compact chip layout in the narrow frame.
- Shutter while casting → 11 s file, **3200×1800 @60, 34 Mbps**; stream stayed at 60 fps the whole time.
- Cast menu: 高清 → 1920×1080, 流畅 → 960×540 (needs the 8 px nudge, see capture-internals).
- 停止投屏 → headset log "Destroyed streaming pipeline", `adb reverse` entry removed. Quitting the app while casting also stops it and removes the reverse.
- Protocol experiments with `recv.py` (scratch): recording size inside a cast follows the layer; `maxWidth/maxHeight` clamp per axis; `scalingFactor` + `bitrate` change on a new encoder.

Not yet tested: casting over Wi-Fi adb, long sessions (>10 min), a second headset.

### 2026-12-01 pm — limits, 3D, v0.3.0
Probe receiver on port 4446 + direct START_RECORDING with a force-stop before each case (details: docs/limits.md):
- Recording sizes from a clean service: 3840×2160 @60/90, 5120×2880 @60, 6400×3600 → 43 fps, 7680×4320 → 27 fps (30 at fps 30); 120 fps → 90; 72 → 72.
- eye 0 / 1 / 2 / 3 → left / right / side by side / other single view. SBS recording and cast both work.
- Cast: 72 / 90 fps after `maxFps` raised; bitrate cap 40 / 80 / 150M on a static scene → 22 / 38 / 38 Mbps.
- Not tested: motion bitrate ceiling and a detail chart (the Quest browser window never showed: the view stayed on a black placeholder panel), real cast audio packets (SetAudioState 2 unmutes, but no media was playing).

Through the app (`scripts/test-matrix.sh`, new 5th field = stereo):
| Request | Result |
|---|---|
| 16:9 3840×2160 @60 / @90 | 3840×2160 @60 38 Mbps / @89 41 Mbps |
| 16:9 1920×1080 right after the 4K one | 1920×1080 (sticky fix works) |
| 9:16 2160×3840, 1:1 2880×2880, 4:3 2880×2160, 3:4 2160×2880 @60 | all exact @60 |
| 3D 16:9 3840×1080 / 2560×720 | exact @60, files `…-3D_LR.mp4`, left half = left eye |
| 3D 9:16 2160×1920 / 1440×1280, 1:1 3840×1920 / 2880×1440, 4:3 3840×1440 / 2560×960, 3:4 2880×1920 / 1920×1280 | all exact @59–60 |
| 3D 16:9 3840×1080 @90 | 90 fps |
| Cast 3D 原画 → 3840×1080 @60 stream; record during it | 3840×1080 3D file, start 1.4 s |
| Switch to flat while casting → 3840×2160 stream; record | 3840×2160 file, start 1.9 s (no restart) |
| Cast fps 90 | stream 89 fps |
| Stop cast, record 1920×1080 | restart (sticky check) 4.1 s, exact size |

### 2026-12-01 evening — v0.4.0 (full performance)
Through the app (`scripts/test-matrix.sh`), all exact size:
| Request | Result |
|---|---|
| 9:16 2880×5120, 1:1 3840×3840, 4:3 3840×2880, 3:4 2880×3840 @60 | all @60, 50–62 Mbps |
| 单眼原生 2064×2208 / 1548×1656 @60 | @60 |
| 3D 16:9 5120×1440, 9:16 2880×2560, 1:1 5120×2560, 4:3 5120×1920, 3:4 4320×2880 @60 | all @60 |
| 3D 原生 4128×2208 @90 | 85 fps, 63 Mbps (direct test 89.6) |
| 3D 原生 3096×1656 @60 | @60 |
| 16:9 2560×1440 @120 (display switched to 120 Hz, cleared afterwards) | 118 fps |
| 16:9 3840×2160 @60 极致 (MAX) | 58 fps, **209 Mbps** |
| 16:9 3840×2160 @60 150M | 60 fps, 79 Mbps |
| 1920×1080 right after | exact (sticky fix with the MAX key) |

Direct (scratch scripts): caps 8192 OK; 120 Hz → 1920×1080 120 fps, 3840×2160 110, 4128×2208 SBS 87; clearing `refreshRate` → 90 again.

System recorder through the app (`POST /api/sys`): start/stop commands, 120 Hz switch during 4K @120 (`refreshRate` = 120, cleared after) and the pull path work, but **no new files**: the headset was stuck on the spatial camera after my START_SPATIAL test (see capture-internals pitfall). The app now detects that (MVHEVC) and says so — verified. The system recorder sizes themselves were measured directly before that (8K @30, 5K @60, 4K @90). Re-test after the user resets the camera / reboots.

### 2026-12-01 evening — library jump fix
Screen recording of real clicks: 录制 → 文件库 now shows the final layout in the first frame (before: pane slid in, sidebar shifted); 详情 off/on only slides the pane, sidebar and toolbar stay put. System recorder re-test still blocked: the headset's MetaCam is still on the spatial camera (uptime 18 h → no real reboot yet).

### 2026-12-01 late — 3D filter + save folder
- `defaults write … saveFolder <scratch dir>` → flat + 3D clips recorded through the app land there; library + subtitle show only that folder; 工具 shows the path with 更改… / 恢复默认. Reset to default afterwards.
- Real clicks: 3D filter shows only `_LR` clips; 横 includes a 16:9 3D clip (per-eye 1280×720).
- Headset caveat: after my vrshell force-stop the recordings came out 90 fps / side by side regardless of request (see dev-log) — not an app bug, waiting for a real reboot.

### 2026-12-01 night — v0.5.0 (after a real headset reboot)
- Cast path back to normal: fps 30 / 60 exact, flat = one eye, 3D 2560×720 @60, 4K @90 cap 150M → 37 Mbps.
- System recorder through the app: 5K @60, 4K @90, 4K @120 (119 fps), 3840×3840 @30, 8K @30 (first try after boot failed, retry OK).
- English UI: screenshots of all 5 pages with `--args -uiLanguage en`; Chinese re-checked after wrapping every literal in `tr()`. Key check: every `tr` key has an English entry (script in the scratchpad: wrap.py lists the keys).
- Cast window: `-qsCastWindow window|full` → live 4K @90 in its own window, hero shows the placeholder; full = 2560×1440 on the main display; Esc → back to 1280×720.
- Player: real click on the inspector's full-screen button and `-qsPlayLatest 1` → 8K clip full screen; Esc → window, Esc again → closed.

### 2026-12-01 night — v0.6.0 ultra-wide + eye choice
Through the app API (`/api/set?framing=ultra&eye=left|right`), square source 2880² at fov 32 with headset crop props:
| Request | Result |
|---|---|
| 超广角 单眼原生 右眼 / 左眼 | 2096×2268 @60 each, edges clean (no black) |
| 超广角 16:9 右眼 | 2096×1178 @60 |
| 超广角 9:16 右眼 | 1276×2268 @60 |
| Cast preview 超广角 16:9 / 单眼原生 | stream 932×524 / 932×1008, cropped on the headset |
| Switch while casting: ultra L → wide → ultra R → eye L → native → 9:16 wide | each reconnects in ≈2 s (service restart), state back to live; 9:16 wide → 720×1280 |
| Record during an ultra 16:9 cast | 2096×1178 @60 file, clean edges |

Bug found + fixed: the second framing switch while casting reported “头显没连过来” although the stream had reconnected — the first start's connect timer fired during the restart (generation bumped only after the restart). Now bumped before.

### 2026-12-01 late night — UI versions A / B (branch ui-redesign)
- `-qsSnapshotUI` captures: home (final layout: panel open + collapsed) / 左右 (a) / 上下 (stacked) / 卡片 (b) × 录制 / 文件库, settings tabs, zh + en; states each of the 5 presets, landscape, 3D, recording (faked phase), no headset (faked empty device list).
- Branch build on the headset through the API: cast 9:16 → 720×1280 @60 live; record → 2160×3840 @60, 4 s; cast off.
- Not tested: real mouse clicks (display asleep), video inside the new viewfinder.

### 2026-12-02 — 3D with passthrough (headset on a desk, nobody wearing it)
- App 3D preset (native 4128×2208 @60): passthrough is in the file, left/right are real separate views (near objects shift a lot between eyes), 59.8 fps, 51 Mbps, ≈29 px black seam between the eyes. A head-locked black rectangle with the gaze dot sat in the centre the whole time (all panels `isSleeping=true` while the headset is idle; force-stopping `com.oculus.igvr` didn't remove it) — re-test worn.
- Manual 3D ultra (`fov 32`, `eye 2`, 4096×2048, crop props 0): each eye's picture sits in its own square; black outer edges plus a ≈22% black band in the middle (x 1593–2503) that the crop props can't remove (they crop the whole frame). The app keeps 3D on the standard framing.
- 12-02 night audio: recording-only (no cast) → "Timed out waiting for audio track to initialize", video-only file (3 tries, also with Photon playing). With the app's background cast: 16:9 3840×2160 @60 → AAC track (silent, −91 dB); 3D 5120×2560 @60 → 59.7 fps + AAC. Real sound checked only on the earlier preview-on clip 215649 (−16 dB mean); a fresh with-sound test while worn is still to do.
