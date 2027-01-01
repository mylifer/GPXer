import Foundation

/// Uydu kısa süre koparsa aradaki yol, iki uç arasındaki en kısa yoldur. Tahmindir:
/// yalnızca süre ve uzunluk o yola uyuyorsa çizilir, uymuyorsa (mola, dolaşma)
/// boşluk kesik çizgi olarak kalır.
extension RoadMatcher {
    /// Kopma en çok bu kadar sürer (sn) ve bu kadar uzar (m, kuş uçuşu).
    static let longest = 1200.0, widest = 10_000.0
    /// Bundan hızlı aşılan boşluk araçla geçilmiştir (m/s). Uçların hızına bakılmaz:
    /// kapalı otoparktan çıkan ya da terminalde inen telefon orada yürüyordur.
    static let driven = 2.5

    func bridge(_ segments: [Segment]) -> [Segment] {
        guard segments.count > 1 else { return segments }
        var out: [Segment] = [], lone: [Segment] = []
        for (i, s) in segments.enumerated() {
            let cut = s.gap == .signal || s.gap == .app
            if cut, !out.isEmpty, i < segments.count - 1, Self.isStray(s) { lone.append(s); continue }
            // Koparken gelen tek tük ölçüm, bulunan yolun yanındaysa yolun içindedir.
            if cut, let last = out.last, let way = way(last.points, s.points, hints: lone.flatMap { ($0.hints ?? []) + $0.points } + (s.hints ?? [])), lone.allSatisfy({ l in
                l.points.allSatisfy { p in way.contains { meters($0.lat, $0.lon, p.lat, p.lon) <= 300 + p.acc } }
            }) {
                var rest = s.points
                rest[0].guess = true
                out[out.count - 1].points += way + rest
            } else { out += lone + [s] }
            lone = []
        }
        return out + lone
    }

    /// Kopukluğun ortasında bir an görünüp yitirilen yer.
    private static func isStray(_ s: Segment) -> Bool {
        guard let a = s.points.first, let b = s.points.last, b.t - a.t <= 30 else { return false }
        return s.points.allSatisfy { $0.role == .move && meters(a.lat, a.lon, $0.lat, $0.lon) <= 50 }
    }

    /// Yönü ve hızı anlamak için uçtan en az bu kadar uzaktaki ölçüme bakılır.
    private static func side(_ p: some Collection<TrackPoint>) -> (at: TrackPoint, next: TrackPoint, speed: Double)? {
        guard let a = p.first, let b = p.first(where: { meters(a.lat, a.lon, $0.lat, $0.lon) >= 25 }), abs(a.t - b.t) <= 60 else { return nil }
        return (a, b, meters(a.lat, a.lon, b.lat, b.lon) / max(abs(a.t - b.t), 1))
    }

    /// Kaba konumlardan geçen kabataslak yol: birbirinin hatası içinde kalanlar
    /// (yerinde sayan, eski yeri yineleyen) ve yetişilemeyecek sıçramalar atılır.
    static func corridor(_ a: TrackPoint, _ b: TrackPoint, _ hints: [TrackPoint]) -> [TrackPoint] {
        var out = [a]
        for h in hints where h.t > a.t && h.t < b.t {
            let l = out[out.count - 1], d = meters(l.lat, l.lon, h.lat, h.lon), e = meters(h.lat, h.lon, b.lat, b.lon)
            guard d > max(l.acc, h.acc), e > max(b.acc, h.acc) else { continue }
            guard d - l.acc - h.acc <= 45 * (h.t - l.t), e - h.acc - b.acc <= 45 * (b.t - h.t) else { continue }
            out.append(h)
        }
        return out + [b]
    }

    private func way(_ p: [TrackPoint], _ q: [TrackPoint], hints: [TrackPoint]) -> [TrackPoint]? {
        guard let a = p.last, let b = q.first, b.t > a.t, b.t - a.t <= Self.longest else { return nil }
        let via = Self.corridor(a, b, hints), time = b.t - a.t
        let d = zip(via, via.dropFirst()).reduce(0) { $0 + meters($1.0.lat, $1.0.lon, $1.1.lat, $1.1.lon) }
        guard d >= 100, d <= Self.widest else { return nil }
        // Yalnızca araçla gidilen uçta yön bellidir; ötekinde yakındaki her yola bakılır.
        let after = Self.side(q).flatMap { $0.speed >= 4 ? $0 : nil }
        let before = a.role == .depart ? nil : Self.side(p.reversed()).flatMap { $0.speed >= 3 ? $0 : nil }
        let foot = d / time < Self.driven
        if foot {
            // Araç yavaş aşılan boşlukta durmuştur; yaya oyalanmadan yürümüş olmalı.
            guard before == nil, after == nil, d / time >= 0.5 else { return nil }
        }
        guard let r = shortest(via, before: before?.next, after: after?.next, foot: foot) else { return nil }
        let all = r.length
        guard all <= 1.35 * d + 250, all / time <= (foot ? 3 : 42) else { return nil }
        var corners = r.corners.filter { $0.s > 1 && $0.s < all - 1 }
        // Dümdüz yolda da aradaki tür belli olsun.
        if corners.isEmpty { corners = [(all / 2, (a.lat + b.lat) / 2, (a.lon + b.lon) / 2)] }
        return corners.map { s, lat, lon in
            var c = a
            c.role = .move
            c.fine = true
            c.guess = true
            c.motion = foot ? .walking : .automotive
            c.hr = nil
            (c.lat, c.lon, c.t) = (lat, lon, a.t + time * s / all)
            if let e = a.ele, let f = b.ele { c.ele = e + (f - e) * s / all }
            return c
        }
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
