# WideQuest

**A Mac app that records your Meta Quest 3 in any aspect ratio, ultra-wide or 3D. It also live-previews the headset. You don't install anything on the headset.**

[中文说明](#中文说明) · [How it works](docs/capture-internals.md) · [Limits](docs/limits.md) · [FOV map](tools/fov-map/)

![WideQuest](docs/screenshot-en.jpg)

The built-in recorder gives you one standard framing (about 80° wide). WideQuest drives the headset's own cast service over `adb`, so it can ask for things the system UI doesn't offer:

- **Ultra-wide (超广角)**: this is the whole picture one eye renders, about 94°×100°, so you get more on every side. The headset crops away the black edge itself, so there is no re-encode.
- **Any aspect ratio**: 16:9, 9:16, 1:1, 4:3, 3:4, or the native eye shape (2064×2208). Sizes go up to 5120×2880, at 24–120 fps.
- **3D**: both eyes side by side (left | right) at up to the display resolution of 4128×2208. Files are tagged `_LR` for VR players.
- **Five one-click presets**:

  | Preset | Settings | Size | Field of view |
  |---|---|---|---|
  | Landscape | 16:9, standard | 3840×2160 | 80°×51° |
  | Vertical short | 9:16, ultra-wide | 1276×2268 | 67°×98° |
  | Square master | 1:1, standard | 3840×3840 @60 | 80°×80° |
  | Widest view | native shape, ultra-wide | 2096×2268 | 92°×98° |
  | 3D video | side by side | 4128×2208 | 76°×80° per eye |

  Square master is for cropping to any shape later. Everything else is in the collapsible **Custom settings** panel on the right.
- **Live preview**: one click shows the headset's cast stream (H.264, up to 4K / 90 fps) in the viewfinder. It uses the same aspect, framing and 3D mode as the recording and keeps running while you record. You can pop it out into its own window or go full screen on any display.
- **Built-in recorder from the Mac**: start the system recorder from the app (HEVC, up to 8K @30 / 4K @120) and import its clips.
- **Library**: recordings land in `~/Movies/WideQuest/` or a folder you choose. You can filter them (landscape / portrait / square / 3D) and play them full screen.
- **Remote page**: start and stop recording from the headset browser or a phone on the same Wi-Fi. Scan the QR code in the app; the link carries a random token. The page uses the app's language (Chinese or English).
- **Connections**: USB is detected automatically. You can switch to Wi-Fi adb with one click, connect by hand, or use a pairing code. Keep-awake while recording, auto-stop timer.
- **Under the hood**: a log shows every `adb` command the app sends. The UI is in Chinese or English.

## Build

Requirements:
- macOS 14+.
- Xcode installed (only its toolchain is used; the Command Line Tools alone lack the SwiftUI macro plugins).
- `adb` (Android platform-tools, e.g. `brew install android-platform-tools`). You can also point the `QS_ADB` env var at it.

```
git clone https://github.com/yibo365/WideQuest.git
cd WideQuest
scripts/bundle.sh --open      # builds build/WideQuest.app (ad-hoc signed) and opens it
```

No release builds are provided; build it yourself, it takes about a minute. The headset needs **Developer Mode** on and USB debugging allowed.

## How it works

Everything was measured on a real Quest 3 and is written down in [docs/capture-internals.md](docs/capture-internals.md):

- the cast service's intents and extras (`width`, `height`, `fps`, `fov`, `eye`);
- the `debug.oculus.magic.crop*` props;
- the encoder limit (about 900 MP/s);
- the live-cast protocol;
- multi-user storage;
- pitfalls to avoid.

[docs/limits.md](docs/limits.md) compares casting, cast recording and the system recorder. [docs/testing.md](docs/testing.md) lists what was verified and how.

[`tools/fov-map/`](tools/fov-map/) is a small web page. It draws each aspect ratio's rectangle on real standard (fov 0) and ultra-wide (fov 32) frames. Open `fov-map.html` to see what each setting captures.

## Notes

- This is an unofficial tool, not affiliated with or endorsed by Meta. "Meta Quest" is a trademark of Meta Platforms, Inc.
- It relies on undocumented headset services and debug properties. A system update can change or break them.
- It has only been tested on Quest 3.

## License

[MIT](LICENSE)

---

## 中文说明

![WideQuest 中文界面](docs/screenshot-zh.jpg)

一个 Mac 应用，用 `adb` 直接调用 Quest 3 自带的投屏服务来录屏，头显里不用装任何东西。

- **超广角**：录下一只眼睛渲染的全部画面（约 94°×100°）。系统录屏是标准取景，约 80°。头显会自己裁掉黑边，不用重新编码。
- **任意画幅**：16:9、9:16、1:1、4:3、3:4、原生比例。最高 5120×2880，24–120 fps。
- **3D**：左右眼并排，最高 4128×2208，文件名带 `_LR`。
- **5 个一键预设**：横屏视频、竖屏短视频、方形母版、最大视野、3D 视频。其余参数在右侧可以收起的「自定义设置」里调。
- **实时预览**：一键看头显画面，录制时也不断。可以弹出成单独窗口，或者全屏。
- **系统录屏**：从 Mac 上启动系统录屏（最高 8K @30），录完导入。
- **其他**：文件库、手机或头显浏览器遥控页（扫码打开）、USB 自动识别、一键切 Wi-Fi、录制时头显常亮、定时停止。界面可选中文或英文。

**编译**：需要 macOS 14+ 和 Xcode（只用它的工具链），还要装 `adb`。然后运行：

```
scripts/bundle.sh --open
```

不提供打包好的安装包。头显要打开开发者模式，并允许 USB 调试。

**原理**：全部写在 [docs/capture-internals.md](docs/capture-internals.md)，三种录法的区别见 [docs/limits.md](docs/limits.md)。[`tools/fov-map/`](tools/fov-map/) 是一个取景范围网页，能看清每种画幅在标准和超广角下各录到哪一块。

**说明**：
- 这是非官方工具，与 Meta 无关。
- 它用的是头显里没有公开文档的服务和调试参数，系统更新后可能失效。
- 目前只在 Quest 3 上测过。
- 许可证：MIT。
