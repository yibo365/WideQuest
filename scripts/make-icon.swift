// Draws the app icon (1024² PNG) with Core Graphics: dark squircle, white VR goggles (vision.pro style), red record dot.
// usage: swift scripts/make-icon.swift assets/icon-1024.png   (then scripts/make-icns.sh)
import AppKit

let size: CGFloat = 1024
let cs = CGColorSpace(name: CGColorSpace.sRGB)!
let ctx = CGContext(data: nil, width: Int(size), height: Int(size), bitsPerComponent: 8, bytesPerRow: 0,
                    space: cs, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!
func rgb(_ r: CGFloat, _ g: CGFloat, _ b: CGFloat, _ a: CGFloat = 1) -> CGColor { CGColor(colorSpace: cs, components: [r/255, g/255, b/255, a])! }

// macOS icon grid: 824² body centred, continuous-ish corners
let body = CGRect(x: 100, y: 100, width: 824, height: 824)
let squircle = CGPath(roundedRect: body, cornerWidth: 186, cornerHeight: 186, transform: nil)

// drop shadow
ctx.saveGState()
ctx.setShadow(offset: CGSize(width: 0, height: -12), blur: 28, color: rgb(0, 0, 0, 0.35))
ctx.addPath(squircle); ctx.setFillColor(rgb(20, 20, 40)); ctx.fillPath()
ctx.restoreGState()

// background gradient
ctx.saveGState()
ctx.addPath(squircle); ctx.clip()
let bg = CGGradient(colorsSpace: cs, colors: [rgb(64, 72, 190), rgb(26, 24, 74), rgb(8, 8, 20)] as CFArray, locations: [0, 0.55, 1])!
ctx.drawLinearGradient(bg, start: CGPoint(x: 300, y: 924), end: CGPoint(x: 720, y: 100), options: [.drawsBeforeStartLocation, .drawsAfterEndLocation])
// wide field-of-view fan behind the visor
ctx.setFillColor(rgb(255, 255, 255, 0.07))
ctx.move(to: CGPoint(x: 512, y: 520))
ctx.addArc(center: CGPoint(x: 512, y: 520), radius: 520, startAngle: .pi * 0.5 - 0.81, endAngle: .pi * 0.5 + 0.81, clockwise: false)
ctx.closePath(); ctx.fillPath()
ctx.setFillColor(rgb(255, 255, 255, 0.06))
ctx.move(to: CGPoint(x: 512, y: 520))
ctx.addArc(center: CGPoint(x: 512, y: 520), radius: 520, startAngle: .pi * 0.5 - 0.56, endAngle: .pi * 0.5 + 0.56, clockwise: false)
ctx.closePath(); ctx.fillPath()
ctx.restoreGState()

// strap
ctx.setStrokeColor(rgb(200, 205, 230, 0.55)); ctx.setLineWidth(34); ctx.setLineCap(.round)
ctx.move(to: CGPoint(x: 230, y: 470)); ctx.addLine(to: CGPoint(x: 794, y: 470)); ctx.strokePath()

// visor = goggle outline like the SF Symbol vision.pro (rounded sides, two lens lobes, nose notch).
// The path runs along the middle of the white rim; the rim is a 68 pt stroke, the glass fills the inside.
let rim: CGFloat = 68
let goggle = CGMutablePath()
goggle.move(to: CGPoint(x: 379, y: 593))
goggle.addQuadCurve(to: CGPoint(x: 645, y: 593), control: CGPoint(x: 512, y: 606))
goggle.addCurve(to: CGPoint(x: 745, y: 485), control1: CGPoint(x: 708, y: 587), control2: CGPoint(x: 745, y: 552))
goggle.addCurve(to: CGPoint(x: 655, y: 377), control1: CGPoint(x: 745, y: 418), control2: CGPoint(x: 708, y: 377))
goggle.addLine(to: CGPoint(x: 598, y: 377))
goggle.addCurve(to: CGPoint(x: 426, y: 377), control1: CGPoint(x: 574, y: 452), control2: CGPoint(x: 450, y: 452))
goggle.addLine(to: CGPoint(x: 369, y: 377))
goggle.addCurve(to: CGPoint(x: 279, y: 485), control1: CGPoint(x: 316, y: 377), control2: CGPoint(x: 279, y: 418))
goggle.addCurve(to: CGPoint(x: 379, y: 593), control1: CGPoint(x: 279, y: 552), control2: CGPoint(x: 316, y: 587))
goggle.closeSubpath()
// shadow under the whole visor
ctx.saveGState()
ctx.setShadow(offset: CGSize(width: 0, height: -10), blur: 24, color: rgb(0, 0, 0, 0.45))
ctx.addPath(goggle); ctx.setLineWidth(rim); ctx.setLineJoin(.round)
ctx.setFillColor(rgb(245, 246, 252)); ctx.setStrokeColor(rgb(245, 246, 252)); ctx.drawPath(using: .fillStroke)
ctx.restoreGState()
// dark glass inside
ctx.saveGState()
ctx.addPath(goggle); ctx.clip()
let gg = CGGradient(colorsSpace: cs, colors: [rgb(40, 44, 70), rgb(12, 12, 24)] as CFArray, locations: [0, 1])!
ctx.drawLinearGradient(gg, start: CGPoint(x: 400, y: 593), end: CGPoint(x: 620, y: 377), options: [.drawsBeforeStartLocation, .drawsAfterEndLocation])
ctx.setFillColor(rgb(255, 255, 255, 0.10))
ctx.fillEllipse(in: CGRect(x: 240, y: 495, width: 330, height: 200))
ctx.restoreGState()
// white rim with a soft top-to-bottom gradient
ctx.saveGState()
ctx.addPath(goggle); ctx.setLineWidth(rim); ctx.setLineJoin(.round); ctx.replacePathWithStrokedPath(); ctx.clip()
let vg = CGGradient(colorsSpace: cs, colors: [rgb(255, 255, 255), rgb(214, 218, 232)] as CFArray, locations: [0, 1])!
ctx.drawLinearGradient(vg, start: CGPoint(x: 512, y: 630), end: CGPoint(x: 512, y: 340), options: [.drawsBeforeStartLocation, .drawsAfterEndLocation])
ctx.restoreGState()

// record dot, bottom-right, with a light ring
let c = CGPoint(x: 700, y: 300), r: CGFloat = 104
ctx.saveGState()
ctx.setShadow(offset: CGSize(width: 0, height: -8), blur: 20, color: rgb(0, 0, 0, 0.45))
ctx.setFillColor(rgb(250, 250, 255)); ctx.fillEllipse(in: CGRect(x: c.x - r, y: c.y - r, width: 2 * r, height: 2 * r))
ctx.restoreGState()
let ri = r - 20
ctx.saveGState()
ctx.addEllipse(in: CGRect(x: c.x - ri, y: c.y - ri, width: 2 * ri, height: 2 * ri)); ctx.clip()
let rg = CGGradient(colorsSpace: cs, colors: [rgb(255, 92, 92), rgb(214, 30, 40)] as CFArray, locations: [0, 1])!
ctx.drawLinearGradient(rg, start: CGPoint(x: c.x, y: c.y + ri), end: CGPoint(x: c.x, y: c.y - ri), options: [.drawsBeforeStartLocation, .drawsAfterEndLocation])
ctx.restoreGState()

let img = ctx.makeImage()!
let rep = NSBitmapImageRep(cgImage: img)
try! rep.representation(using: .png, properties: [:])!.write(to: URL(fileURLWithPath: CommandLine.arguments[1]))
print("wrote", CommandLine.arguments[1])
