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
