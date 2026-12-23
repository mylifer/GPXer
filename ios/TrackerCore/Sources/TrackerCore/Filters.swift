import Foundation

/// Düz giden yoldaki ara noktaları eler: atılan hiçbir nokta kalan çizgiden
/// `tolerance` metreden uzak değildir; virajlar ve duruş noktaları korunur.
struct Compressor: Sendable {
    private var last: TrackPoint?
    private var held: [TrackPoint] = []

    mutating func push(_ p: TrackPoint, tolerance: Double, maxGap: Double) -> [TrackPoint] {
        guard let l = last else { last = p; return [p] }
        if p.role != .move {
            let r = finish() + [p]
            last = p
            return r
        }
        if let h = held.last, p.t - l.t > maxGap || h.motion != p.motion || held.contains(where: { off($0, l, p) > tolerance }) {
            last = h
            held = [p]
            return [h]
        }
        held.append(p)
        return []
    }

    mutating func finish() -> [TrackPoint] {
        defer { held.removeAll(); last = nil }
        return held.last.map { [$0] } ?? []
    }

    /// Noktanın a–b doğru parçasına uzaklığı (m).
    private func off(_ p: TrackPoint, _ a: TrackPoint, _ b: TrackPoint) -> Double {
        let kx = 111_320 * cos(a.lat * .pi / 180), ky = 110_574.0
        let bx = (b.lon - a.lon) * kx, by = (b.lat - a.lat) * ky
        let px = (p.lon - a.lon) * kx, py = (p.lat - a.lat) * ky
        let len2 = bx * bx + by * by
        let t = len2 == 0 ? 0 : min(1, max(0, (px * bx + py * by) / len2))
        return hypot(px - t * bx, py - t * by)
    }
}

/// Yükseklik: barometre kısa vadede çok hassas ama hava durumuyla kayar; GPS
/// kaymaz ama gürültülüdür. Barometrenin sıfırı yavaşça GPS'e çekilir.
/// Uçakta kabin basıncı yanıltır: yalnızca GPS kullanılır.
struct ElevationFilter: Sendable {
    private var rel: (t: Double, v: Double)?
    private var offset: Double?
    private var history: [(t: Double, ele: Double)] = []

    mutating func baro(t: Double, rel v: Double) {
        // Göreli yükseklik yeniden sıfırlanmış (uygulama yeniden açılmış) olabilir.
        if let r = rel, t - r.t > 300 || abs(v - r.v) > 30 + 15 * (t - r.t) { offset = nil }
        rel = (t, v)
    }

    mutating func gps(_ f: Fix, inFlight: Bool) {
        guard let alt = f.alt, let va = f.altAcc, va > 0, va <= 30 else { return }
        if inFlight { offset = nil; note(f.t, alt); return }
        guard let r = rel, f.t - r.t < 15 else { note(f.t, alt); return }
        let target = alt - r.v
        offset = offset.map { $0 + (target - $0) * min(0.1, 0.2 / max(va, 1)) } ?? target
        note(f.t, r.v + offset!)
    }

    private mutating func note(_ t: Double, _ e: Double) {
        history.append((t, e))
        if history.count > 400 { history.removeFirst(200) }
    }

    /// O ana en yakın (60 sn içinde) yükseklik.
    func value(at t: Double) -> Double? {
        history.last { $0.t <= t + 0.001 && t - $0.t < 60 }?.ele
    }
}
