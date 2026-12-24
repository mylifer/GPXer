import Foundation

/// Seçilen izi izletir: ne kadar kaldı, yoldan çıkıldı mı.
public struct RouteFollower: Sendable {
    public struct State: Equatable, Sendable {
        /// Yola uzaklık (m).
        public var off: Double
        public var remaining: Double
        public var isOff: Bool
        public var arrived: Bool
    }

    public let line: [(lat: Double, lon: Double)]
    private let cum: [Double]
    private var progress = 0.0
    /// Gidiş yönü: en az 20 m'lik son yer değişimi (doğu, kuzey; m).
    private var anchor: (lat: Double, lon: Double)?
    private var heading = (x: 0.0, y: 0.0)
    private var far = 0
    private var farSince = 0.0
    private var isOff = false
    private var arrived = false
    /// Başladığı yerde biten rota: yarısı geçilmeden varılmış sayılmaz.
    private let isLoop: Bool
    private var passedMiddle = false

    public var total: Double { cum.last ?? 0 }

    public init?(line l: [(lat: Double, lon: Double)]) {
        guard l.count > 1 else { return nil }
        line = l
        var c = [0.0]
        for (a, b) in zip(l, l.dropFirst()) { c.append(c.last! + meters(a.lat, a.lon, b.lat, b.lon)) }
        cum = c
        isLoop = meters(l[0].lat, l[0].lon, l.last!.lat, l.last!.lon) < 200
        guard c.last! > 50 else { return nil }
    }

    /// En yakın yer: (uzaklık, yol boyunca konum). Yol kendini kesiyorsa ya da
    /// aynı yoldan dönüyorsa, ilerlemeye yakın ve gidiş yönündeki yeğlenir.
    private func nearest(_ la: Double, _ lo: Double) -> (off: Double, at: Double) {
        let ky = 111_195.0, kx = ky * cos(la * .pi / 180)
        var best = (cost: Double.infinity, off: Double.infinity, at: 0.0)
        for i in 1..<line.count {
            let ax = (line[i - 1].lon - lo) * kx, ay = (line[i - 1].lat - la) * ky
            let dx = (line[i].lon - line[i - 1].lon) * kx, dy = (line[i].lat - line[i - 1].lat) * ky, l2 = dx * dx + dy * dy
            let u = l2 > 0 ? max(0, min(1, -(ax * dx + ay * dy) / l2)) : 0
            let off = hypot(ax + u * dx, ay + u * dy), at = cum[i - 1] + u * (cum[i] - cum[i - 1])
            let jump = at - progress
            let against = dx * heading.x + dy * heading.y < 0 ? 30.0 : 0
            let cost = off + against + (jump < -50 ? min(200, -jump * 0.05) : jump > 150 ? min(200, (jump - 150) * 0.1) : 0)
            if cost < best.cost { best = (cost, off, at) }
        }
        return (best.off, best.at)
    }

    public mutating func update(t: Double, lat: Double, lon: Double, acc: Double) -> State {
        if let a = anchor {
            if meters(a.lat, a.lon, lat, lon) >= max(20, acc) {
                heading = ((lon - a.lon) * cos(lat * .pi / 180), lat - a.lat)
                anchor = (lat, lon)
            }
        } else { anchor = (lat, lon) }
        let n = nearest(lat, lon), limit = 50 + min(acc, 50)
        if n.off <= limit {
            far = 0
            if n.off <= limit * 0.7 { isOff = false }
            progress = n.at
            if progress > total * 0.35, progress < total * 0.75 { passedMiddle = true }
            if total - progress < 40, passedMiddle || !isLoop { arrived = true }
        } else {
            if far == 0 { farSince = t }
            far += 1
            // Tek sapan ölçüm uyarı vermez.
            if far >= 4, t - farSince >= 15 { isOff = true }
        }
        return State(off: n.off, remaining: max(0, total - progress), isOff: isOff, arrived: arrived)
    }
}
