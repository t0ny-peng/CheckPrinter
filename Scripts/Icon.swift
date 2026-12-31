import AppKit

for base in [16, 32, 128, 256, 512] {
    for factor in [1, 2] {
        let n = base * factor
        let bitmap = NSBitmapImageRep(
            bitmapDataPlanes: nil, pixelsWide: n, pixelsHigh: n, bitsPerSample: 8,
            samplesPerPixel: 4, hasAlpha: true, isPlanar: false, colorSpaceName: .deviceRGB, bytesPerRow: 0,
            bitsPerPixel: 0)!
        NSGraphicsContext.saveGraphicsState()
        NSGraphicsContext.current = NSGraphicsContext(bitmapImageRep: bitmap)
        let transform = NSAffineTransform()
        transform.scale(by: CGFloat(n) / 1024)
        transform.concat()
        func rect(_ x: CGFloat, _ y: CGFloat, _ w: CGFloat, _ h: CGFloat, _ r: CGFloat, _ color: NSColor) {
            color.setFill()
            NSBezierPath(roundedRect: NSRect(x: x, y: y, width: w, height: h), xRadius: r, yRadius: r).fill()
        }
        let navy = NSColor(red: 0.06, green: 0.18, blue: 0.35, alpha: 1)
        let sky = NSColor(red: 0.16, green: 0.46, blue: 0.85, alpha: 1)
        let bg = NSBezierPath(
            roundedRect: NSRect(x: 84, y: 84, width: 856, height: 856), xRadius: 192, yRadius: 192)
        NSGradient(starting: navy, ending: sky)!.draw(in: bg, angle: 70)
        rect(285, 570, 454, 226, 28, .white)
        rect(186, 356, 652, 296, 60, NSColor(white: 0.82, alpha: 1))
        rect(238, 387, 548, 79, 24, navy)
        rect(716, 548, 55, 30, 15, sky)
        rect(270, 201, 484, 230, 14, .white)
        rect(310, 340, 166, 24, 9, navy)
        rect(310, 285, 224, 19, 7, sky)
        let tick = NSBezierPath()
        tick.lineWidth = 38
        tick.lineCapStyle = .round
        tick.lineJoinStyle = .round
        tick.move(to: NSPoint(x: 575, y: 312))
        tick.line(to: NSPoint(x: 616, y: 268))
        tick.line(to: NSPoint(x: 710, y: 370))
        NSColor(red: 0, green: 0.56, blue: 0.36, alpha: 1).setStroke()
        tick.stroke()
        NSGraphicsContext.restoreGraphicsState()
        let suffix = factor == 2 ? "@2x" : ""
        try bitmap.representation(using: .png, properties: [:])!.write(
            to: URL(fileURLWithPath: ".build/CheckPrinter.iconset/icon_\(base)x\(base)\(suffix).png"))
    }
}
