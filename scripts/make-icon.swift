// Draws the Pockets app icon and writes Resources/AppIcon.icns.
// Usage: swift scripts/make-icon.swift
import AppKit

func draw(size: CGFloat) -> NSBitmapImageRep {
    let px = Int(size)
    let rep = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: px, pixelsHigh: px, bitsPerSample: 8,
                               samplesPerPixel: 4, hasAlpha: true, isPlanar: false,
                               colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0)!
    NSGraphicsContext.saveGraphicsState()
    NSGraphicsContext.current = NSGraphicsContext(bitmapImageRep: rep)
    let ctx = NSGraphicsContext.current!.cgContext
    ctx.scaleBy(x: size / 1024, y: size / 1024)
    // Flip so y grows downward, like a design tool.
    ctx.translateBy(x: 0, y: 1024); ctx.scaleBy(x: 1, y: -1)

    // Squircle background (macOS icon grid: 824pt body, centred).
    let body = CGRect(x: 100, y: 100, width: 824, height: 824)
    let bg = CGPath(roundedRect: body, cornerWidth: 186, cornerHeight: 186, transform: nil)
    ctx.saveGState()
    ctx.setShadow(offset: CGSize(width: 0, height: 12), blur: 28, color: NSColor.black.withAlphaComponent(0.28).cgColor)
    ctx.addPath(bg); ctx.setFillColor(NSColor.black.cgColor); ctx.fillPath()
    ctx.restoreGState()
    ctx.saveGState()
    ctx.addPath(bg); ctx.clip()
    let grad = CGGradient(colorsSpace: CGColorSpaceCreateDeviceRGB(),
                          colors: [NSColor(red: 0.27, green: 0.80, blue: 0.86, alpha: 1).cgColor,
                                   NSColor(red: 0.13, green: 0.36, blue: 0.86, alpha: 1).cgColor] as CFArray,
                          locations: [0, 1])!
    ctx.drawLinearGradient(grad, start: CGPoint(x: 300, y: 100), end: CGPoint(x: 724, y: 924), options: [.drawsBeforeStartLocation, .drawsAfterEndLocation])
    // Soft top highlight
    ctx.setFillColor(NSColor.white.withAlphaComponent(0.10).cgColor)
    ctx.fillEllipse(in: CGRect(x: -100, y: -420, width: 1224, height: 900))
    ctx.restoreGState()

    // Pocket: a jeans back-pocket shape.
    func pocketPath(inset: CGFloat) -> CGPath {
        let p = CGMutablePath()
        let l = 300 + inset, r = 724 - inset, t = 330 + inset, side = 640 - inset * 0.4, tip = 780 - inset * 1.3
        p.move(to: CGPoint(x: l, y: t))
        p.addLine(to: CGPoint(x: r, y: t))
        p.addLine(to: CGPoint(x: r, y: side))
        p.addLine(to: CGPoint(x: 512, y: tip))
        p.addLine(to: CGPoint(x: l, y: side))
        p.closeSubpath()
        return p
    }
    ctx.saveGState()
    ctx.setShadow(offset: CGSize(width: 0, height: 10), blur: 24, color: NSColor(red: 0.05, green: 0.15, blue: 0.45, alpha: 0.45).cgColor)
    ctx.beginTransparencyLayer(auxiliaryInfo: nil)
    ctx.addPath(pocketPath(inset: 0))
    ctx.setLineJoin(.round)
    ctx.setLineWidth(36)
    ctx.setStrokeColor(NSColor.white.cgColor)
    ctx.setFillColor(NSColor.white.cgColor)
    ctx.drawPath(using: .fillStroke)
    ctx.endTransparencyLayer()
    ctx.restoreGState()

    // Stitching
    let stitch = NSColor(red: 0.16, green: 0.45, blue: 0.88, alpha: 0.75).cgColor
    ctx.setStrokeColor(stitch)
    ctx.setLineWidth(9)
    ctx.setLineCap(.round)
    ctx.setLineDash(phase: 0, lengths: [22, 18])
    ctx.addPath(pocketPath(inset: 34))
    ctx.strokePath()
    ctx.move(to: CGPoint(x: 330, y: 410)); ctx.addLine(to: CGPoint(x: 694, y: 410))
    ctx.strokePath()
    ctx.setLineDash(phase: 0, lengths: [])

    // Sparkle: "freshly cleaned".
    func sparkle(_ c: CGPoint, _ r: CGFloat, _ color: NSColor) {
        let p = CGMutablePath()
        let w = r * 0.28
        p.move(to: CGPoint(x: c.x, y: c.y - r))
        p.addQuadCurve(to: CGPoint(x: c.x + r, y: c.y), control: CGPoint(x: c.x + w, y: c.y - w))
        p.addQuadCurve(to: CGPoint(x: c.x, y: c.y + r), control: CGPoint(x: c.x + w, y: c.y + w))
        p.addQuadCurve(to: CGPoint(x: c.x - r, y: c.y), control: CGPoint(x: c.x - w, y: c.y + w))
        p.addQuadCurve(to: CGPoint(x: c.x, y: c.y - r), control: CGPoint(x: c.x - w, y: c.y - w))
        ctx.addPath(p); ctx.setFillColor(color.cgColor); ctx.fillPath()
    }
    let gold = NSColor(red: 1.0, green: 0.84, blue: 0.30, alpha: 1)
    sparkle(CGPoint(x: 748, y: 232), 84, gold)
    sparkle(CGPoint(x: 828, y: 372), 40, NSColor.white.withAlphaComponent(0.9))
    sparkle(CGPoint(x: 252, y: 236), 34, NSColor.white.withAlphaComponent(0.75))

    NSGraphicsContext.restoreGraphicsState()
    return rep
}

let fm = FileManager.default
let iconset = URL(fileURLWithPath: NSTemporaryDirectory()).appendingPathComponent("AppIcon.iconset")
try? fm.removeItem(at: iconset)
try! fm.createDirectory(at: iconset, withIntermediateDirectories: true)
for base in [16, 32, 128, 256, 512] {
    for scale in [1, 2] {
        let name = scale == 1 ? "icon_\(base)x\(base).png" : "icon_\(base)x\(base)@2x.png"
        let data = draw(size: CGFloat(base * scale)).representation(using: .png, properties: [:])!
        try! data.write(to: iconset.appendingPathComponent(name))
    }
}
try! draw(size: 1024).representation(using: .png, properties: [:])!.write(to: URL(fileURLWithPath: "Resources/AppIcon.png"))
let p = Process()
p.executableURL = URL(fileURLWithPath: "/usr/bin/iconutil")
p.arguments = ["-c", "icns", iconset.path, "-o", "Resources/AppIcon.icns"]
try! p.run(); p.waitUntilExit()
print(p.terminationStatus == 0 ? "Wrote Resources/AppIcon.icns" : "iconutil failed")
