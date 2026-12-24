// Zeichnet das iOS-App-Icon (1024×1024, vollflächig, ohne Transparenz).
// Aufruf: swiftc -O generate-ios-icon.swift -o /tmp/make-ios-icon && /tmp/make-ios-icon <ziel.png>
import AppKit

let dest = CommandLine.arguments.count > 1 ? CommandLine.arguments[1] : "AppIcon-1024.png"
let S: CGFloat = 1024

func color(_ hex: UInt32, _ a: CGFloat = 1) -> NSColor {
    NSColor(srgbRed: CGFloat((hex >> 16) & 0xFF) / 255, green: CGFloat((hex >> 8) & 0xFF) / 255,
            blue: CGFloat(hex & 0xFF) / 255, alpha: a)
}

let rep = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: Int(S), pixelsHigh: Int(S), bitsPerSample: 8,
                           samplesPerPixel: 4, hasAlpha: true, isPlanar: false, colorSpaceName: .deviceRGB,
                           bytesPerRow: 0, bitsPerPixel: 0)!
NSGraphicsContext.saveGraphicsState()
NSGraphicsContext.current = NSGraphicsContext(bitmapImageRep: rep)
let ctx = NSGraphicsContext.current!.cgContext

let tile = NSRect(x: 0, y: 0, width: S, height: S)
color(0x0B0B0C).setFill()
tile.fill()
NSGradient(colors: [color(0x2E2E33), color(0x141416), color(0x0B0B0C)], atLocations: [0, 0.55, 1], colorSpace: .sRGB)!
    .draw(in: tile, angle: -90)
NSGradient(colors: [NSColor.white.withAlphaComponent(0.10), NSColor.white.withAlphaComponent(0)])!
    .draw(in: NSRect(x: 0, y: 620, width: S, height: 404), angle: -90)

let c = NSPoint(x: 512, y: 512)
let rings: [(r: CGFloat, f: CGFloat, col: NSColor)] = [
    (292, 0.74, color(0x3CC75F)),
    (212, 0.52, color(0xFF9F0A)),
    (132, 0.33, color(0x40C8E0)),
]
let lw: CGFloat = 58
for ring in rings {
    let track = NSBezierPath()
    track.appendArc(withCenter: c, radius: ring.r, startAngle: 0, endAngle: 360)
    color(0xFFFFFF, 0.07).setStroke(); track.lineWidth = lw; track.stroke()

    ctx.saveGState()
    ctx.setShadow(offset: .zero, blur: 36, color: ring.col.withAlphaComponent(0.65).cgColor)
    let arc = NSBezierPath()
    arc.appendArc(withCenter: c, radius: ring.r, startAngle: 90, endAngle: 90 - 360 * ring.f, clockwise: true)
    arc.lineWidth = lw; arc.lineCapStyle = .round
    ring.col.setStroke(); arc.stroke()
    ctx.restoreGState()

    let hi = NSBezierPath()
    hi.appendArc(withCenter: c, radius: ring.r + lw * 0.18, startAngle: 90, endAngle: 90 - 360 * ring.f, clockwise: true)
    hi.lineWidth = lw * 0.18; hi.lineCapStyle = .round
    NSColor.white.withAlphaComponent(0.18).setStroke(); hi.stroke()
}

let ang = (90 - 360 * 0.62) * CGFloat.pi / 180
let r0 = rings[0].r - lw / 2 - 14, r1 = rings[0].r + lw / 2 + 14
let tick = NSBezierPath()
tick.move(to: NSPoint(x: c.x + r0 * cos(ang), y: c.y + r0 * sin(ang)))
tick.line(to: NSPoint(x: c.x + r1 * cos(ang), y: c.y + r1 * sin(ang)))
tick.lineWidth = 16; tick.lineCapStyle = .round
ctx.saveGState()
ctx.setShadow(offset: .zero, blur: 10, color: NSColor.black.withAlphaComponent(0.6).cgColor)
NSColor.white.setStroke(); tick.stroke()
ctx.restoreGState()

let text = "T3" as NSString
let font = NSFont.systemFont(ofSize: 112, weight: .heavy)
let desc = font.fontDescriptor.withDesign(.rounded) ?? font.fontDescriptor
let attrs: [NSAttributedString.Key: Any] = [.font: NSFont(descriptor: desc, size: 112) ?? font,
                                            .foregroundColor: NSColor.white.withAlphaComponent(0.92),
                                            .kern: -2]
let ts = text.size(withAttributes: attrs)
text.draw(at: NSPoint(x: c.x - ts.width / 2, y: c.y - ts.height / 2 + 2), withAttributes: attrs)

NSGraphicsContext.restoreGraphicsState()

guard let png = rep.representation(using: .png, properties: [:]) else {
    fputs("PNG fehlgeschlagen\n", stderr); exit(1)
}
try png.write(to: URL(fileURLWithPath: dest))
print("ok \(dest)")
