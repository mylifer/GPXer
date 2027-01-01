import Foundation

/// Günün herhangi bir anında nerede olunduğu: Saat Kaydırıcısı parmak gezdikçe sorar.
public struct TrackClock: Sendable {
    private let t: [Double], lat: [Double], lon: [Double]
    /// Parçanın ilk noktası → öncesindeki boşluğun nedeni.
    private let breaks: [Int: GapReason]

    public init(_ track: [Segment]) {
        var t: [Double] = [], lat: [Double] = [], lon: [Double] = [], breaks: [Int: GapReason] = [:]
        t.reserveCapacity(track.reduce(0) { $0 + $1.points.count })
        for s in track {
            if let g = s.gap, !t.isEmpty { breaks[t.count] = g }
            for p in s.points where p.t >= t.last ?? -.infinity { t.append(p.t); lat.append(p.lat); lon.append(p.lon) }
        }
        self.t = t; self.lat = lat; self.lon = lon; self.breaks = breaks
    }

    /// Boşlukta iki uç bundan yakınsa orada durulmuştur (m).
    static let near = 300.0

    /// O andaki yer; kaydın olmadığı, nereden geçildiği bilinmeyen anda nil.
    public func place(at x: Double) -> (lat: Double, lon: Double)? {
        guard let first = t.first, let last = t.last, x >= first, x <= last else { return nil }
        // `x`'ten sonraki ilk nokta.
        var a = 0, b = t.count
        while a < b { let m = (a + b) / 2; if t[m] <= x { a = m + 1 } else { b = m } }
        guard a > 0, a < t.count else { return (lat[t.count - 1], lon[t.count - 1]) }
        let i = a - 1, part = (x - t[i]) / max(t[a] - t[i], 0.001)
        if let g = breaks[a], g != .flight, meters(lat[i], lon[i], lat[a], lon[a]) > Self.near { return nil }
        return Self.between((lat[i], lon[i]), (lat[a], lon[a]), part)
    }

    /// İki yerin arası, dünyanın eğriliği üzerinden: uçuş haritada da böyle çizilir.
    static func between(_ a: (lat: Double, lon: Double), _ b: (lat: Double, lon: Double), _ part: Double) -> (lat: Double, lon: Double) {
        if meters(a.lat, a.lon, b.lat, b.lon) < 20_000 { return (a.lat + (b.lat - a.lat) * part, a.lon + (b.lon - a.lon) * part) }
        let r = Double.pi / 180
        func unit(_ p: (lat: Double, lon: Double)) -> (x: Double, y: Double, z: Double) { (cos(p.lat * r) * cos(p.lon * r), cos(p.lat * r) * sin(p.lon * r), sin(p.lat * r)) }
        let u = unit(a), v = unit(b), w = acos(min(1, max(-1, u.x * v.x + u.y * v.y + u.z * v.z)))
        guard w > 1e-9 else { return a }
        let p = sin((1 - part) * w) / sin(w), q = sin(part * w) / sin(w)
        let x = p * u.x + q * v.x, y = p * u.y + q * v.y, z = p * u.z + q * v.z
        return (atan2(z, (x * x + y * y).squareRoot()) / r, atan2(y, x) / r)
    }
}
