import Foundation

/// Kesikli ve noktalı çizginin yolu. Harita kare kare çizildiği için her kareye
/// yalnızca içinden geçen parça verilir; parça, izin başından uzaklığını da taşır,
/// böylece desen karelerin birleştiği yerde kaymaz. Uzun yolun tamamını kesiklere
/// bölmek (yakından bakınca on binlerce kesik) telefonu yorardı.
public struct DashPath: Sendable {
    public struct Run: Equatable, Sendable {
        /// Parçanın başının izin başından uzaklığı (harita birimi).
        public var from: Double
        public var points: [SIMD2<Double>]
    }

    let points: [SIMD2<Double>]
    /// Her noktanın izin başından uzaklığı.
    let at: [Double]
    public let low: SIMD2<Double>
    public let high: SIMD2<Double>
    public var isEmpty: Bool { points.isEmpty }

    /// - Parameter line: [enlem, boylam, enlem, boylam…]
    public init(_ line: [Double]) {
        var p: [SIMD2<Double>] = [], d: [Double] = []
        p.reserveCapacity(line.count / 2)
        for i in stride(from: 0, to: line.count - 1, by: 2) where line[i].isFinite && line[i + 1].isFinite {
            let m = TrackIndex.project(lat: line[i], lon: line[i + 1]), q = SIMD2(Double(m.x), Double(m.y))
            guard let last = p.last else { p.append(q); d.append(0); continue }
            let step = q - last, long = (step * step).sum().squareRoot()
            if long > 0 { p.append(q); d.append(d[d.count - 1] + long) }
        }
        if p.count < 2 { p = []; d = [] }
        points = p
        at = d
        low = p.reduce(SIMD2(.infinity, .infinity)) { pointwiseMin($0, $1) }
        high = p.reduce(SIMD2(-.infinity, -.infinity)) { pointwiseMax($0, $1) }
    }

    /// Kareye değen parçalar, karenin kenarında kesilmiş.
    public func runs(x: Double, y: Double, width: Double, height: Double, margin: Double) -> [Run] {
        let x0 = x - margin, y0 = y - margin, x1 = x + width + margin, y1 = y + height + margin
        guard !isEmpty, high.x >= x0, low.x <= x1, high.y >= y0, low.y <= y1 else { return [] }
        var out: [Run] = [], open = false
        points.withUnsafeBufferPointer { points in
            for i in 0..<(points.count - 1) {
                let a = points[i], b = points[i + 1], d = b - a
                var t0 = 0.0, t1 = 1.0, inside = true
                for (p, q) in [(-d.x, a.x - x0), (d.x, x1 - a.x), (-d.y, a.y - y0), (d.y, y1 - a.y)] {
                    if p == 0 { if q < 0 { inside = false; break } } else {
                        let r = q / p
                        if p < 0 { t0 = max(t0, r) } else { t1 = min(t1, r) }
                    }
                }
                guard inside, t0 < t1 else { open = false; continue }
                if !open || t0 > 0 { out.append(Run(from: at[i] + (at[i + 1] - at[i]) * t0, points: [a + d * t0])) }
                out[out.count - 1].points.append(t1 < 1 ? a + d * t1 : b)
                open = t1 == 1
            }
        }
        return out
    }
}
