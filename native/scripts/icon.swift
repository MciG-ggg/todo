import AppKit

let directory = URL(fileURLWithPath: CommandLine.arguments[1])
for size in [16, 32, 128, 256, 512] {
    for scale in [1, 2] {
        let pixels = size * scale
        let bitmap = NSBitmapImageRep(
            bitmapDataPlanes: nil,
            pixelsWide: pixels,
            pixelsHigh: pixels,
            bitsPerSample: 8,
            samplesPerPixel: 4,
            hasAlpha: true,
            isPlanar: false,
            colorSpaceName: .deviceRGB,
            bytesPerRow: 0,
            bitsPerPixel: 0
        )!
        NSGraphicsContext.saveGraphicsState()
        NSGraphicsContext.current = NSGraphicsContext(bitmapImageRep: bitmap)
        let p = CGFloat(pixels)
        let outer = NSRect(x: p * 0.055, y: p * 0.055, width: p * 0.89, height: p * 0.89)
        let radius = p * 0.21

        NSColor(calibratedWhite: 0.07, alpha: 1).setFill()
        NSBezierPath(roundedRect: outer, xRadius: radius, yRadius: radius).fill()

        NSColor(calibratedWhite: 1, alpha: 0.10).setStroke()
        let border = NSBezierPath(roundedRect: outer.insetBy(dx: p * 0.012, dy: p * 0.012), xRadius: radius, yRadius: radius)
        border.lineWidth = p * 0.018
        border.stroke()

        NSColor.white.setStroke()
        let check = NSBezierPath()
        check.lineWidth = p * 0.075
        check.lineCapStyle = .round
        check.lineJoinStyle = .round
        check.move(to: NSPoint(x: p * 0.28, y: p * 0.53))
        check.line(to: NSPoint(x: p * 0.43, y: p * 0.37))
        check.line(to: NSPoint(x: p * 0.73, y: p * 0.67))
        check.stroke()

        NSGraphicsContext.restoreGraphicsState()
        let name = "icon_\(size)x\(size)\(scale == 2 ? "@2x" : "").png"
        try bitmap.representation(using: .png, properties: [:])!.write(to: directory.appendingPathComponent(name))
    }
}
