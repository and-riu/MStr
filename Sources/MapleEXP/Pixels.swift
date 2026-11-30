import CoreGraphics
import Foundation

/// An RGBA8 copy of a picture with the top row first, for reading pixels directly.
struct Pixels {
    let width: Int
    let height: Int
    let data: [UInt8]

    init?(_ img: CGImage) {
        let w = img.width, h = img.height
        var buf = [UInt8](repeating: 0, count: w * h * 4)
        let ok = buf.withUnsafeMutableBytes { raw -> Bool in
            guard let ctx = CGContext(data: raw.baseAddress, width: w, height: h, bitsPerComponent: 8,
                                      bytesPerRow: w * 4, space: CGColorSpace(name: CGColorSpace.sRGB)!,
                                      bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue) else { return false }
            ctx.draw(img, in: CGRect(x: 0, y: 0, width: w, height: h))
            return true
        }
        guard ok else { return nil }
        width = w
        height = h
        data = buf
    }

    @inline(__always) func rgb(_ x: Int, _ y: Int) -> (Double, Double, Double) {
        let cx = min(max(x, 0), width - 1), cy = min(max(y, 0), height - 1)
        let i = (cy * width + cx) * 4
        return (Double(data[i]), Double(data[i + 1]), Double(data[i + 2]))
    }

    /// Bilinear sample at a point in pixel coordinates (pixel centres at +0.5).
    func sample(_ x: Double, _ y: Double) -> (Double, Double, Double) {
        let fx = x - 0.5, fy = y - 0.5
        let x0 = Int(floor(fx)), y0 = Int(floor(fy))
        let ax = fx - Double(x0), ay = fy - Double(y0)
        let a = rgb(x0, y0), b = rgb(x0 + 1, y0), c = rgb(x0, y0 + 1), d = rgb(x0 + 1, y0 + 1)
        func mix(_ p: Double, _ q: Double, _ r: Double, _ s: Double) -> Double {
            (p * (1 - ax) + q * ax) * (1 - ay) + (r * (1 - ax) + s * ax) * ay
        }
        return (mix(a.0, b.0, c.0, d.0), mix(a.1, b.1, c.1, d.1), mix(a.2, b.2, c.2, d.2))
    }

    /// Area-average resize of a region to n x n (as OpenCV's INTER_AREA when shrinking), rounded like uint8.
    func areaResize(x: Double, y: Double, w: Double, h: Double, to n: Int) -> [(Double, Double, Double)] {
        var out = [(Double, Double, Double)](repeating: (0, 0, 0), count: n * n)
        let sx = w / Double(n), sy = h / Double(n)
        for oy in 0..<n {
            let y0 = y + Double(oy) * sy, y1 = y0 + sy
            for ox in 0..<n {
                let x0 = x + Double(ox) * sx, x1 = x0 + sx
                var acc = (0.0, 0.0, 0.0), wsum = 0.0
                var py = Int(floor(y0))
                while Double(py) < y1 {
                    let wy = min(Double(py + 1), y1) - max(Double(py), y0)
                    var px = Int(floor(x0))
                    while Double(px) < x1 {
                        let wx = min(Double(px + 1), x1) - max(Double(px), x0)
                        let wgt = wx * wy
                        if wgt > 0 {
                            let p = rgb(px, py)
                            acc.0 += p.0 * wgt; acc.1 += p.1 * wgt; acc.2 += p.2 * wgt
                            wsum += wgt
                        }
                        px += 1
                    }
                    py += 1
                }
                out[oy * n + ox] = wsum > 0 ? ((acc.0 / wsum).rounded(), (acc.1 / wsum).rounded(), (acc.2 / wsum).rounded()) : (0, 0, 0)
            }
        }
        return out
    }
}

/// Where the game's UI is in a captured window: the game lays its UI out on a 1024 x 768 design area,
/// centred on the bottom edge of the window's content and scaled (from beanguri's ui_layout.py).
struct GameLayout {
    let width: Double      // content (game) width in pixels
    let height: Double     // content height in pixels
    let top: Double        // the title bar's height in pixels (0 in fullscreen)

    /// Screen pixels per design pixel: (UI Size "Default", UI Size "Ideal"), most likely first.
    var candidateScales: [Double] {
        let def = max(1.0, height / 768)
        let ideal: Double = height >= 1440 ? 2 : 1
        return abs(def - ideal) < 0.01 * def ? [def] : [def, ideal]
    }

    /// A point given in design pixels from the bottom centre, in picture pixels.
    func point(dx: Double, dy: Double, scale: Double) -> (Double, Double) {
        (width / 2 + dx * scale, top + height + dy * scale)
    }
}
