# Quest 3 capture internals (verified 2026-11-29/30, Horizon OS)

How the cast ("内录") recording works, and what the system recorder can and can't do. Everything here was tested on a real Quest 3. The cast-service APK was decompiled read-only with jadx to read intent names and extras.

## Cast recording (what WideQuest uses)
- Package `com.oculus.magicislandcastingservice`.
- Start:
  1. `am start-foreground-service --user <U> -n com.oculus.magicislandcastingservice/.CastingService`
  2. `am broadcast --user <U> -a com.oculus.magicislandcastingservice.START_RECORDING --ei width W --ei height H --ei fps F --ef fov 0 --ei eye 1`
- Stop: broadcast `com.oculus.magicislandcastingservice.STOP_RECORDING`.
- The receiver requires sender permission `android.permission.DISABLE_HIDDEN_API_CHECKS` → only the adb shell can trigger it. A normal Quest app cannot (it would have to connect to the headset's own adbd over wireless debugging).
- Other actions: START_CASTING / STOP_CASTING / UPDATE_CASTING_CONFIG, SET_DEVICE_EYE_FOV (inward/outward/up/down), ENABLE/DISABLE_PANEL_STREAMING, UPDATE_CONNECTION_INFO.
- `capture_format` (`--es`): NORMAL (default) / **MAX** = the MAX_CAPTURE encoder preset, ≈200 Mbps, fps a bit lower (4128×2208 @90 → 79 fps / 190 Mbps; 5120×2880 SBS @60 → 57 fps / 209 Mbps) / ROLLING_BUFFER. The app's 码率 "极致" = MAX and adds `m` to the qsLast key.
- Other START extras: `rolling_buffer_duration`, `session_uuid`, `servers`, stabilisation `stabil_enabled`, `stabil_slerp_speed`, `stabil_dead_zone_speed`, `stabil_dead_zone_size`, `stabil_fov_crop` (not yet tested).
- `fov` is passed to the systemdriver as `video_capture_aspect_ratio_fov`.

### LocalConfig props (`dumpsys activity service com.oculus.magicislandcastingservice`; all reset on reboot)
- `debug.oculus.magic.maxCaptureWidth/Height` — default 2560×1440, **caps recording size**. WideQuest sets 8192×8192 (the codec limit, so always ≥ the request) before each start (v0.4; 3840 before).
- `captureBitrate` (default 30M), `captureFps`, `captureFormat`.
- Streaming: `maxWidth/maxHeight` (2560×1440), `bitrate` (5M), `minFps/maxFps` 30/60, `host` localhost, `port` 4445, `usb`, `enabled`, congestion-control props.
- `scalingFactor`, `cropLeft/Right/Top/Bottom`, `backgroundColor`, `audioCaptureBitrate` (160k).
- The service reads them at start → force-stop it after changing props.

### Measured
- Horizontal FOV with `fov 0` ≈ 80° (re-estimated 12-01 night from the fov 32 eye-box; the earlier ≈93° was a rough estimate), NOT the eye-buffer limit — `fov` > 0 reveals more (see below). ~~System recorder ≈ 64°~~ — wrong: 12-01 night the system recorder (stock 1920×1080 after a reboot, and 4K with props) matched the cast recording's framing (98–100%).
- ~~`fov` extra 0 / 32 / 45: no effect~~ — wrong (that test hit the sticky first-recording config). Re-tested 12-01 night from a clean service, 2160×2160 eye 1: `fov` widens the virtual camera (≈ degrees added: scale vs fov 0 = 0.566 at 32, 0.437 at 45). The fov 0 frame is cut by the eye buffer's narrow (nasal) side; fov 32 shows the full right-eye render: +32% to the right, +14% above, +29% below (in fov-0 widths), the rest is black (outside the eye buffer). Content box at fov 32 = x 467–2084, y 299–2046 of 2160² → crop it (and request a bigger size to keep detail). Quest助手's "32" = `--ef fov 32`. 60 / 90: black frames (earlier test, re-check).
- Aspect ratio matters once caps are raised: 21:9 only crops top/bottom; 4:3, the eye's native ~1440×1584, and portrait add vertical FOV (portrait 1080×1920 ≈ 1.8× the vertical of 16:9).
- ~~Encoder ceiling ≈ 3200×1800 @60~~ — wrong (12-01 pm): that was the sticky first-recording config below. Real limit = encoder throughput ≈ 900 MP/s: 3840×2160 @60/@90, 5120×2880 @60, 6400×3600 → 43 fps, 7680×4320 → 27 fps (30 at fps 30). Sizes above the `maxCaptureWidth/Height` caps are scaled down keeping aspect (4096×2048 under a 3840 cap → 3840×1920).
- **Sticky config:** the FIRST START_RECORDING of a service instance fixes size / fps / eye for every later recording of that instance (asked 1920×1080 after 3200×1800 → 3200×1800; mono after SBS → SBS). Only a force-stop resets it. WideQuest keeps `debug.oculus.magic.qsLast = <service pid>:<WxH@fps e eye>` and restarts when the same instance recorded something else. While casting the recording follows the cast layer instead (a changed layer is followed without restart).
- `eye` extra (→ systemdriver `video_capture_eye_selection`): 0 = left, 1 = right (default), **2 = both side by side** (left half = left eye, full-width SBS, each eye in the fov 0 framing), 3 = a single view with slightly different framing (unknown). Same for START_CASTING.
- `fps`: honoured up to the display refresh rate (72 / 90 measured; 120 → 90 at a 90 Hz display). `setprop debug.oculus.refreshRate 120` switches the display to 120 Hz live → 1920×1080 120 fps, 2560×1440 119, 3840×2160 110, 4128×2208 SBS 87 (encoder-bound). Clearing the prop (`''`) returns to 90 Hz. The app sets it only for fps > 90, marks it with `debug.oculus.magic.qsHz 1`, and clears it on stop.
- Codec limits (`/vendor/etc/media_codecs.xml`): avc / hevc encoders 8192×8192, bitrate ≤ 220M (avc) / 160M (hevc); decoders 8192×8192. Encoder throughput ≈ 900–1000 MP/s.
- `captureBitrate` 150M: static 4K ≈ 90 Mbps (60M → ≈37).
- Sizes that came out exactly as requested (11-30 / 12-01): 3200×1800, 2560×1440, 1920×1080, 1440×2560, 1080×1920, 2160×2160, 1440×1440, 2560×1920, 1920×1440, 1920×2560, 1440×1920 — all @60; also 2560×1440 @30 / @24 and 1440×2560 @30. Bitrate cap 20M → 22 Mbps measured.
- Start latency: broadcast → recording ≈0.3 s, but force-stop + restarting the service costs ≈2.5 s more. Only restart when caps/bitrate changed or the service isn't running for the current user (first start ≈3.7 s, later ≈1.4 s through the app).
- Bitrate up to the cap: static ≈31 Mbps (3200), ≈37 (4K), moving ≈49 Mbps at 60M.
- Files decode on macOS (AVAssetReader) up to 7680×4320 (H.264 level 6.1).
- **Pitfall:** requesting 4K while the cap was still 2560×1440 jammed the systemdriver capture; every later file lacked its moov atom. Only a headset reboot fixed it.

### Ultra-wide (v0.6, 2026-12-01 night)
Measured maps (12-02, 4K, left eye, Vision homographic registration between clips): [fov-map-0.jpg](fov-map-0.jpg), [fov-map-32.jpg](fov-map-32.jpg); clickable version with all six aspects: `tools/fov-map/index.html`.
- fov 0 4:3 / 3:4 / native (2064×2208) checked too: same rule (4:3 = y 480–3360, 3:4 = x 480–3360, native = x 125–3715 of the square).
- **fov 0: the long side always spans the same angle (≈80°).** 3840×2160 = the centre 3840×2160 of the 3840² frame (y 839–3000), 2160×3840 = its centre columns (x 839–3000), same pixel scale. So 16:9 loses top/bottom, 9:16 loses left/right; nothing is gained by changing aspect.
- **fov 0 square inside the fov 32 canvas** (same request size): the centre 56.6% (x, y 833–3007 of 3840), i.e. scale 0.566, centred on the view direction. Its nasal edge = the eye picture's nasal edge (fov 0 is cut by it).
Picture: [ultra-crop.jpg](ultra-crop.jpg) — standard (fov 0) vs the fov 32 canvas (eye picture in the middle, black around) vs the one crop per aspect (16:9 / 9:16 / native), real right-eye frames on a 2160² canvas.
- Eye box at `fov 32` in a square frame (right eye): x 0.217–0.965, y 0.139–0.947 of the frame; left eye mirrored in x. Box aspect 0.926 ≈ 2064×2208 = one eye's render (Quest助手 "原生 4128×2208" = both eyes). Angles ≈ 40° nasal + 54° temporal = 94° wide, 47° up + 53° down = 100° tall. fov 28 clips the box, 30 just fits, 32 used (1% inset).
- Scale vs fov 0 (same frame size): 0.704 @20, 0.566 @32, 0.437 @45 → fov ≈ degrees added to a ≈80° base.
- **`debug.oculus.magic.cropLeft/Right/Top/Bottom`** (fractions, read at service start) crop on the headset: the file is frame × (1 − crops), no re-encode, clean edges. They crop the cast stream too. WideQuest sets them on every restart (0 for 标准) and restarts the service when they differ (`cropDiffers`).
- App: `UltraWide.plan(source:ratio:eye:)` requests a square source (3840 / 3200 / 2880 / 2160, default 2880) and fits the chosen aspect into the eye box, centred on the frame centre, clamped to the box. E.g. 2880² → native 2096×2268, 16:9 2096×1178, 9:16 1276×2268. 3D stays 标准 (both eyes' boxes differ).
- While casting, a framing / eye change restarts the service (≈2 s gap); the receiver keeps the new connection and ignores the old one's StopCasting (only the current talker counts). The connect timer's generation is bumped BEFORE the restart, or the older start timer fires during it.

### Files
- `/storage/emulated/<U>/Documents/Casting_Video_<ms>.mp4` (ms = headset clock at start; MediaStore `date_added` = start too).
- Multi-user headsets: current user from `am get-current-user`. Other users' storage isn't readable via `/storage/emulated/<U>`; use `content query/read --user <U> --uri content://media/external/video/media[/<id>]`. A stopped user needs `am start-user <U>`.
- Quest助手's "启动Cast屏幕录制" button sends START_RECORDING with no extras → 1310×1440 portrait @30.

- **Recording audio (12-02 night)**: cast recordings carry only app/system sound (playback capture of MEDIA + GAME; the service logs "Creating AudioCaptureManager without mic audio support" — mic is gated by the server flag `magic_casting:support_mic_audio`, no intent extra found). `MediaManager` waits ≈2 s after START_RECORDING for the first audio buffer; if none arrives it logs **"Timed out waiting for audio track to initialize"** and writes a video-only file — sound that starts later is lost for the whole clip. A recording-only session (no cast) never starts `AppAudioCapture` at all in the logs; a START_CASTING (even one whose connect fails) starts it, but the test recording still timed out (the source may have been silent; StreamingManager starts muted until the host sends SetAudioState 2). Clips with audio so far were made with sound already playing (e.g. 12-01 211945 during a 180 video, 12-02 215649 in Photon at −16 dB). **Why (dexdump of the APK, 12-02 night):** `CastingController.startCapturingAudioIfNeeded` (the only `AudioCaptureManager.startCapture` call) runs from `startReceivingFrames`, i.e. a cast; and `StreamingManager`'s audio callback returns early unless the layer is registered **and active** (`Layer.getIsActive`, set by the host's ActivateLayer 301), then hands samples to `MediaManager.enqueueAudioData` when `isCapturingAudio` — before and independent of `mAudioMuted` (mute only gates the AudioSegment stream). So a recording gets sound only while a connected cast has its layer active. **Fix (app):** a recording without the preview first opens a background cast (stream long side ≤ 960, ≤ 4 Mbps), waits for it to connect, records on the cast path, and closes the cast after the file is pulled. Verified: 16:9 4K and 3D 5120×2560 @60 (59.7 fps) both get an AAC track even in silence (−91 dB), and the 12-02 215649 clip made during the preview has real sound (−16 dB). Costs ≈3 s more before recording starts.
- System recorder (MetaCam) records app audio in-process (`InProcessAppAudioCapture`, privileged) and the mic per the system camera setting (`includeMic false` by default). A cast recording started while MetaCam records got no audio (12-02 215850).

## Live cast (what the preview uses) — verified 2026-12-01
- `adb reverse tcp:4445 tcp:4445`, fresh service (force-stop + start-foreground-service), then broadcast `START_CASTING` with the same extras as recording (`width height fps eye fov`). Stop: `STOP_CASTING`.
- The headset is a TCP **client** to LocalConfig `host:port` (localhost:4445) and opens **two** sockets. It writes on one; it reads what the host sends on the other (send on the socket that hasn't sent anything).
- No encryption / invite handshake needed in practice: the headset just starts sending.
- Packet (all on topic 2): 8-byte **little-endian** header `u8 flags (0x10; |0x08 = padded, last payload byte = pad count), u8 topic (2), u16 words (payload/4 + 1), u16 seq, u16 0`, then payload.
- Headset → host datagram: packet `"MGIK" + u32 LE n`, then n packets: the 24-byte **big-endian** header `appId, datagramId, messageId, index, total, qos(2)`, then the message chunk(s). Chunks with the same messageId and index 0..total-1 concatenate.
- Host → headset: ONE packet = 24-byte header (echo the headset's `appId`, else it crashes the service: "Received message for X but expected Y") + message. Sending an `MGIK` packet to the headset crashes it too.
- Messages (big-endian, int32 type first): headset sends 1 Handshake (`1, "tcpclient,localhost,4445"`), 300 LayerConfiguration (`layerId, w, h, …, "eye_buffer"`), 3 Ping every 200 ms (`ms`), 100 VideoSegment (`layerId, gopIndex, canonicalIndex` + Annex-B H.264), 305 after a recording is saved (path), 8 on stop. Host sends **301 ActivateLayer (`layerId`) — required, video starts right after** — and 4 Pong (`ms`).
- Video: H.264 High, SPS/PPS (32 B) + one IDR, then P frames only; a new size gives a new SPS + IDR. No timestamps → display on arrival.
- **Layer size = recording size.** A START_RECORDING during a cast records at the *cast layer* size, not its own width/height (asked 3200×1800, got 1920×1080). So the app casts with the recording's size and shrinks only the stream with `debug.oculus.magic.scalingFactor` (0.5 → 1600×900 stream, recording still 3200×1800 @60; both encoders at 60 fps).
- `maxWidth/maxHeight` (default 2560×1440) clamp the stream **per axis** (1920 cap on a 3200×1800 layer → squashed 1920×1800) → app sets both to 3840.
- `scalingFactor` and `bitrate` are read when an encoder is built. `UPDATE_CASTING_CONFIG` only builds a new encoder when the size changes; the same size is ignored → change the height by 8 px, wait ≥0.5 s, send the real size (back-to-back broadcasts drop the second).
- Stream size at scalingFactor 1: **3840×2160 @60 works** for the cast (recording tops out at 3200×1800), but detail ≈ the 3200 frame upscaled (docs/limits.md).
- Audio: StreamingManager starts with `mAudioMuted = true`; host message 503 SetAudioState(int: **2 = ON**, logs "Unmuted audio") unmutes. AudioSegment (102) is only sent for a batch with a non-zero sample, and the capture is a REMOTE_SUBMIX of MEDIA + GAME usages (no system sounds) → nothing arrives in silence. Real audio packets not yet received (no way to play media in the headset during the test).
- Measured: 60 fps steady; `bitrate` 8M → ≈6–8.5 Mbps, 2M → ≈1.5 Mbps; 4K static at 40M → 21.6, at 80M / 150M → ≈38; stream continues through a recording.
- `maxFps` (default 60) caps the stream fps; set to 90 → 90.3 fps at 1920×1080 and 3840×2160 SBS. The app sets it to max(60, fps).
- Cast + record together (12-01): SBS 3840×2160 both @60; mono 4K @90 both @90; 5120×2880 recording + 3840 stream @60. A full-res 4K stream + 4K recording share the encoder: recording bitrate 34 → 20 Mbps.
- Recording during a cast takes the fast path only if nothing forces a service restart (caps/bitrate already set). The app sets the capture props when casting starts; if a restart is still needed it re-sends START_CASTING before START_RECORDING and the receiver accepts the reconnect.
- Starting a cast **after** a recording created the streamer would not connect (the streamer is reused) → the app always restarts the service for a cast and doesn't allow starting a cast during a recording.
- Physical display capture (`screencap`, `screenrecord`) is black / distorted when the headset isn't worn; the cast path doesn't care.

## System recorder (MetaCam, Meta button + trigger) — verified 2026-12-01 pm
- Service `com.oculus.metacam/.capture.CaptureService`. **Startable from adb** once `setprop debug.oculus.command_line_media_capture true`:
  - start: `am start-foreground-service --user <U> -n com.oculus.metacam/.capture.CaptureService -a START_RECORDING_CONTROLLER_SHORTCUT`
  - stop: same with `-a STOP_INTERNAL_CAPTURE_TO_DISK`. A second START starts a NEW file, it doesn't toggle.
  - other actions: TAKE_SCREENSHOT, START_SPATIAL_VIDEO_CAPTURE_CONTROLLER_SHORTCUT (passthrough-only MV-HEVC 1728×1728 with Apple spatial metadata), START_DEBUG_STREAM, SAVE_INSTANT_REPLAY_CLIP, START_PANEL_CAPTURE_TO_DISK.
- Props: `debug.oculus.capture.width/height/fps/bitrate`, `debug.oculus.fullRateCapture` (needed above 60 fps). Logcat `CaptureSessionManager` prints the values it really used.
- Always **HEVC**, VFR (few frames when nothing moves); `capture.codec` has no effect. Real bitrate ≈ 0.65× the request (150M → 98.7 Mbps).
- Measured: 7680×4320 @30 (asked 60 → ≈55 fps), 5120×2880 @60, 4128×2208 @60, 3840×3840 @30 (old cap) → @60 = 59.7 fps (12-02, ≈885 MP/s, used by the 方形母版 preset), 3840×2160 @90 with fullRateCapture, 3840×2160 @120 → 119 fps with the display at 120 Hz (re-checked after a reboot 12-01 night).
- The first 8K recording after a headset boot produced no file; the retry right after worked. Other sizes worked first time.
- Framing = the cast's `fov 0` framing (SIFT 12-01 night: scale 1.00 vs a cast 4K; the old "≈64°" was a bad measurement), no fov control. Eye comes from the user preference `capture_eye_selection` (left / right only, no SBS); `debug.oculus.screenCaptureEye` is ignored. `eyeFovInward/Outward`, `headsetOverride` + `captureFovDegrees` didn't widen it.
- Props also apply to recordings the user starts with Meta button + trigger; they reset on reboot.
- Files: `Oculus/VideoShots/com.oculus.vrshell-YYYYMMDD-HHMMSS.mp4` (MediaStore `relative_path LIKE 'Oculus/VideoShots%'`).
- **Never force-stop `com.oculus.vrshell`** while the cast service runs: afterwards its recordings were empty (`_size` NULL) until the service restarted, and fps / eye requests were ignored (90 fps, SBS) until a reboot.
- **Pitfall — spatial camera sticks:** START_SPATIAL_VIDEO_CAPTURE_CONTROLLER_SHORTCUT sets MetaCam's cached camera id to `70` (pref `selected_multiview_camera_id`). From then on EVERY system recording uses it (`encoderSettings: MVHEVC`, "Camera is not available: entire_screen") and with no spatial environment the files come out broken (no moov). It is only reset by BootCompletedReceiver (not exported), by picking the normal view in the headset's camera menu, or when a spatial capture's environment is destroyed. `oculuspreferences` needs root. The app greps logcat for `encoderSettings` right after start and stops with a message when it sees MVHEVC. Don't fire the spatial shortcut in tests.
- The app (工具 page, `POST /api/sys` toggle, `set?sysPreset=WxH@fps&sysBitrate=`) refuses to run it alongside a cast recording / cast (same encoder).

## Other
- adb servers: USB transport can sit on :5037 or :5038 (Quest助手 runs its own adb on 5038).
- Keep awake: `am broadcast --user 0 -a com.oculus.vrpowermanager.prox_close` + `svc power stayon true`. Undo: `svc power stayon false` + `automation_disable` broadcast (+ `input keyevent SLEEP` to sleep now).
- `screencap` = raw lens-distorted eye buffers 4128×2208.
- Recordings tilt ≈4° (head roll) → auto-level is a v0.2 feature.
