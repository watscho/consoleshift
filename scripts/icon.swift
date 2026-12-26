// Draws the app icon: swift scripts/icon.swift, then resources/AppIcon.icns is updated
import AppKit

func draw(_ px: Int) -> Data {
    let rep = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: px, pixelsHigh: px, bitsPerSample: 8, samplesPerPixel: 4,
                               hasAlpha: true, isPlanar: false, colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0)!
    NSGraphicsContext.saveGraphicsState()
    NSGraphicsContext.current = NSGraphicsContext(bitmapImageRep: rep)
    let t = NSAffineTransform(); t.scale(by: CGFloat(px) / 1024); t.concat()

    // plate
    let plate = NSBezierPath(roundedRect: NSRect(x: 100, y: 100, width: 824, height: 824), xRadius: 186, yRadius: 186)
    NSGradient(starting: NSColor(srgbRed: 0.98, green: 0.55, blue: 0.25, alpha: 1), ending: NSColor(srgbRed: 0.80, green: 0.20, blue: 0.38, alpha: 1))!.draw(in: plate, angle: -70)

    // window
    let window = NSBezierPath(roundedRect: NSRect(x: 212, y: 262, width: 600, height: 500), xRadius: 56, yRadius: 56)
    NSColor(srgbRed: 0.10, green: 0.09, blue: 0.14, alpha: 1).setFill(); window.fill()
    NSColor(white: 1, alpha: 0.55).setFill()
    for i in 0..<3 { NSBezierPath(ovalIn: NSRect(x: 256 + i * 48, y: 700, width: 28, height: 28)).fill() }

    // controller
    let c = NSBezierPath()
    c.move(to: NSPoint(x: 512, y: 610))
    let half: [[CGFloat]] = [[470, 610, 440, 612, 400, 620], [330, 634, 300, 560, 286, 470], [272, 380, 288, 330, 326, 326],
                             [366, 322, 390, 420, 432, 436], [460, 444, 490, 442, 512, 442]]
    for p in half { c.curve(to: NSPoint(x: p[4], y: p[5]), controlPoint1: NSPoint(x: p[0], y: p[1]), controlPoint2: NSPoint(x: p[2], y: p[3])) }
    for i in stride(from: half.count - 1, through: 0, by: -1) {
        let p = half[i], end = i > 0 ? NSPoint(x: 1024 - half[i - 1][4], y: half[i - 1][5]) : NSPoint(x: 512, y: 610)
        c.curve(to: end, controlPoint1: NSPoint(x: 1024 - p[2], y: p[3]), controlPoint2: NSPoint(x: 1024 - p[0], y: p[1]))
    }
    c.close()
    NSColor.white.setFill(); c.fill()

    // buttons
    NSColor(srgbRed: 0.88, green: 0.32, blue: 0.34, alpha: 1).setFill()
    NSBezierPath(roundedRect: NSRect(x: 351, y: 522, width: 82, height: 26), xRadius: 8, yRadius: 8).fill()
    NSBezierPath(roundedRect: NSRect(x: 379, y: 494, width: 26, height: 82), xRadius: 8, yRadius: 8).fill()
    for (x, y) in [(632, 563), (632, 507), (604, 535), (660, 535)] { NSBezierPath(ovalIn: NSRect(x: x - 14, y: y - 14, width: 28, height: 28)).fill() }
    NSGraphicsContext.restoreGraphicsState()
    return rep.representation(using: .png, properties: [:])!
}

let set = URL(fileURLWithPath: NSTemporaryDirectory()).appendingPathComponent("AppIcon.iconset")
try? FileManager.default.removeItem(at: set)
try! FileManager.default.createDirectory(at: set, withIntermediateDirectories: true)
for s in [16, 32, 128, 256, 512] {
    try! draw(s).write(to: set.appendingPathComponent("icon_\(s)x\(s).png"))
    try! draw(s * 2).write(to: set.appendingPathComponent("icon_\(s)x\(s)@2x.png"))
}
let p = Process(); p.executableURL = URL(fileURLWithPath: "/usr/bin/iconutil")
p.arguments = ["-c", "icns", set.path, "-o", "resources/AppIcon.icns"]
try! p.run(); p.waitUntilExit()
try! draw(256).write(to: URL(fileURLWithPath: "docs/images/icon.png"))
print(p.terminationStatus == 0 ? "resources/AppIcon.icns updated" : "iconutil failed")
