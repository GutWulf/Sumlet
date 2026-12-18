import AppKit

// Lagoon artwork is rendered only by the build tool. The mask and dot see
// the same color field, in the same 1024-point coordinates as the menu icon.
@main struct Icon {
    private static let field = CGRect(x: 264, y: 232, width: 512, height: 560)
    private static let palette = [
        [0x00d7dd, 0x15e3da, 0x93f1ba, 0xd5f98a, 0xfffa59],
        [0x00b8f3, 0x00dcea, 0x22e7d9, 0x76efb9, 0xaaf794],
        [0x0096fc, 0x00c3f7, 0x00dbef, 0x00e3dc, 0x00e8ca],
        [0x007ffa, 0x009cff, 0x00bff9, 0x00d7ed, 0x00bdfc],
        [0x6666fa, 0x2a7bff, 0x008aff, 0x008cfb, 0x007bfd],
        [0x9165f3, 0x5966fc, 0x086efc, 0x0072ff, 0x0075fa],
        [0x9954ee, 0x6559fb, 0x1459fa, 0x005af6, 0x0059f8]
    ]

    // Sample just the smooth color field at up to 128 x 140. The silhouette
    // and its antialiased edge are drawn at full resolution at every size.
    private static func lagoon(_ px: Int) -> CGImage {
        let width = min(128, max(16, px/2))
        let height = Int(CGFloat(width) * field.height / field.width)
        var bytes = [UInt8]()
        bytes.reserveCapacity(width*height*3)
        for y in 0..<height {
            let v = (Double(y)+0.5) * Double(palette.count-1) / Double(height)
            let row = Int(v)
            for x in 0..<width {
                let u = (Double(x)+0.5) * Double(palette[0].count-1) / Double(width)
                let col = Int(u)
                for shift in [16,8,0] {
                    func blend(_ r: Int) -> Double {
                        let a = Double(palette[r][col] >> shift & 255)
                        let b = Double(palette[r][col+1] >> shift & 255)
                        return a + (b-a) * (u-Double(col))
                    }
                    let top = blend(row)
                    bytes.append(UInt8((top + (blend(row+1)-top) * (v-Double(row))).rounded()))
                }
            }
        }
        let source = CGDataProvider(data: Data(bytes) as CFData)!
        return CGImage(width: width, height: height, bitsPerComponent: 8, bitsPerPixel: 24,
                       bytesPerRow: width*3, space: CGColorSpace(name: CGColorSpace.sRGB)!,
                       bitmapInfo: [], provider: source, decode: nil, shouldInterpolate: false,
                       intent: .defaultIntent)!
    }

    private static func draw(_ c: CGContext, pixels: Int) {
        let frame = CGRect(x: 100, y: 100, width: 824, height: 824)
        let tile = CGMutablePath()
        // Continuous corners ease into the straight sides of the macOS tile.
        tile.move(to: CGPoint(x: 100, y: 354))
        tile.addCurve(to: CGPoint(x: 354, y: 100), control1: CGPoint(x: 100, y: 167), control2: CGPoint(x: 167, y: 100))
        tile.addLine(to: CGPoint(x: 670, y: 100))
        tile.addCurve(to: CGPoint(x: 924, y: 354), control1: CGPoint(x: 857, y: 100), control2: CGPoint(x: 924, y: 167))
        tile.addLine(to: CGPoint(x: 924, y: 670))
        tile.addCurve(to: CGPoint(x: 670, y: 924), control1: CGPoint(x: 924, y: 857), control2: CGPoint(x: 857, y: 924))
        tile.addLine(to: CGPoint(x: 354, y: 924))
        tile.addCurve(to: CGPoint(x: 100, y: 670), control1: CGPoint(x: 167, y: 924), control2: CGPoint(x: 100, y: 857))
        tile.closeSubpath()
        c.saveGState()
        c.setShadow(offset: CGSize(width: 0, height: -0.014*CGFloat(pixels)),
                    blur: 0.018*CGFloat(pixels), color: CGColor(gray: 0, alpha: 0.22))
        c.setFillColor(CGColor(gray: 1, alpha: 1))
        c.addPath(tile)
        c.fillPath()
        c.restoreGState()
        c.saveGState()
        c.addPath(tile)
        c.clip()
        c.setShouldAntialias(false)
        for i in 0..<128 {
            let t = pow(CGFloat(i)/127, 1.45)
            c.setFillColor(CGColor(srgbRed: 0.992-0.09*t, green: 0.993-0.066*t, blue: 1-0.01*t, alpha: 1))
            c.fill(CGRect(x: 100, y: 924-824*CGFloat(i+1)/128, width: 824, height: 824/128.0))
        }
        c.restoreGState()
        // Normalize the overlapping joins before using even-odd fill for
        // the inset shadow, so corners and end caps never turn into holes.
        let line = CGMutablePath()
        line.addLines(between: sigmaPoints)
        let mark = CGMutablePath()
        mark.addPath(line.copy(strokingWithWidth: 94, lineCap: .round, lineJoin: .round, miterLimit: 10))
        mark.addEllipse(in: markDot)
        let cutout = mark.normalized(using: .winding)
        c.addPath(cutout)
        c.clip()
        c.interpolationQuality = .none
        c.draw(lagoon(pixels), in: field)
        if pixels >= 64 {
            // Cast a soft shadow from the inside edge of the white face.
            c.setShadow(offset: CGSize(width: 0, height: -CGFloat(pixels)*0.004),
                        blur: CGFloat(pixels)*0.010, color: CGColor(gray: 0, alpha: 0.16))
            c.addRect(frame)
            c.addPath(cutout)
            c.setFillColor(CGColor(gray: 1, alpha: 1))
            c.fillPath(using: .evenOdd)
        }
    }

    // Sample the stroke intersections and the dot. An even-odd hole
    // exposes the white tile and desaturates one of these points.
    static func checkMark(_ image: NSBitmapImageRep) {
        let scale = CGFloat(image.pixelsWide) / 1024
        for (x,y) in [(352,302), (352,722), (482,512), (710,310), (710,714), (709,512)] {
            let color = image.colorAt(x: Int(CGFloat(x)*scale), y: Int(CGFloat(y)*scale))!.usingColorSpace(.sRGB)!
            precondition(color.saturationComponent > 0.18, "Missing color in \(image.pixelsWide) px icon at \(x), \(y)")
        }
    }

    static func main() throws {
        for size in [16,32,128,256,512] {
            for factor in 1...2 {
                let px = size * factor
                let bitmap = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: px, pixelsHigh: px,
                    bitsPerSample: 8, samplesPerPixel: 4, hasAlpha: true, isPlanar: false,
                    colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0)!
                let c = NSGraphicsContext(bitmapImageRep: bitmap)!.cgContext
                c.scaleBy(x: CGFloat(px)/1024, y: CGFloat(px)/1024)
                draw(c, pixels: px)
                checkMark(bitmap)
                let suffix = factor == 1 ? "" : "@2x"
                let path = "build/Sumlet.iconset/icon_\(size)x\(size)\(suffix).png"
                try bitmap.representation(using: .png, properties: [:])!.write(to: URL(fileURLWithPath: path))
            }
        }
    }
}
