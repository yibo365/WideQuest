// Puts a raw window capture (from `-qsSnapshotUI`, no frame / corners) into a macOS-style shot:
// rounded window corners, hairline border, soft drop shadow, gradient backdrop.
// usage: swift scripts/frame-screenshot.swift <in.png> <out.png> [cornerPt=26] [scale=2]
import AppKit

let args = CommandLine.arguments
guard args.count >= 3, let src = NSImage(contentsOfFile: args[1]),
      let cg = src.cgImage(forProposedRect: nil, context: nil, hints: nil) else {
    print("usage: frame-screenshot.swift in.png out.png [cornerPt] [scale]"); exit(1)
}
let scale = args.count > 4 ? CGFloat(Double(args[4]) ?? 2) : 2
let radius = (args.count > 3 ? CGFloat(Double(args[3]) ?? 26) : 26) * scale
let w = CGFloat(cg.width), h = CGFloat(cg.height)
let pad = 90 * scale                    // backdrop margin around the window
let W = w + 2 * pad, H = h + 2 * pad
let cs = CGColorSpace(name: CGColorSpace.sRGB)!
let ctx = CGContext(data: nil, width: Int(W), height: Int(H), bitsPerComponent: 8, bytesPerRow: 0,
                    space: cs, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!
func rgb(_ r: CGFloat, _ g: CGFloat, _ b: CGFloat, _ a: CGFloat = 1) -> CGColor { CGColor(colorSpace: cs, components: [r/255, g/255, b/255, a])! }

// backdrop: the app icon's indigo → night blue, with a soft light bloom behind the window
let bg = CGGradient(colorsSpace: cs, colors: [rgb(92, 104, 230), rgb(44, 40, 120), rgb(14, 14, 34)] as CFArray, locations: [0, 0.5, 1])!
ctx.drawLinearGradient(bg, start: CGPoint(x: 0, y: H), end: CGPoint(x: W, y: 0), options: [.drawsBeforeStartLocation, .drawsAfterEndLocation])
let bloom = CGGradient(colorsSpace: cs, colors: [rgb(255, 255, 255, 0.18), rgb(255, 255, 255, 0)] as CFArray, locations: [0, 1])!
ctx.drawRadialGradient(bloom, startCenter: CGPoint(x: W * 0.35, y: H * 0.7), startRadius: 0,
                       endCenter: CGPoint(x: W * 0.35, y: H * 0.7), endRadius: max(W, H) * 0.6, options: [])

let rect = CGRect(x: pad, y: pad, width: w, height: h)
let path = CGPath(roundedRect: rect, cornerWidth: radius, cornerHeight: radius, transform: nil)
// shadows: wide soft one + tight contact one (like a key window)
for (blur, dy, a) in [(60 * scale, -24 * scale, 0.45), (6 * scale, -2 * scale, 0.30)] as [(CGFloat, CGFloat, CGFloat)] {
    ctx.saveGState()
    ctx.setShadow(offset: CGSize(width: 0, height: dy), blur: blur, color: rgb(0, 0, 0, a))
    ctx.addPath(path); ctx.setFillColor(rgb(255, 255, 255)); ctx.fillPath()
    ctx.restoreGState()
}
// window content clipped to the rounded rect
ctx.saveGState()
ctx.addPath(path); ctx.clip()
ctx.draw(cg, in: rect)
ctx.restoreGState()
// hairline border: dark outside, faint light inside
ctx.addPath(path); ctx.setStrokeColor(rgb(0, 0, 0, 0.22)); ctx.setLineWidth(1 * scale); ctx.strokePath()
let inner = CGPath(roundedRect: rect.insetBy(dx: 1 * scale, dy: 1 * scale), cornerWidth: radius - scale, cornerHeight: radius - scale, transform: nil)
ctx.addPath(inner); ctx.setStrokeColor(rgb(255, 255, 255, 0.35)); ctx.setLineWidth(0.5 * scale); ctx.strokePath()

let rep = NSBitmapImageRep(cgImage: ctx.makeImage()!)
try! rep.representation(using: .png, properties: [:])!.write(to: URL(fileURLWithPath: args[2]))
print("wrote", args[2], Int(W), "x", Int(H))
