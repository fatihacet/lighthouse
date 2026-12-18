// Draws the app icon and writes it as an .icns: swift scripts/generate-icon.swift Resources/AppIcon.icns
import AppKit

let output = CommandLine.arguments.dropFirst().first ?? "Resources/AppIcon.icns"

func render(size: CGFloat) -> Data {
    let rep = NSBitmapImageRep(
        bitmapDataPlanes: nil, pixelsWide: Int(size), pixelsHigh: Int(size), bitsPerSample: 8,
        samplesPerPixel: 4, hasAlpha: true, isPlanar: false, colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0
    )!
    NSGraphicsContext.saveGraphicsState()
    NSGraphicsContext.current = NSGraphicsContext(bitmapImageRep: rep)
    let scale = size / 1024

    // macOS icon grid: an 824pt rounded square centered on a 1024 canvas.
    let rect = NSRect(x: 100 * scale, y: 100 * scale, width: 824 * scale, height: 824 * scale)
    let shape = NSBezierPath(roundedRect: rect, xRadius: 185 * scale, yRadius: 185 * scale)
    NSGraphicsContext.current?.saveGraphicsState()
    let shadow = NSShadow()
    shadow.shadowColor = NSColor.black.withAlphaComponent(0.3)
    shadow.shadowBlurRadius = 20 * scale
    shadow.shadowOffset = NSSize(width: 0, height: -8 * scale)
    shadow.set()
    NSGradient(colors: [
        NSColor(calibratedRed: 0.04, green: 0.09, blue: 0.24, alpha: 1),
        NSColor(calibratedRed: 0.05, green: 0.33, blue: 0.48, alpha: 1),
    ])!.draw(in: shape, angle: 90)
    NSGraphicsContext.current?.restoreGraphicsState()

    // Light beam sweeping from the top.
    NSGraphicsContext.current?.saveGraphicsState()
    shape.addClip()
    let beam = NSBezierPath()
    let lamp = NSPoint(x: 512 * scale, y: 690 * scale)
    beam.move(to: lamp)
    beam.line(to: NSPoint(x: 924 * scale, y: 860 * scale))
    beam.line(to: NSPoint(x: 924 * scale, y: 600 * scale))
    beam.close()
    let mirror = NSBezierPath()
    mirror.move(to: lamp)
    mirror.line(to: NSPoint(x: 100 * scale, y: 860 * scale))
    mirror.line(to: NSPoint(x: 100 * scale, y: 600 * scale))
    mirror.close()
    let beamGradient = NSGradient(colors: [
        NSColor(calibratedRed: 1, green: 0.9, blue: 0.55, alpha: 0.75),
        NSColor(calibratedRed: 1, green: 0.9, blue: 0.55, alpha: 0),
    ])!
    beamGradient.draw(in: beam, angle: 0)
    beamGradient.draw(in: mirror, angle: 180)
    NSGraphicsContext.current?.restoreGraphicsState()

    // The lighthouse: a tapered striped tower, a gallery, a glowing lantern room and a roof.
    func point(_ x: CGFloat, _ y: CGFloat) -> NSPoint { NSPoint(x: x * scale, y: y * scale) }
    func polygon(_ points: [NSPoint]) -> NSBezierPath {
        let path = NSBezierPath()
        path.move(to: points[0])
        points.dropFirst().forEach { path.line(to: $0) }
        path.close()
        return path
    }
    NSGraphicsContext.current?.saveGraphicsState()
    shape.addClip()
    let white = NSColor(calibratedWhite: 0.97, alpha: 1)
    let red = NSColor(calibratedRed: 0.86, green: 0.25, blue: 0.24, alpha: 1)
    // Ground
    NSColor(calibratedRed: 0.03, green: 0.07, blue: 0.18, alpha: 1).setFill()
    NSBezierPath(ovalIn: NSRect(x: 230 * scale, y: 40 * scale, width: 564 * scale, height: 200 * scale)).fill()
    // Tower, bottom 380 wide at y 170, top 220 wide at y 560.
    let tower = polygon([point(322, 170), point(702, 170), point(622, 560), point(402, 560)])
    white.setFill()
    tower.fill()
    NSGraphicsContext.current?.saveGraphicsState()
    tower.addClip()
    red.setFill()
    for band in [(250.0, 330.0), (410.0, 490.0)] {
        NSBezierPath(rect: NSRect(x: 0, y: band.0 * scale, width: size, height: (band.1 - band.0) * scale)).fill()
    }
    NSGraphicsContext.current?.restoreGraphicsState()
    // Gallery
    white.setFill()
    NSBezierPath(roundedRect: NSRect(x: 372 * scale, y: 556 * scale, width: 280 * scale, height: 30 * scale),
                 xRadius: 8 * scale, yRadius: 8 * scale).fill()
    // Lantern glow and glass
    let glow = NSGradient(colors: [
        NSColor(calibratedRed: 1, green: 0.92, blue: 0.6, alpha: 0.9),
        NSColor(calibratedRed: 1, green: 0.92, blue: 0.6, alpha: 0),
    ])!
    glow.draw(fromCenter: point(512, 640), radius: 0, toCenter: point(512, 640), radius: 170 * scale, options: [])
    NSColor(calibratedRed: 1, green: 0.88, blue: 0.45, alpha: 1).setFill()
    NSBezierPath(rect: NSRect(x: 432 * scale, y: 586 * scale, width: 160 * scale, height: 100 * scale)).fill()
    white.setFill()
    for x in [432.0, 502.0, 572.0] {
        NSBezierPath(rect: NSRect(x: x * scale, y: 586 * scale, width: 20 * scale, height: 100 * scale)).fill()
    }
    // Roof
    red.setFill()
    polygon([point(412, 686), point(612, 686), point(512, 770)]).fill()
    white.setFill()
    NSBezierPath(ovalIn: NSRect(x: 498 * scale, y: 760 * scale, width: 28 * scale, height: 28 * scale)).fill()
    NSGraphicsContext.current?.restoreGraphicsState()
    NSGraphicsContext.restoreGraphicsState()
    return rep.representation(using: .png, properties: [:])!
}

let iconset = URL(fileURLWithPath: NSTemporaryDirectory()).appendingPathComponent("AppIcon-\(UUID().uuidString).iconset")
try FileManager.default.createDirectory(at: iconset, withIntermediateDirectories: true)
for base in [16, 32, 128, 256, 512] {
    try render(size: CGFloat(base)).write(to: iconset.appendingPathComponent("icon_\(base)x\(base).png"))
    try render(size: CGFloat(base * 2)).write(to: iconset.appendingPathComponent("icon_\(base)x\(base)@2x.png"))
}
let process = Process()
process.executableURL = URL(fileURLWithPath: "/usr/bin/iconutil")
process.arguments = ["-c", "icns", iconset.path, "-o", output]
try process.run()
process.waitUntilExit()
try? FileManager.default.removeItem(at: iconset)
print(process.terminationStatus == 0 ? "Wrote \(output)" : "iconutil failed")
