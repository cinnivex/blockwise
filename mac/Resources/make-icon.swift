// Renders the Blockwise app icon (three soft bars on warm paper) to AppIcon.icns.
// Usage: swift Resources/make-icon.swift Resources/AppIcon.icns
import AppKit

let out = CommandLine.arguments.dropFirst().first ?? "AppIcon.icns"
let tmp = FileManager.default.temporaryDirectory.appendingPathComponent("BlockwiseIcon.iconset")
try? FileManager.default.removeItem(at: tmp)
try! FileManager.default.createDirectory(at: tmp, withIntermediateDirectories: true)

func color(_ hex: UInt32) -> NSColor {
    NSColor(srgbRed: CGFloat((hex >> 16) & 0xff) / 255, green: CGFloat((hex >> 8) & 0xff) / 255,
            blue: CGFloat(hex & 0xff) / 255, alpha: 1)
}

func render(_ px: Int) -> Data {
    let s = CGFloat(px)
    let img = NSImage(size: NSSize(width: s, height: s), flipped: false) { rect in
        // macOS icon grid: ~10% margin around a rounded square.
        let tile = rect.insetBy(dx: s * 0.1, dy: s * 0.1)
        color(0xf6f1ea).setFill()
        NSBezierPath(roundedRect: tile, xRadius: s * 0.18, yRadius: s * 0.18).fill()
        color(0xe6ddd1).setStroke()
        let border = NSBezierPath(roundedRect: tile.insetBy(dx: s * 0.004, dy: s * 0.004), xRadius: s * 0.18, yRadius: s * 0.18)
        border.lineWidth = max(1, s * 0.008)
        border.stroke()
        // Bars, bottoms aligned (same proportions as the website icon).
        let w = tile.width * 0.17, gap = tile.width * 0.075, base = tile.minY + tile.height * 0.2
        let x0 = tile.midX - (3 * w + 2 * gap) / 2
        let bars: [(UInt32, CGFloat)] = [(0x4f7a55, 0.48), (0xa2512f, 0.62), (0x6c5d9c, 0.37)]
        for (i, bar) in bars.enumerated() {
            color(bar.0).setFill()
            let r = NSRect(x: x0 + CGFloat(i) * (w + gap), y: base, width: w, height: tile.height * bar.1)
            NSBezierPath(roundedRect: r, xRadius: w / 2, yRadius: w / 2).fill()
        }
        return true
    }
    let rep = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: px, pixelsHigh: px, bitsPerSample: 8,
                               samplesPerPixel: 4, hasAlpha: true, isPlanar: false,
                               colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0)!
    NSGraphicsContext.saveGraphicsState()
    NSGraphicsContext.current = NSGraphicsContext(bitmapImageRep: rep)
    img.draw(in: NSRect(x: 0, y: 0, width: px, height: px))
    NSGraphicsContext.restoreGraphicsState()
    return rep.representation(using: .png, properties: [:])!
}

for base in [16, 32, 128, 256, 512] {
    try! render(base).write(to: tmp.appendingPathComponent("icon_\(base)x\(base).png"))
    try! render(base * 2).write(to: tmp.appendingPathComponent("icon_\(base)x\(base)@2x.png"))
}
let p = Process()
p.executableURL = URL(fileURLWithPath: "/usr/bin/iconutil")
p.arguments = ["-c", "icns", tmp.path, "-o", out]
try! p.run(); p.waitUntilExit()
print(p.terminationStatus == 0 ? "wrote \(out)" : "iconutil failed")
