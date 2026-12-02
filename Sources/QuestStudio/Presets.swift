import Foundation

struct VideoSize: Hashable, Codable {
    let w: Int
    let h: Int
    /// true = this exact size was recorded on a real Quest 3 and came out at the requested size
    var verified: Bool = false
    var label: String { "\(w)×\(h)" }
    var megapixels: Double { Double(w * h) / 1e6 }
    /// "4K" / "2K" / "1080P" … by pixel count, converted to the 16:9 width with the same number of pixels
    /// (so 2880×2880 = 4K-class, 2160×3840 = 4K). Steps split at the geometric middle between neighbours.
    var grade: String {
        let eq = (Double(w * h) * 16 / 9).squareRoot()
        let steps: [(Double, String)] = [(1280, "720P"), (1920, "1080P"), (2560, "2K"), (3200, "3K"), (3840, "4K"), (5120, "5K"), (6400, "6K"), (7680, "8K")]
        var best = steps[0]
        for s in steps where abs(log(s.0 / eq)) < abs(log(best.0 / eq)) { best = s }
        return best.1
    }
}

/// Aspect ratios offered for cast ("内录") recording.
/// 标准 framing: horizontal FOV is fixed (≈80°) by the cast path's `fov 0`; taller ratios ADD vertical FOV.
/// The encoder's limit is pixel throughput (≈900 MP/s: 5120×2880 @60, 3840×2160 @90); sizes are capped by
/// `maxCaptureWidth/Height` (the app sets 8192, always above the request). In 3D the aspect is PER EYE
/// (frame = two of them side by side). `native` = one eye's display panel, 2064×2208.
enum Aspect: String, CaseIterable, Identifiable, Codable {
    case r16x9 = "16:9", r9x16 = "9:16", r1x1 = "1:1", r4x3 = "4:3", r3x4 = "3:4", native = "native"
    var id: String { rawValue }

    var label: String {
        switch self {
        case .r16x9: return tr("横屏 16:9")
        case .r9x16: return tr("竖屏 9:16")
        case .r1x1: return tr("方形 1:1")
        case .r4x3: return "4:3"
        case .r3x4: return tr("竖 3:4")
        case .native: return tr("单眼原生")
        }
    }
    /// short ratio text for cards / file names
    var ratioText: String { self == .native ? tr("原生") : rawValue }
    /// width / height of one eye's picture
    var ratio: Double {
        if self == .native { return 2064.0 / 2208.0 }
        let p = rawValue.split(separator: ":").compactMap { Double($0) }
        return p[0] / p[1]
    }
    var fileTag: String { self == .native ? "native" : rawValue.replacingOccurrences(of: ":", with: "x") }

    var use: String {
        switch self {
        case .r16x9: return tr("YouTube / B站 正片")
        case .r9x16: return tr("Shorts / 抖音 / 视频号：就是横屏转 90°，上下多、左右少")
        case .r1x1: return tr("Instagram / X 方图")
        case .r4x3: return tr("接近单眼原生画幅，上下更高")
        case .r3x4: return tr("小红书竖图比例")
        case .native: return tr("和头显屏幕一样：每只眼 2064×2208（约 0.93:1），3D 就是 4128×2208 = 头显显示分辨率")
        }
    }

    /// Flat resolution tiers, largest first. The biggest ones run into the encoder (≈900 MP/s, see
    /// `expectedFps`). Above ≈3200 the extra pixels are mostly upscaling of passthrough / eye buffers (docs/limits.md).
    var tiers: [VideoSize] {
        switch self {
        case .native: return [VideoSize(w: 2064, h: 2208, verified: true), VideoSize(w: 1548, h: 1656, verified: true)]
        case .r16x9: return [VideoSize(w: 5120, h: 2880, verified: true), VideoSize(w: 3840, h: 2160, verified: true), VideoSize(w: 3200, h: 1800, verified: true), VideoSize(w: 2560, h: 1440, verified: true), VideoSize(w: 1920, h: 1080, verified: true)]
        case .r9x16: return [VideoSize(w: 2880, h: 5120, verified: true), VideoSize(w: 2160, h: 3840, verified: true), VideoSize(w: 1440, h: 2560, verified: true), VideoSize(w: 1080, h: 1920, verified: true)]
        case .r1x1: return [VideoSize(w: 3840, h: 3840, verified: true), VideoSize(w: 2880, h: 2880, verified: true), VideoSize(w: 2160, h: 2160, verified: true), VideoSize(w: 1440, h: 1440, verified: true)]
        case .r4x3: return [VideoSize(w: 3840, h: 2880, verified: true), VideoSize(w: 2880, h: 2160, verified: true), VideoSize(w: 2560, h: 1920, verified: true), VideoSize(w: 1920, h: 1440, verified: true)]
        case .r3x4: return [VideoSize(w: 2880, h: 3840, verified: true), VideoSize(w: 2160, h: 2880, verified: true), VideoSize(w: 1920, h: 2560, verified: true), VideoSize(w: 1440, h: 1920, verified: true)]
        }
    }

