// Gera o ícone do app (treemap colorido sobre vidro escuro) em PNGs para o iconutil.
import AppKit

let out = CommandLine.arguments[1]
try? FileManager.default.createDirectory(atPath: out, withIntermediateDirectories: true)

func color(_ h: CGFloat, _ s: CGFloat, _ b: CGFloat, _ a: CGFloat = 1) -> NSColor {
    NSColor(calibratedHue: h, saturation: s, brightness: b, alpha: a)
}

func render(_ px: Int) -> NSBitmapImageRep {
    let rep = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: px, pixelsHigh: px, bitsPerSample: 8,
                               samplesPerPixel: 4, hasAlpha: true, isPlanar: false,
                               colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0)!
    NSGraphicsContext.saveGraphicsState()
    NSGraphicsContext.current = NSGraphicsContext(bitmapImageRep: rep)
    let s = CGFloat(px)
    let inset = s * 0.09
    let body = NSRect(x: inset, y: inset, width: s - inset * 2, height: s - inset * 2)
    let r = body.width * 0.225
    let path = NSBezierPath(roundedRect: body, xRadius: r, yRadius: r)
    NSGradient(colors: [color(0.64, 0.45, 0.30), color(0.76, 0.50, 0.16)])!.draw(in: path, angle: -60)

    // blocos do treemap
    let g = body.width * 0.035
    let a = body.insetBy(dx: body.width * 0.12, dy: body.width * 0.12)
    let blocks: [(NSRect, NSColor)] = [
        (NSRect(x: a.minX, y: a.minY, width: a.width * 0.58, height: a.height), color(0.74, 0.62, 0.92)),
        (NSRect(x: a.minX + a.width * 0.58, y: a.minY + a.height * 0.45, width: a.width * 0.42, height: a.height * 0.55), color(0.97, 0.62, 0.95)),
        (NSRect(x: a.minX + a.width * 0.58, y: a.minY + a.height * 0.18, width: a.width * 0.25, height: a.height * 0.27), color(0.13, 0.72, 0.97)),
        (NSRect(x: a.minX + a.width * 0.83, y: a.minY + a.height * 0.18, width: a.width * 0.17, height: a.height * 0.27), color(0.48, 0.60, 0.85)),
        (NSRect(x: a.minX + a.width * 0.58, y: a.minY, width: a.width * 0.42, height: a.height * 0.18), color(0.58, 0.65, 0.95)),
    ]
    for (rect, c) in blocks {
        let rr = rect.insetBy(dx: g / 2, dy: g / 2)
        let p = NSBezierPath(roundedRect: rr, xRadius: rr.width * 0.08 + 2, yRadius: rr.width * 0.08 + 2)
        NSGradient(colors: [c, c.blended(withFraction: 0.25, of: .black)!])!.draw(in: p, angle: -90)
        // brilho de vidro
        NSGraphicsContext.saveGraphicsState()
        p.addClip()
        let shine = NSRect(x: rr.minX, y: rr.midY + rr.height * 0.1, width: rr.width, height: rr.height * 0.4)
        NSGradient(colors: [NSColor.white.withAlphaComponent(0.0), NSColor.white.withAlphaComponent(0.28)])!.draw(in: shine, angle: 90)
        NSGraphicsContext.restoreGraphicsState()
    }
    // borda de vidro
    NSColor.white.withAlphaComponent(0.22).setStroke()
    path.lineWidth = max(1, s * 0.006)
    path.stroke()
    NSGraphicsContext.restoreGraphicsState()
    return rep
}

for base in [16, 32, 128, 256, 512] {
    for scale in [1, 2] {
        let px = base * scale
        let name = scale == 1 ? "icon_\(base)x\(base).png" : "icon_\(base)x\(base)@2x.png"
        let data = render(px).representation(using: .png, properties: [:])!
        try! data.write(to: URL(fileURLWithPath: out).appendingPathComponent(name))
    }
}
print("ícones em \(out)")
