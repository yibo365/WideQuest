# fov-map — 标准 vs 超广角取景范围（演示用网页）

Open **`fov-map.html`** — one file with both photos inlined, works on double-click or sent to another Mac. It is built from `index.html` + the two jpgs by `python3 build.py` (rerun after editing index.html; `index.html` alone only shows the photos when served from this folder, e.g. `python3 -m http.server 5411`). Two real 4K left-eye frames from a Quest 3
(Horizon home with the Settings panel open in front): `fov0.jpg` = standard framing (fov 0, 3840²), `fov32.jpg` =
the raw ultra-wide canvas (fov 32, 3840², no crop).

- **同比例对比** (default, key C): pick one aspect → left: the fov 32 canvas with the ultra-wide rect (solid) and the
  standard rect (dashed); right: both files at the same angle scale (dashed = what standard covers) and the gain in
  degrees. 铺满显示 (L) shows both at their own full size instead.
- Other views (标准 / 超广角 / 并排): click 16:9 / 9:16 / 1:1 / 4:3 / 3:4 / 原生 to add or remove that aspect's rectangle.
- Overlays: 画面边界 (the eye picture at fov 32), 标准范围 (where fov 0 sits inside fov 32), 标准同比例框 (the
  same aspect at fov 0, dashed, inside the fov 32 canvas), 暗化框外, 角度.
- Keys: 1–6 aspects · F switch · B side by side · E/S/G/D/A overlays · P 轮播 (one aspect at a time, dimmed) · H hide controls.
- Link presets for recordings: `fov-map.html?cmp=9:16&clean=1` or `fov-map.html?view=32&on=16:9,9:16&dim=1&ghost=1&clean=1`.

Geometry (docs/capture-internals.md → Ultra-wide): fov 0 long side ≈ 80°, other aspects are centre crops; fov 0 frame =
centre 56.6% of the fov 32 canvas; ultra crops use the same formula as `UltraWide.plan` (left eye, 1% inset).
Angles assume a pinhole camera with the fov 0 long side = 80°.
