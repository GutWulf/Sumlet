import AppKit

// Both icons share the same paths in a 1024-point coordinate system.
func drawMark(template: Bool) {
    let square = NSBezierPath(roundedRect: NSRect(x: 100, y: 100, width: 824, height: 824), xRadius: 188, yRadius: 188)
    if !template {
        NSGraphicsContext.saveGraphicsState()
        let shadow = NSShadow()
        shadow.shadowBlurRadius = 28
        shadow.shadowOffset = NSSize(width: 0, height: -14)
        shadow.shadowColor = NSColor.black.withAlphaComponent(0.3)
        shadow.set()
        NSColor.black.setFill()
        square.fill()
        NSGraphicsContext.restoreGraphicsState()
        // A stepped gradient avoids noisy dither in the large ICNS renditions.
        NSGraphicsContext.saveGraphicsState()
        square.addClip()
        let context = NSGraphicsContext.current!.cgContext
        context.setShouldAntialias(false)
        for i in 0..<256 {
            let t = CGFloat(i) / 255
            let color = NSColor(srgbRed: 0.17+0.36*t*t, green: 0.15+0.34*t,
                                blue: 0.67+0.33*t*(2-t), alpha: 1)
            context.setFillColor(color.cgColor)
            context.fill(CGRect(x: 0, y: 100+824*CGFloat(i)/256, width: 1024, height: 824/256.0))
        }
        NSGraphicsContext.restoreGraphicsState()
        square.lineWidth = 6
        NSColor.white.withAlphaComponent(0.23).setStroke()
        square.stroke()
    }
    let sigma = NSBezierPath()
    sigma.move(to: NSPoint(x: 709,y: 699))
    sigma.line(to: NSPoint(x: 709,y: 739))
    sigma.line(to: NSPoint(x: 320,y: 739))
    sigma.line(to: NSPoint(x: 526,y: 512))
    sigma.line(to: NSPoint(x: 320,y: 285))
    sigma.line(to: NSPoint(x: 709,y: 285))
    sigma.line(to: NSPoint(x: 709,y: 325))
    sigma.lineWidth = template ? 86 : 94
    sigma.lineCapStyle = .round
    sigma.lineJoinStyle = .round
    NSGraphicsContext.saveGraphicsState()
    if !template {
        let shadow = NSShadow()
        shadow.shadowBlurRadius = 18
        shadow.shadowOffset = NSSize(width: 0, height: -12)
        shadow.shadowColor = NSColor.black.withAlphaComponent(0.22)
        shadow.set()
    }
    (template ? NSColor.black : NSColor.white).setStroke()
    sigma.stroke()
    (template ? NSColor.black : NSColor(srgbRed: 0.42, green: 1, blue: 0.83, alpha: 1)).setFill()
    NSBezierPath(ovalIn: NSRect(x: 641, y: 444, width: 136, height: 136)).fill()
    NSGraphicsContext.restoreGraphicsState()
}

func statusIcon() -> NSImage {
    let image = NSImage(size: NSSize(width: 18,height: 18), flipped: false) { _ in
        let transform = NSAffineTransform()
        transform.translateX(by: 9, yBy: 9)
        transform.scale(by: 0.028)
        transform.translateX(by: -535, yBy: -512)
        transform.concat()
        drawMark(template: true)
        return true
    }
    image.isTemplate = true
    image.accessibilityDescription = "Sumlet"
    return image
}
