import AppKit

// Renders Sweep's app icon into an .iconset directory. Run from build.sh.

func render(_ px: Int) -> Data? {
    let s = CGFloat(px)
    guard let rep = NSBitmapImageRep(
        bitmapDataPlanes: nil, pixelsWide: px, pixelsHigh: px,
        bitsPerSample: 8, samplesPerPixel: 4, hasAlpha: true, isPlanar: false,
        colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0
    ) else { return nil }
    rep.size = NSSize(width: s, height: s)

    NSGraphicsContext.saveGraphicsState()
    defer { NSGraphicsContext.restoreGraphicsState() }
    NSGraphicsContext.current = NSGraphicsContext(bitmapImageRep: rep)

    // Squircle plate
    let inset = s * 0.085
    let plate = NSRect(x: inset, y: inset, width: s - inset * 2, height: s - inset * 2)
    let path = NSBezierPath(roundedRect: plate, xRadius: s * 0.225, yRadius: s * 0.225)
    let gradient = NSGradient(colors: [
        NSColor(srgbRed: 0.35, green: 0.44, blue: 0.98, alpha: 1),
        NSColor(srgbRed: 0.55, green: 0.29, blue: 0.93, alpha: 1),
    ])
    gradient?.draw(in: path, angle: -90)

    // Glyph
    let cfg = NSImage.SymbolConfiguration(pointSize: s * 0.46, weight: .semibold)
    if let base = NSImage(systemSymbolName: "sparkles", accessibilityDescription: nil)?
        .withSymbolConfiguration(cfg) {
        let g = base.size
        let tinted = NSImage(size: g, flipped: false) { r in
            NSColor.white.setFill()
            r.fill()
            base.draw(in: r, from: .zero, operation: .destinationIn, fraction: 1)
            return true
        }
        let box = NSRect(x: (s - g.width) / 2, y: (s - g.height) / 2, width: g.width, height: g.height)
        tinted.draw(in: box, from: .zero, operation: .sourceOver, fraction: 1)
    }

    return rep.representation(using: .png, properties: [:])
}

let out = CommandLine.arguments.count > 1 ? CommandLine.arguments[1] : "AppIcon.iconset"
try? FileManager.default.createDirectory(atPath: out, withIntermediateDirectories: true)

// (logical point size, scale)
let variants: [(Int, Int)] = [(16, 1), (16, 2), (32, 1), (32, 2), (128, 1), (128, 2),
                              (256, 1), (256, 2), (512, 1), (512, 2)]
for (pt, scale) in variants {
    guard let data = render(pt * scale) else { continue }
    let suffix = scale == 2 ? "@2x" : ""
    let name = "\(out)/icon_\(pt)x\(pt)\(suffix).png"
    try? data.write(to: URL(fileURLWithPath: name))
}
print("icon: wrote \(variants.count) variants to \(out)")
