// Zeichnet das App-Icon (1024 px) und erzeugt daraus AppIcon.icns.
// Aufruf: swiftc -O make-icon.swift -o /tmp/make-icon && /tmp/make-icon <ausgabe-ordner>
import AppKit

let out = CommandLine.arguments.count > 1 ? CommandLine.arguments[1] : "."
let S: CGFloat = 1024

func color(_ hex: UInt32, _ a: CGFloat = 1) -> NSColor {
    NSColor(srgbRed: CGFloat((hex >> 16) & 0xFF) / 255, green: CGFloat((hex >> 8) & 0xFF) / 255,
            blue: CGFloat(hex & 0xFF) / 255, alpha: a)
}

func drawIcon() -> NSBitmapImageRep {
    let rep = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: Int(S), pixelsHigh: Int(S), bitsPerSample: 8,
                               samplesPerPixel: 4, hasAlpha: true, isPlanar: false, colorSpaceName: .deviceRGB,
                               bytesPerRow: 0, bitsPerPixel: 0)!
    NSGraphicsContext.saveGraphicsState()
    NSGraphicsContext.current = NSGraphicsContext(bitmapImageRep: rep)
    let ctx = NSGraphicsContext.current!.cgContext

    // macOS-Raster: 824er Squircle mit Schatten
    let tile = NSRect(x: 100, y: 100, width: 824, height: 824)
    let shape = NSBezierPath(roundedRect: tile, xRadius: 185, yRadius: 185)
    ctx.saveGState()
    ctx.setShadow(offset: CGSize(width: 0, height: -12), blur: 28, color: NSColor.black.withAlphaComponent(0.45).cgColor)
    color(0x161618).setFill(); shape.fill()
    ctx.restoreGState()

    ctx.saveGState()
    shape.addClip()
    NSGradient(colors: [color(0x2E2E33), color(0x141416), color(0x0B0B0C)], atLocations: [0, 0.55, 1], colorSpace: .sRGB)!
        .draw(in: tile, angle: -90)
    // weicher Lichtschein oben
    NSGradient(colors: [NSColor.white.withAlphaComponent(0.10), NSColor.white.withAlphaComponent(0)])!
        .draw(in: NSRect(x: 100, y: 560, width: 824, height: 364), angle: -90)
    ctx.restoreGState()
    color(0xFFFFFF, 0.10).setStroke(); shape.lineWidth = 3
    NSBezierPath(roundedRect: tile.insetBy(dx: 1.5, dy: 1.5), xRadius: 184, yRadius: 184).stroke()

    // Drei Ringe wie die Kontingente: Session, Woche, Monat
    let c = NSPoint(x: 512, y: 512)
    let rings: [(r: CGFloat, f: CGFloat, col: NSColor)] = [
        (292, 0.74, color(0x3CC75F)),   // grün
        (212, 0.52, color(0xFF9F0A)),   // orange
        (132, 0.33, color(0x40C8E0)),   // türkis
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

        // Glanz auf dem Bogen
        let hi = NSBezierPath()
        hi.appendArc(withCenter: c, radius: ring.r + lw * 0.18, startAngle: 90, endAngle: 90 - 360 * ring.f, clockwise: true)
        hi.lineWidth = lw * 0.18; hi.lineCapStyle = .round
        NSColor.white.withAlphaComponent(0.18).setStroke(); hi.stroke()
    }

    // Tempo-Markierung auf dem äußeren Ring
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

    // "T3" in der Mitte
    let text = "T3" as NSString
    let font = NSFont.systemFont(ofSize: 112, weight: .heavy)
    let desc = font.fontDescriptor.withDesign(.rounded) ?? font.fontDescriptor
    let attrs: [NSAttributedString.Key: Any] = [.font: NSFont(descriptor: desc, size: 112) ?? font,
                                                .foregroundColor: NSColor.white.withAlphaComponent(0.92),
                                                .kern: -2]
    let ts = text.size(withAttributes: attrs)
    text.draw(at: NSPoint(x: c.x - ts.width / 2, y: c.y - ts.height / 2 + 2), withAttributes: attrs)

    NSGraphicsContext.restoreGraphicsState()
    return rep
}

let master = drawIcon()
let iconset = out + "/AppIcon.iconset"
try? FileManager.default.removeItem(atPath: iconset)
try! FileManager.default.createDirectory(atPath: iconset, withIntermediateDirectories: true)
try! master.representation(using: .png, properties: [:])!.write(to: URL(fileURLWithPath: out + "/AppIcon-1024.png"))

for (pt, scales) in [(16, [1, 2]), (32, [1, 2]), (128, [1, 2]), (256, [1, 2]), (512, [1, 2])] {
    for s in scales {
        let px = pt * s
        let rep = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: px, pixelsHigh: px, bitsPerSample: 8,
                                   samplesPerPixel: 4, hasAlpha: true, isPlanar: false, colorSpaceName: .deviceRGB,
                                   bytesPerRow: 0, bitsPerPixel: 0)!
        NSGraphicsContext.saveGraphicsState()
        NSGraphicsContext.current = NSGraphicsContext(bitmapImageRep: rep)
        NSGraphicsContext.current!.imageInterpolation = .high
        master.draw(in: NSRect(x: 0, y: 0, width: px, height: px))
        NSGraphicsContext.restoreGraphicsState()
        let name = s == 1 ? "icon_\(pt)x\(pt).png" : "icon_\(pt)x\(pt)@2x.png"
        try! rep.representation(using: .png, properties: [:])!.write(to: URL(fileURLWithPath: "\(iconset)/\(name)"))
    }
}
print("ok")
