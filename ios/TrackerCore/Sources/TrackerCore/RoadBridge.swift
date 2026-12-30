import Foundation

/// Araçla giderken uydu kısa süre koparsa aradaki yol, iki uç arasındaki en kısa
/// araç yoludur. Tahmindir: yalnızca süre ve uzunluk o yola uyuyorsa çizilir,
/// uymuyorsa (mola, dolaşma) boşluk kesik çizgi olarak kalır.
extension RoadMatcher {
    /// Kopma en çok bu kadar sürer (sn) ve bu kadar uzar (m, kuş uçuşu).
    static let longest = 600.0, widest = 10_000.0

    func bridge(_ segments: [Segment]) -> [Segment] {
        guard segments.count > 1 else { return segments }
        var out: [Segment] = [], lone: [Segment] = []
        for s in segments {
            let cut = s.gap == .signal || s.gap == .app
            if cut, s.points.count == 1, s.points[0].role == .move, !out.isEmpty { lone.append(s); continue }
            // Koparken gelen tek tük ölçüm, bulunan yolun yanındaysa yolun içindedir.
            if cut, let last = out.last, let way = way(last.points, s.points), lone.allSatisfy({ l in
                let p = l.points[0]
                return way.contains { meters($0.lat, $0.lon, p.lat, p.lon) <= 300 + p.acc }
            }) {
                out[out.count - 1].points += way + s.points
            } else { out += lone + [s] }
            lone = []
        }
        return out + lone
    }

    /// Yönü ve hızı anlamak için uçtan en az bu kadar uzaktaki ölçüme bakılır.
    private static func side(_ p: some Collection<TrackPoint>) -> (at: TrackPoint, next: TrackPoint, speed: Double)? {
        guard let a = p.first, let b = p.first(where: { meters(a.lat, a.lon, $0.lat, $0.lon) >= 25 }), abs(a.t - b.t) <= 60 else { return nil }
        return (a, b, meters(a.lat, a.lon, b.lat, b.lon) / max(abs(a.t - b.t), 1))
    }

    private func way(_ p: [TrackPoint], _ q: [TrackPoint]) -> [TrackPoint]? {
        guard let a = p.last, let b = q.first, b.t > a.t, b.t - a.t <= Self.longest else { return nil }
        let d = meters(a.lat, a.lon, b.lat, b.lon), time = b.t - a.t
        guard d >= 100, d <= Self.widest else { return nil }
        // İki yanda da araçla gidiliyor olmalı; duraktan çıkışta yalnızca ilerisi bilinir.
        guard let after = Self.side(q), after.speed >= 4 else { return nil }
        let before = a.role == .depart ? nil : Self.side(p.reversed())
        guard a.role == .depart || (before?.speed ?? 0) >= 3 else { return nil }
        guard d / time >= 4, let r = shortest(from: a, before: before?.next, to: b, after: after.next) else { return nil }
        let all = r.length
        guard all <= 1.35 * d + 250, all / time <= 42 else { return nil }
        var out: [TrackPoint] = []
        for (s, lat, lon) in r.corners where s > 1 && s < all - 1 {
            var c = a
            c.role = .move
            c.motion = .automotive
            c.hr = nil
            (c.lat, c.lon, c.t) = (lat, lon, a.t + time * s / all)
            if let e = a.ele, let f = b.ele { c.ele = e + (f - e) * s / all }
            out.append(c)
        }
        return out
    }
}

/// En küçüğü başta tutan yığın.
struct Heap {
    private var a: [(d: Double, n: Int)] = []
    mutating func push(_ d: Double, _ n: Int) {
        a.append((d, n))
        var i = a.count - 1
        while i > 0, a[i].d < a[(i - 1) / 2].d { a.swapAt(i, (i - 1) / 2); i = (i - 1) / 2 }
    }
    mutating func pop() -> (d: Double, n: Int)? {
        guard let top = a.first else { return nil }
        let l = a.removeLast()
        guard !a.isEmpty else { return top }
        a[0] = l
        var i = 0
        while true {
            var m = i
            for c in [2 * i + 1, 2 * i + 2] where c < a.count && a[c].d < a[m].d { m = c }
            if m == i { return top }
            a.swapAt(i, m)
            i = m
        }
    }
}
