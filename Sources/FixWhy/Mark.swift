import AppKit

/// The FixWhy mark: a question mark ("why") that ends in a check mark ("fix").
/// scripts/icon.swift draws the app icon with this file too. Drawn on a 1024-point square.
enum Mark {
    static func draw(question: NSColor, check: NSColor) {
        let hook = NSBezierPath()
        hook.appendArc(withCenter: NSPoint(x: 512, y: 640), radius: 136, startAngle: 172, endAngle: -42, clockwise: true)
        hook.curve(to: NSPoint(x: 512, y: 432), controlPoint1: NSPoint(x: 573, y: 505), controlPoint2: NSPoint(x: 512, y: 494))
        stroke(hook, 88, question)
        let tick = NSBezierPath()
        tick.move(to: NSPoint(x: 432, y: 288))
        tick.line(to: NSPoint(x: 496, y: 228))
        tick.line(to: NSPoint(x: 612, y: 340))
        stroke(tick, 78, check)
    }

    /// macOS colors this one to match the menu bar.
    static let menuBar: NSImage = {
        let image = NSImage(size: NSSize(width: 18, height: 18), flipped: false) { _ in
            let zoom = NSAffineTransform()
            zoom.translateX(by: 9, yBy: 9)
            zoom.scale(by: 16 / 640)
            zoom.translateX(by: -512, yBy: -506)
            zoom.concat()
            draw(question: .black, check: .black)
            return true
        }
        image.isTemplate = true
        image.accessibilityDescription = "FixWhy"
        return image
    }()

    private static func stroke(_ path: NSBezierPath, _ width: CGFloat, _ color: NSColor) {
        path.lineWidth = width
        path.lineCapStyle = .round
        path.lineJoinStyle = .round
        color.setStroke()
        path.stroke()
    }
}
