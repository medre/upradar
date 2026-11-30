// Draws the Upradar app icon and writes an .iconset folder.
// Usage: scripts/make-icon.sh   (regenerates Resources/AppIcon.icns)
import AppKit

func draw(_ px: Int) -> Data {
    let rep = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: px, pixelsHigh: px,
                               bitsPerSample: 8, samplesPerPixel: 4, hasAlpha: true, isPlanar: false,
                               colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0)!
    let ctx = NSGraphicsContext(bitmapImageRep: rep)!.cgContext
    let k = CGFloat(px) / 1024            // everything below is in 1024-pt design units
    ctx.scaleBy(x: k, y: k)
    let rgb = CGColorSpaceCreateDeviceRGB()
    func color(_ hex: UInt32, _ a: CGFloat = 1) -> CGColor {
        CGColor(colorSpace: rgb, components: [CGFloat((hex >> 16) & 0xFF) / 255, CGFloat((hex >> 8) & 0xFF) / 255,
                                              CGFloat(hex & 0xFF) / 255, a])!
    }

    // macOS icon grid: 824×824 tile centred on a 1024 canvas, with a soft drop shadow.
    let tile = CGRect(x: 100, y: 100, width: 824, height: 824)
    let shape = CGPath(roundedRect: tile, cornerWidth: 185, cornerHeight: 185, transform: nil)

    ctx.saveGState()
    ctx.setShadow(offset: CGSize(width: 0, height: -10 * k), blur: 24 * k, color: color(0x000000, 0.35))
    ctx.addPath(shape); ctx.setFillColor(color(0x0B1220)); ctx.fillPath()
    ctx.restoreGState()

    // Background: deep navy, lighter towards the top.
    ctx.saveGState()
    ctx.addPath(shape); ctx.clip()
    let bg = CGGradient(colorsSpace: rgb, colors: [color(0x1D2B45), color(0x0A101C)] as CFArray, locations: [0, 1])!
    ctx.drawLinearGradient(bg, start: CGPoint(x: 512, y: 924), end: CGPoint(x: 512, y: 100), options: [])
    // Faint green glow behind the pulse.
    let glow = CGGradient(colorsSpace: rgb, colors: [color(0x34D399, 0.22), color(0x34D399, 0)] as CFArray, locations: [0, 1])!
    ctx.drawRadialGradient(glow, startCenter: CGPoint(x: 512, y: 512), startRadius: 0,
                           endCenter: CGPoint(x: 512, y: 512), endRadius: 430, options: [])
    ctx.restoreGState()

    // Hairline highlight on the tile edge.
    ctx.addPath(CGPath(roundedRect: tile.insetBy(dx: 3, dy: 3), cornerWidth: 182, cornerHeight: 182, transform: nil))
    ctx.setStrokeColor(color(0xFFFFFF, 0.10)); ctx.setLineWidth(6); ctx.strokePath()

    // Heartbeat line ending in a status dot. Thicker at tiny sizes so it survives 16 px.
    let lw = max(46, 1.7 / k)
    let pts: [CGPoint] = [CGPoint(x: 205, y: 512), CGPoint(x: 362, y: 512), CGPoint(x: 412, y: 440),
                          CGPoint(x: 482, y: 716), CGPoint(x: 556, y: 300), CGPoint(x: 612, y: 566),
                          CGPoint(x: 644, y: 512), CGPoint(x: 722, y: 512)]
    let dot = CGRect(x: 819 - lw * 0.85, y: 512 - lw * 0.85, width: lw * 1.7, height: lw * 1.7)

    ctx.saveGState()
    ctx.setShadow(offset: .zero, blur: 36 * k, color: color(0x34D399, 0.75))
    ctx.beginTransparencyLayer(auxiliaryInfo: nil)
    ctx.addLines(between: pts)
    ctx.setLineWidth(lw); ctx.setLineCap(.round); ctx.setLineJoin(.round)
    ctx.replacePathWithStrokedPath(); ctx.clip()
    let line = CGGradient(colorsSpace: rgb, colors: [color(0x6EE7B7), color(0x10B981)] as CFArray, locations: [0, 1])!
    ctx.drawLinearGradient(line, start: CGPoint(x: 205, y: 716), end: CGPoint(x: 722, y: 300), options: [])
    ctx.resetClip()
    ctx.setFillColor(color(0x34D399)); ctx.fillEllipse(in: dot)
    ctx.endTransparencyLayer()
    ctx.restoreGState()

    return rep.representation(using: .png, properties: [:])!
}

let out = URL(fileURLWithPath: CommandLine.arguments[1])
try FileManager.default.createDirectory(at: out, withIntermediateDirectories: true)
for (pt, scale) in [(16, 1), (16, 2), (32, 1), (32, 2), (128, 1), (128, 2), (256, 1), (256, 2), (512, 1), (512, 2)] {
    let name = "icon_\(pt)x\(pt)\(scale == 2 ? "@2x" : "").png"
    try draw(pt * scale).write(to: out.appendingPathComponent(name))
}
