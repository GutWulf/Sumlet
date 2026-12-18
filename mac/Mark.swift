import AppKit

// The menu bar template and the app icon share a 1024-point silhouette.
let sigmaPoints = [
    CGPoint(x: 709, y: 699), CGPoint(x: 709, y: 739),
    CGPoint(x: 320, y: 739), CGPoint(x: 526, y: 512),
    CGPoint(x: 320, y: 285), CGPoint(x: 709, y: 285),
    CGPoint(x: 709, y: 325)
]
let markDot = CGRect(x: 641, y: 444, width: 136, height: 136)

func statusIcon() -> NSImage {
    let image = NSImage(size: NSSize(width: 18,height: 18), flipped: false) { _ in
        let transform = NSAffineTransform()
        transform.translateX(by: 9, yBy: 9)
        transform.scale(by: 0.028)
        transform.translateX(by: -535, yBy: -512)
        transform.concat()
        let sigma = NSBezierPath()
        sigma.move(to: sigmaPoints[0])
        for point in sigmaPoints.dropFirst() { sigma.line(to: point) }
        sigma.lineWidth = 86
        sigma.lineCapStyle = .round
        sigma.lineJoinStyle = .round
        NSColor.black.set()
        sigma.stroke()
        NSBezierPath(ovalIn: markDot).fill()
        return true
    }
    image.isTemplate = true
    image.accessibilityDescription = "Sumlet"
    return image
}
