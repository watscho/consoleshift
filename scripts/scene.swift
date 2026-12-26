// Draws the made-up game scene of the README pictures: swift scripts/scene.swift out.png
import AppKit

let w = 1920, h = 1080
let rep = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: w, pixelsHigh: h, bitsPerSample: 8, samplesPerPixel: 4,
                           hasAlpha: true, isPlanar: false, colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0)!
NSGraphicsContext.current = NSGraphicsContext(bitmapImageRep: rep)
func rgb(_ r: CGFloat, _ g: CGFloat, _ b: CGFloat) -> NSColor { NSColor(srgbRed: r, green: g, blue: b, alpha: 1) }

NSGradient(colors: [rgb(0.99, 0.72, 0.42), rgb(0.93, 0.42, 0.42), rgb(0.42, 0.22, 0.46), rgb(0.13, 0.10, 0.26)],
           atLocations: [0.30, 0.48, 0.74, 1], colorSpace: .sRGB)!.draw(in: NSRect(x: 0, y: 0, width: w, height: h), angle: 90)
rgb(1, 0.90, 0.68).setFill(); NSBezierPath(ovalIn: NSRect(x: 1180, y: 410, width: 230, height: 230)).fill()

func ridge(_ base: CGFloat, _ height: CGFloat, _ phase: CGFloat, _ color: NSColor) {
    let p = NSBezierPath(); p.move(to: .zero)
    for x in stride(from: 0, through: w, by: 8) {
        let t = CGFloat(x) / 1920 * 6.283 + phase
        p.line(to: NSPoint(x: CGFloat(x), y: base + height * (0.55 * sin(t) + 0.3 * sin(2.3 * t + 1) + 0.15 * sin(5.1 * t))))
    }
    p.line(to: NSPoint(x: w, y: 0)); p.close(); color.setFill(); p.fill()
}
ridge(430, 90, 0.4, rgb(0.62, 0.30, 0.45)); ridge(340, 80, 2.1, rgb(0.40, 0.20, 0.40)); ridge(240, 60, 4.0, rgb(0.23, 0.13, 0.31))

// road
let road = NSBezierPath(); road.move(to: NSPoint(x: 560, y: 0)); road.line(to: NSPoint(x: 1360, y: 0)); road.line(to: NSPoint(x: 985, y: 262)); road.line(to: NSPoint(x: 960, y: 262)); road.close()
rgb(0.10, 0.08, 0.17).setFill(); road.fill()
rgb(0.98, 0.78, 0.50).setFill()
for (y, s) in [(20, 1.0), (105, 0.62), (170, 0.36), (215, 0.2)] as [(CGFloat, CGFloat)] {
    NSBezierPath(rect: NSRect(x: 965 - 8 * s, y: y, width: 16 * s, height: 58 * s)).fill()
}
// car from behind
rgb(0.86, 0.20, 0.28).setFill()
NSBezierPath(roundedRect: NSRect(x: 1010, y: 70, width: 190, height: 66), xRadius: 18, yRadius: 18).fill()
NSBezierPath(roundedRect: NSRect(x: 1040, y: 116, width: 130, height: 56), xRadius: 22, yRadius: 22).fill()
rgb(0.12, 0.10, 0.22).setFill(); NSBezierPath(roundedRect: NSRect(x: 1054, y: 126, width: 102, height: 34), xRadius: 12, yRadius: 12).fill()
rgb(0.05, 0.04, 0.09).setFill()
for x in [1022, 1154] { NSBezierPath(roundedRect: NSRect(x: x, y: 54, width: 34, height: 26), xRadius: 8, yRadius: 8).fill() }
rgb(1, 0.80, 0.45).setFill()
for x in [1020, 1166] { NSBezierPath(roundedRect: NSRect(x: x, y: 96, width: 24, height: 14), xRadius: 5, yRadius: 5).fill() }

try! rep.representation(using: .png, properties: [:])!.write(to: URL(fileURLWithPath: CommandLine.arguments[1]))
