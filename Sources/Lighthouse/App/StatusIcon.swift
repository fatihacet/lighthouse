import AppKit

enum StatusIcon {
    /// A lighthouse silhouette with two light beams, drawn as a template image for the menu bar.
    static func make() -> NSImage {
        let image = NSImage(size: NSSize(width: 22, height: 18), flipped: false) { _ in
            NSColor.black.setFill()
            let shape = NSBezierPath()
            // Ground.
            shape.appendRoundedRect(NSRect(x: 5.5, y: 0.5, width: 11, height: 1.4), xRadius: 0.7, yRadius: 0.7)
            // Tapered tower.
            shape.move(to: NSPoint(x: 7.6, y: 1.9))
            shape.line(to: NSPoint(x: 14.4, y: 1.9))
            shape.line(to: NSPoint(x: 13.2, y: 9.6))
            shape.line(to: NSPoint(x: 8.8, y: 9.6))
            shape.close()
            // Gallery.
            shape.appendRoundedRect(NSRect(x: 7.8, y: 9.6, width: 6.4, height: 1.2), xRadius: 0.4, yRadius: 0.4)
            // Lantern room.
            shape.appendRect(NSRect(x: 9.1, y: 10.8, width: 3.8, height: 2.7))
            // Roof and finial.
            shape.move(to: NSPoint(x: 8.5, y: 13.5))
            shape.line(to: NSPoint(x: 13.5, y: 13.5))
            shape.line(to: NSPoint(x: 11, y: 15.8))
            shape.close()
            shape.appendOval(in: NSRect(x: 10.4, y: 15.6, width: 1.2, height: 1.2))
            shape.fill()

            // A slim beam of light on each side of the lantern.
            let center = NSPoint(x: 11, y: 12.15)
            for side in [-1.0, 1.0] {
                let beam = NSBezierPath()
                beam.move(to: NSPoint(x: center.x + side * 3.6, y: center.y - 0.45))
                beam.line(to: NSPoint(x: center.x + side * 10.4, y: center.y - 1.4))
                beam.line(to: NSPoint(x: center.x + side * 10.4, y: center.y + 1.4))
                beam.line(to: NSPoint(x: center.x + side * 3.6, y: center.y + 0.45))
                beam.close()
                beam.fill()
            }

            // Cut the tower's stripes and the lantern window out of the silhouette.
            NSGraphicsContext.current?.compositingOperation = .clear
            for y in [3.7, 6.6] {
                let band = NSBezierPath(rect: NSRect(x: 7, y: y, width: 8, height: 1.1))
                band.fill()
            }
            NSBezierPath(rect: NSRect(x: 10.1, y: 11.4, width: 1.8, height: 1.5)).fill()
            return true
        }
        image.isTemplate = true
        image.accessibilityDescription = "Lighthouse"
        return image
    }
}