    /// 3D (left | right eye side by side, `eye 2`). Each eye has this aspect. The 5K tiers play on Quest
    /// (decoder 8192) and Macs; ≤ 3840 is the safe choice for phones / older players.
    var stereoTiers: [VideoSize] {
        switch self {
        case .native: return [VideoSize(w: 4128, h: 2208, verified: true), VideoSize(w: 3096, h: 1656, verified: true)]
        case .r16x9: return [VideoSize(w: 5120, h: 1440, verified: true), VideoSize(w: 3840, h: 1080, verified: true), VideoSize(w: 2560, h: 720, verified: true)]
        case .r9x16: return [VideoSize(w: 2880, h: 2560, verified: true), VideoSize(w: 2160, h: 1920, verified: true), VideoSize(w: 1440, h: 1280, verified: true)]
        case .r1x1: return [VideoSize(w: 5120, h: 2560, verified: true), VideoSize(w: 3840, h: 1920, verified: true), VideoSize(w: 2880, h: 1440, verified: true)]
        case .r4x3: return [VideoSize(w: 5120, h: 1920, verified: true), VideoSize(w: 3840, h: 1440, verified: true), VideoSize(w: 2560, h: 960, verified: true)]
        case .r3x4: return [VideoSize(w: 4320, h: 2880, verified: true), VideoSize(w: 2880, h: 1920, verified: true), VideoSize(w: 1920, h: 1280, verified: true)]
        }
    }

    func tiers(stereo: Bool) -> [VideoSize] { stereo ? stereoTiers : tiers }

    /// Tier picked when switching to this aspect: 4K for flat 16:9 / 9:16 (5K stays one click up),
    /// otherwise the largest.
    func defaultTierIndex(stereo: Bool) -> Int {
        guard !stereo, self == .r16x9 || self == .r9x16 else { return 0 }
        return tiers.firstIndex { max($0.w, $0.h) <= 3840 } ?? 0
    }

}

/// Which eye a flat recording shows (the headset's `eye` extra: 0 = left, 1 = right).
enum EyeSide: String, CaseIterable, Identifiable, Codable {
    case left, right
    var id: String { rawValue }
    var label: String { self == .left ? tr("左眼") : tr("右眼") }
    var eye: Int { self == .left ? 0 : 1 }
}

/// 标准 = the cast service's default framing (`fov 0`): a symmetric frustum, ≈80° across a square / 16:9 frame,
/// cut by the eye buffer's narrow (nasal) side. 超广角 = one eye's whole render (≈94° × 100°): `fov 32` on a
/// square request, then the headset's own crop props remove the black outside the eye buffer (docs/capture-internals.md).
enum Framing: String, CaseIterable, Identifiable, Codable {
    case wide, ultra
    var id: String { rawValue }
    var label: String { self == .wide ? tr("标准") : tr("超广角") }
    var note: String {
        self == .wide
            ? tr("投屏服务的默认取景（fov 0）：正中一个对称的框，水平约 80°，系统录屏也是这个取景。")
            : tr("单只眼的全部渲染视野（约 94°×100°）：比标准多出外侧、上面和下面一圈。头显用 fov 32 录正方形、自己裁掉黑边，不用二次编码。左右眼多出来的方向相反（右眼多右边，左眼多左边）。")
    }
    var fov: Int { self == .ultra ? UltraWide.fov : 0 }
}

/// Where one eye's render sits in a SQUARE frame recorded with `fov 32` (fractions of the frame, right eye;
/// the left eye is mirrored). Measured 12-01 on a Quest 3: x 0.217–0.965, y 0.139–0.947, the box's aspect
/// 0.926 ≈ the eye buffer's 2064×2208. Same box for every request size.
enum UltraWide {
    static let fov = 32
    static let x0 = 0.217, x1 = 0.965, y0 = 0.139, y1 = 0.947
    /// the eye buffer's edge is soft and a few pixels are black: stay this far inside
    static let inset = 0.01
    /// square request sizes (S×S); the output is the crop. 2880 → ≈2090×2260 ≈ the eye buffer's own detail
    static let sources = [3840, 3200, 2880, 2160]
    static let defaultSource = 2880

    struct Crop: Equatable { var left = 0.0, right = 0.0, top = 0.0, bottom = 0.0 }

