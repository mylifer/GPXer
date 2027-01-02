import Foundation

/// Yola oturtulan çizginin sağlaması. Yol verisi eksik ya da kaymış olabilir, otopark
/// ve site içi hiç yoktur; kesin ölçümle çelişen yerde telefonun ölçtüğü çizgi kalır.
extension RoadMatcher {
    /// Çizgi kesin ölçümden bu kadar (m) ayrılabilir: yolun yarı genişliği ve haritanın payı.
    static let slack = 6.0
    /// Ölçüm, belirsizliği bu kadarsa (m) yoldan üstündür.
    static let sure = 10.0
    /// Ölçülen çizgiye, iki çizgi bu kadar yaklaşınca geçilir (m); kalan fark bu kadar yola yayılır.
    static let meet = 4.0, ease = 40.0

    static func trusted(_ fit: [TrackPoint], _ raw: [TrackPoint]) -> [TrackPoint] {
        guard fit.count > 1, raw.count > 2 else { return fit }
        let o = raw[0], kx = 111_320 * cos(o.lat * .pi / 180), ky = 110_574.0
        func flat(_ p: [TrackPoint]) -> [Mark] { p.map { Mark(x: ($0.lon - o.lon) * kx, y: ($0.lat - o.lat) * ky, t: $0.t) } }
        let a = flat(fit), b = flat(raw)
        let away = nearest(b, on: a), back = nearest(a, on: b)
        var bad = raw.indices.map { raw[$0].acc <= sure && away[$0].d > max(slack, 2 * raw[$0].acc) }
        // Tek ölçüm sıçramış olabilir; yanındaki de aynı şeyi söylemeli. Durak çok ölçümün ortasıdır.
        bad = bad.indices.map { i in bad[i] && (raw[i].role != .move || (i > 0 && bad[i - 1]) || (i + 1 < bad.count && bad[i + 1])) }
        // Gidilmeyen yere girip çıkan çizgi: ölçümler yolun üstünde olsa da çizgi onlardan uzaktadır.
        var n = 0
        for i in fit.indices {
            while n + 2 < raw.count, raw[n + 1].t < fit[i].t { n += 1 }
            let l = raw[n], r = raw[n + 1]
            guard r.t - l.t <= 15, l.acc <= sure, r.acc <= sure, fit[i].role == .move, back[i].d > max(slack, 2 * max(l.acc, r.acc)) else { continue }
            bad[n] = true; bad[n + 1] = true
        }
        // Ölçümün 10 m gittiği yerde çizgi köşeye kadar uzanıp dönmüşse o yola sapılmamıştır.
        n = 0
        for i in 0..<(raw.count - 1) {
            let blind = raw[i + 1].t - raw[i].t > 15
            guard blind || max(raw[i].acc, raw[i + 1].acc) <= 1.5 * sure else { continue }
            while n < a.count, a[n].t < b[i].t { n += 1 }
            var way = 0.0, k = n
            while k + 1 < a.count, a[k + 1].t <= b[i + 1].t { way += hypot(a[k + 1].x - a[k].x, a[k + 1].y - a[k].y); k += 1 }
            let straight = hypot(b[i + 1].x - b[i].x, b[i + 1].y - b[i].y)
            // Uydu yokken uzun yol gerçek olabilir (virajlı yol); geldiği yöne giden aracın
            // arada kendi izini kesmesi olamaz.
            let wrong = blind ? way > 1.25 * straight && k > n && onward(b, i) && knotted(Array(a[n...k])) : way > 1.5 * straight + 2 * max(slack, raw[i].acc, raw[i + 1].acc)
            if wrong { bad[i] = true; bad[i + 1] = true }
        }
        guard bad.contains(true) else { return fit }
        var out: [TrackPoint] = [], f = 0, i = 0
        while i < raw.count {
            guard bad[i] else { i += 1; continue }
            var from = i, to = i
            while from > 0, bad[from] || away[from].d > meet { from -= 1 }
            while to < raw.count - 1, bad[to] || away[to].d > meet { to += 1 }
            while f < fit.count, fit[f].t < raw[from].t { out.append(fit[f]); f += 1 }
            out += eased(from...to)
            while f < fit.count, fit[f].t <= raw[to].t { f += 1 }
            i = to + 1
        }
        return out + fit[f...]

        /// Ölçülen çizginin iki ucu yoldaki çizgiye basamaksız bağlanır.
        func eased(_ r: ClosedRange<Int>) -> [TrackPoint] {
            var q = raw[r].map { p in
                var p = p
                p.fine = true
                return p
            }
            func pull(_ end: Int, _ order: some Sequence<Int>) {
                let e = away[end], dx = e.x - b[end].x, dy = e.y - b[end].y
                guard e.d <= 2 * meet, raw[end].role == .move else { return }
                var s = 0.0, last = end
                for k in order {
                    s += hypot(b[k].x - b[last].x, b[k].y - b[last].y)
                    last = k
                    guard s < ease, raw[k].role == .move else { return }
                    q[k - r.lowerBound].lon += dx * (1 - s / ease) / kx
                    q[k - r.lowerBound].lat += dy * (1 - s / ease) / ky
                }
            }
            if r.lowerBound > 0 { pull(r.lowerBound, r) }
            if r.upperBound < raw.count - 1 { pull(r.upperBound, r.reversed()) }
            return q
        }
    }

