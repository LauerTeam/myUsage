import AppKit
import CoreGraphics

let src = CommandLine.arguments[1]
let dest = CommandLine.arguments.count > 2 ? CommandLine.arguments[2] : src
guard let image = NSImage(contentsOfFile: src),
      let cg = image.cgImage(forProposedRect: nil, context: nil, hints: nil) else {
    fputs("Icon fehlt\n", stderr); exit(1)
}
let S = 1024
let colorSpace = CGColorSpaceCreateDeviceRGB()
guard let ctx = CGContext(
    data: nil,
    width: S,
    height: S,
    bitsPerComponent: 8,
    bytesPerRow: S * 4,
    space: colorSpace,
    bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue
) else { fputs("Kontext fehlgeschlagen\n", stderr); exit(1) }
ctx.setFillColor(CGColor(red: 0, green: 0, blue: 0, alpha: 1))
ctx.fill(CGRect(x: 0, y: 0, width: S, height: S))
ctx.draw(cg, in: CGRect(x: 0, y: 0, width: S, height: S))
guard let out = ctx.makeImage() else { fputs("Bild fehlgeschlagen\n", stderr); exit(1) }
let rep = NSBitmapImageRep(cgImage: out)
guard let png = rep.representation(using: .png, properties: [:]) else { exit(1) }
try png.write(to: URL(fileURLWithPath: dest))
print("flattened \(dest)")
