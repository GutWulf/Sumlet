import AppKit
@main struct Icon {
    static func main() throws {
        for size in [16,32,128,256,512] {
            for factor in 1...2 {
                let px = size * factor
                let bitmap = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: px, pixelsHigh: px,
                    bitsPerSample: 8, samplesPerPixel: 4, hasAlpha: true, isPlanar: false,
                    colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0)!
                NSGraphicsContext.saveGraphicsState()
                NSGraphicsContext.current = NSGraphicsContext(bitmapImageRep: bitmap)
                let transform = NSAffineTransform()
                transform.scale(by: CGFloat(px)/1024)
                transform.concat()
                drawMark(template: false)
                NSGraphicsContext.restoreGraphicsState()
                let suffix = factor == 1 ? "" : "@2x"
                let path = "build/Sumlet.iconset/icon_\(size)x\(size)\(suffix).png"
                try bitmap.representation(using: .png, properties: [:])!.write(to: URL(fileURLWithPath: path))
            }
        }
    }
}
