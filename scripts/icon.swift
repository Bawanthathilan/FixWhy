// Draws the app icon. build-app.sh joins this with Sources/FixWhy/Mark.swift.
let folder = CommandLine.arguments[1]
for (points, scale) in [16, 32, 128, 256, 512].flatMap({ size in [1, 2].map { (size, $0) } }) {
    let pixels = points * scale
    let bitmap = NSBitmapImageRep(
        bitmapDataPlanes: nil, pixelsWide: pixels, pixelsHigh: pixels, bitsPerSample: 8, samplesPerPixel: 4,
        hasAlpha: true, isPlanar: false, colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0)!
    NSGraphicsContext.current = NSGraphicsContext(bitmapImageRep: bitmap)
    let zoom = NSAffineTransform()
    zoom.scale(by: CGFloat(pixels) / 1024)
    zoom.concat()
    NSColor(srgbRed: 0.07, green: 0.36, blue: 0.27, alpha: 1).setFill()
    NSBezierPath(roundedRect: NSRect(x: 100, y: 100, width: 824, height: 824), xRadius: 185, yRadius: 185).fill()
    Mark.draw(question: .white, check: NSColor(srgbRed: 1, green: 0.84, blue: 0.36, alpha: 1))
    let name = "icon_\(points)x\(points)\(scale == 2 ? "@2x" : "").png"
    try! bitmap.representation(using: .png, properties: [:])!.write(to: URL(filePath: folder).appending(path: name))
}