    /// Output size + headset crop for one eye (0 left / 1 right) from an S×S frame, at aspect `ratio`
    /// (nil = the whole eye). The crop is centred on the view direction (frame centre), kept inside the box.
    static func plan(source sz: Int, ratio: Double?, eye: Int) -> (size: VideoSize, crop: Crop) {
        let S = Double(sz)
        var bx0 = (x0 + inset) * S, bx1 = (x1 - inset) * S
        if eye == 0 { (bx0, bx1) = (S - bx1, S - bx0) }
        let by0 = (y0 + inset) * S, by1 = (y1 - inset) * S
        let bw = bx1 - bx0, bh = by1 - by0
        var w = bw, h = bh
        if let r = ratio { if bw / bh > r { w = bh * r } else { h = bw / r } }
        let wi = Int(w / 2) * 2, hi = Int(h / 2) * 2
        func place(_ size: Int, _ lo: Double, _ hi: Double) -> Int {
            let c = S / 2 - Double(size) / 2
            return Int(min(max(c, lo), hi - Double(size)).rounded())
        }
        let left = place(wi, bx0, bx1), top = place(hi, by0, by1)
        let crop = Crop(left: Double(left) / S, right: Double(sz - left - wi) / S,
                        top: Double(top) / S, bottom: Double(sz - top - hi) / S)
        return (VideoSize(w: wi, h: hi, verified: true), crop)
    }
}

struct RecordSettings: Codable, Equatable {
    var aspect: Aspect = .r16x9
    var tierIndex: Int = Aspect.r16x9.defaultTierIndex(stereo: false)   // 4K
    var fps: Int = 60
    var bitrateMbps: Int = 60
    var framing: Framing = .wide
    /// 3D: both eyes side by side (left | right), `eye 2` on the headset. Always the 标准 framing.
    var stereo: Bool = false
    /// flat recordings: which eye
    var eyeSide: EyeSide = .right

    /// Never above the display refresh rate (90 Hz normally). 120 → the app switches the display to 120 Hz
    /// (`debug.oculus.refreshRate`) for the recording and clears it afterwards.
    static let fpsOptions = [24, 30, 60, 72, 90, 120]
    /// 200 = the cast path's MAX_CAPTURE preset (`capture_format MAX`, ≈200 Mbps, fps a little lower).
    /// Static scenes: 60M cap → ≈37 Mbps at 4K, 150M → ≈90.
    static let bitrateOptions = [20, 30, 45, 60, 100, 150, 200]
    static let maxBitrate = 200
    /// encoder throughput, pixels/s (H.264 on the XR2 Gen 2; 5120×2880 @60 and 3840×2160 @110 measured)
    static let encoderPixelsPerSec = 920_000_000.0

    init() {}
    init(from d: Decoder) throws {   // tolerant: settings saved by older versions lack newer keys
        let c = try d.container(keyedBy: CodingKeys.self)
        aspect = (try? c.decode(Aspect.self, forKey: .aspect)) ?? .r16x9
        tierIndex = (try? c.decode(Int.self, forKey: .tierIndex)) ?? aspect.defaultTierIndex(stereo: false)
        fps = (try? c.decode(Int.self, forKey: .fps)) ?? 60
        bitrateMbps = (try? c.decode(Int.self, forKey: .bitrateMbps)) ?? 60
        framing = (try? c.decode(Framing.self, forKey: .framing)) ?? .wide
        stereo = (try? c.decode(Bool.self, forKey: .stereo)) ?? false
        eyeSide = (try? c.decode(EyeSide.self, forKey: .eyeSide)) ?? .right
    }

    var effectiveFraming: Framing { stereo ? .wide : framing }
    var isUltra: Bool { effectiveFraming == .ultra }
    private var ultraRatio: Double? { aspect == .native ? nil : aspect.ratio }
    private var tierPos: Int { min(max(tierIndex, 0), tiers.count - 1) }
    /// OUTPUT sizes (what the file will be)
    var tiers: [VideoSize] {
        isUltra ? UltraWide.sources.map { UltraWide.plan(source: $0, ratio: ultraRatio, eye: eye).size } : aspect.tiers(stereo: stereo)
    }
    var size: VideoSize { tiers[tierPos] }
    /// what we ask the headset for (ultra: the S×S frame before its crop)
    var request: VideoSize {
        guard isUltra else { return size }
        let s = UltraWide.sources[min(tierPos, UltraWide.sources.count - 1)]
        return VideoSize(w: s, h: s)
    }
    var crop: UltraWide.Crop {
        guard isUltra else { return UltraWide.Crop() }
        return UltraWide.plan(source: request.w, ratio: ultraRatio, eye: eye).crop
    }
    var fov: Int { effectiveFraming.fov }
    /// tier picked after changing aspect / 3D / framing
    var defaultTierIndex: Int {
        isUltra ? (UltraWide.sources.firstIndex(of: UltraWide.defaultSource) ?? 0) : aspect.defaultTierIndex(stereo: stereo)
    }
    /// the headset's `eye` extra: 0 = left, 1 = right (default), 2 = both side by side
    var eye: Int { stereo ? 2 : eyeSide.eye }
    var isMax: Bool { bitrateMbps >= Self.maxBitrate }
    /// what the encoder can really deliver at this size (≈900 MP/s), never above the request
    var expectedFps: Int { min(fps, Int(Self.encoderPixelsPerSec / Double(size.w * size.h))) }
    static func bitrateLabel(_ b: Int) -> String { b >= maxBitrate ? tr("极致") : "\(b)M" }
    var summary: String {
        "\(stereo ? "3D " : "")\(aspect.ratioText) \(size.label) @\(fps) · \(isMax ? tr("极致 MAX") : "\(bitrateMbps) Mbps") · \(stereo ? tr("左右眼并排") : "\(framing.label) \(eyeSide.label)")"
    }
}