    /// Kopukluğa giren ve çıkan yön, aşılan yönle aynı mı?
    private static func onward(_ b: [Mark], _ i: Int) -> Bool {
        let d = (x: b[i + 1].x - b[i].x, y: b[i + 1].y - b[i].y), l = hypot(d.x, d.y)
        guard l > 100 else { return false }
        /// Uçtan en az 40 m ötedeki ölçüm.
        func side(_ from: Int, _ order: some Sequence<Int>) -> Bool {
            for k in order {
                let v = (x: k < i ? b[from].x - b[k].x : b[k].x - b[from].x, y: k < i ? b[from].y - b[k].y : b[k].y - b[from].y), m = hypot(v.x, v.y)
                if m >= 40 { return (v.x * d.x + v.y * d.y) / (m * l) > 0.85 }
            }
            return false
        }
        return side(i, (0..<i).reversed()) && side(i + 1, (i + 2)..<max(i + 2, b.count))
    }

    /// Çizgi kendi üstünden geçiyor mu?
    private static func knotted(_ p: [Mark]) -> Bool {
        func turn(_ a: Mark, _ b: Mark, _ c: Mark) -> Double { (b.x - a.x) * (c.y - a.y) - (b.y - a.y) * (c.x - a.x) }
        guard p.count > 3, p.count < 400 else { return false }
        for i in 0..<(p.count - 3) {
            for j in (i + 2)..<(p.count - 1) where turn(p[i], p[i + 1], p[j]) * turn(p[i], p[i + 1], p[j + 1]) < 0 && turn(p[j], p[j + 1], p[i]) * turn(p[j], p[j + 1], p[i + 1]) < 0 { return true }
        }
        return false
    }

    /// Araç yolun kenarında ya da cepte durur: çizgi yolun ortasında bitip durağa dik inmez,
    /// son metrelerde yana kayarak yanaşır; kalkışta da öyle ayrılır.
    static func docked(_ l: [TrackPoint]) -> [TrackPoint] {
        Array(moored(Array(moored(l).reversed())).reversed())
    }

    /// Durak en çok bu kadar yandaysa (m) yanaşılır; daha uzağı (otopark, bina) olduğu gibi kalır.
    static let curb = 15.0

    /// Sondaki durağa yanaşma.
    private static func moored(_ l: [TrackPoint]) -> [TrackPoint] {
        guard let s = l.last, s.role != .move, s.acc <= sure, l.count > 2 else { return l }
        let ky = 110_574.0, kx = 111_320 * cos(s.lat * .pi / 180)
        func at(_ i: Int) -> (x: Double, y: Double) { ((l[i].lon - s.lon) * kx, (l[i].lat - s.lat) * ky) }
        // Durağın ve ondan önce yolda durulan yerin yinelenen noktaları.
        guard let z = l.indices.last(where: { hypot(at($0).x, at($0).y) > 0.5 }) else { return l }
        let q = at(z), side = hypot(q.x, q.y)
        guard side > 2, side <= curb else { return l }
        var k = z
        while k > 0, hypot(at(k - 1).x - q.x, at(k - 1).y - q.y) < 0.5 { k -= 1 }
        // Zaten durağa doğru geliyorsa düzeltilecek bir şey yoktur.
        guard let far = l[..<k].indices.last(where: { hypot(at($0).x - q.x, at($0).y - q.y) >= 5 }) else { return l }
        let u = (x: q.x - at(far).x, y: q.y - at(far).y)
        guard (-q.x * u.x - q.y * u.y) / (hypot(u.x, u.y) * side) < 0.8 else { return l }
        let reach = min(ease, 5 * side)
        var tail: [TrackPoint] = [], run = 0.0, i = k, last = q
        // Yanaşmanın başladığı yere dek geri gidilir; oradaki nokta çizgiye eklenir.
        while i > 0 {
            let p = at(i - 1), d = hypot(p.x - last.x, p.y - last.y)
            guard l[i - 1].role == .move else { break }
            if run + d >= reach {
                let v = (reach - run) / max(d, 0.001)
                var c = l[i - 1]
                c.lon = s.lon + (last.x + (p.x - last.x) * v) / kx
                c.lat = s.lat + (last.y + (p.y - last.y) * v) / ky
                c.t = l[i].t + (l[i - 1].t - l[i].t) * v
                if l[i].t >= l[i - 1].t { c.guess = l[i].guess }
                tail.append(c)
                break
            }
            run += d
            last = p
            i -= 1
            var c = l[i]
            c.lon -= q.x * (1 - run / reach) / kx
            c.lat -= q.y * (1 - run / reach) / ky
            tail.append(c)
        }
        // Yolda durulan yerin köşesi düşer, durakları durağa taşınır.
        let stops = l[k...z].filter { $0.role != .move }.map { p in
            var p = p
            (p.lat, p.lon) = (s.lat, s.lon)
            return p
        }
        return Array(l[..<i]) + tail.reversed() + stops + Array(l[(z + 1)...])
    }

    struct Mark { var x: Double, y: Double, t: Double }

    /// Her noktaya, öteki çizginin aynı dakikadaki kısmının en yakın yeri.
    static func nearest(_ p: [Mark], on line: [Mark], within: Double = 45) -> [(d: Double, x: Double, y: Double)] {
        var lo = 1
        return p.map { q in
            while lo < line.count - 1, line[lo].t < q.t - within { lo += 1 }
            var best = (d: Double.infinity, x: q.x, y: q.y), i = lo
            while i < line.count, i == lo || line[i - 1].t <= q.t + within {
                let a = line[i - 1], dx = line[i].x - a.x, dy = line[i].y - a.y, l = dx * dx + dy * dy
                let u = l > 0 ? max(0, min(1, ((q.x - a.x) * dx + (q.y - a.y) * dy) / l)) : 0
                let x = a.x + u * dx, y = a.y + u * dy, d = hypot(x - q.x, y - q.y)
                if d < best.d { best = (d, x, y) }
                i += 1
            }
            return best
        }
    }
}