/// Live-cast preview quality. The cast LAYER is always the recording size (so a recording started while
/// casting comes out at the right size and the preview shows the exact framing); the stream is scaled
/// down by `debug.oculus.magic.scalingFactor` so the preview long side ≈ `longSide`.
enum PreviewQuality: String, CaseIterable, Identifiable, Codable {
    case smooth, standard, high, full
    var id: String { rawValue }
    var label: String {
        switch self {
        case .smooth: return tr("流畅")
        case .standard: return tr("标准")
        case .high: return tr("高清")
        case .full: return tr("原画")
        }
    }
    /// 原画 = scale 1: the stream is the recording size itself (up to 3840×2160 @60/90 verified)
    var longSide: Int {
        switch self {
        case .smooth: return 960
        case .standard: return 1280
        case .high: return 1920
        case .full: return 3840
        }
    }
}

struct CastSettings: Codable, Equatable {
    var quality: PreviewQuality = .standard
    var bitrateMbps: Int = 8
    /// 原画 4K needs ≈20–40 Mbps (static scene at an 80M cap measured 38 Mbps)
    static let bitrateOptions = [2, 4, 8, 16, 30, 50]
}

/// What we send to the headset for a live cast.
struct CastConfig: Equatable {
    var layer: VideoSize
    var fps: Int
    var scale: Double
    var bitrateMbps: Int
    var eye: Int
    var maxQuality: Bool
    var fov: Int
    var crop: UltraWide.Crop

    init(record s: RecordSettings, cast c: CastSettings) {
        layer = s.request
        fov = s.fov
        crop = s.crop
        fps = s.fps
        eye = s.eye
        maxQuality = s.isMax
        scale = min(1, Double(c.quality.longSide) / Double(max(s.request.w, s.request.h)))
        bitrateMbps = c.bitrateMbps
    }
    /// stream size the headset will send (it rounds, so the receiver reports the real one)
    var streamLabel: String {
        "\(Int(Double(layer.w) * (1 - crop.left - crop.right) * scale))×\(Int(Double(layer.h) * (1 - crop.top - crop.bottom) * scale))"
    }
}


/// System recorder (MetaCam, the Meta-button recorder): same framing as 标准 (re-measured 12-01), HEVC, VFR. Started from the Mac with
/// `debug.oculus.command_line_media_capture true` + CaptureService intents (docs/capture-internals.md).
/// The same props also apply when the user records with Meta button + trigger.
struct SystemRecPreset: Hashable, Identifiable {
    let w: Int, h: Int, fps: Int
    var id: String { "\(w)x\(h)@\(fps)" }
    var label: String { "\(w)×\(h) @\(fps)" }
    var tag: String {
        switch (w, fps) {
        case (7680, _): return "8K"
        case (5120, _): return "5K"
        default: return w == h ? tr("方形") : "4K"
        }
    }
    /// all measured 12-01: 8K @30 exact (@60 → ≈55 fps), 5K @60, 4K @90 (full-rate), 3840² @30; 120 needs 120 Hz
    static let all: [SystemRecPreset] = [
        .init(w: 7680, h: 4320, fps: 30), .init(w: 5120, h: 2880, fps: 60), .init(w: 3840, h: 2160, fps: 120),
        .init(w: 3840, h: 2160, fps: 90), .init(w: 3840, h: 2160, fps: 60), .init(w: 3840, h: 3840, fps: 30),
    ]
}

struct SystemRecSettings: Codable, Equatable {
    var presetID = "5120x2880@60"
    /// the request; MetaCam really writes ≈0.65× of it (150M → ≈99 Mbps)
    var bitrateMbps = 150
    static let bitrateOptions = [45, 100, 150]
    var preset: SystemRecPreset { SystemRecPreset.all.first { $0.id == presetID } ?? SystemRecPreset.all[1] }
    var summary: String { tr("系统录屏 \(preset.label) · \(bitrateMbps)M") }
}
