import Foundation

/// Türü düzeltilmiş bir yolculuğun yolu. Aynı yoldan benzer hızla yapılan
/// sonraki yolculuklar (dönüşü de) aynı türü alır.
public struct LearnedRoute: Codable, Equatable, Sendable {
    /// Eşit aralıklı 24 nokta: enlem, boylam, enlem, boylam…
    public var line: [Double]
    public var meters: Double
    /// Ortalama hız (m/s).
    public var speed: Double

    static let samples = 24

    public init?(_ segments: [Segment], from: Double, to: Double) {
        let p = segments.flatMap(\.points).filter { $0.t >= from && $0.t <= to }
        guard p.count > 1, to > from else { return nil }
        var cum = [0.0]
        for (a, b) in zip(p, p.dropFirst()) { cum.append(cum.last! + TrackerCore.meters(a.lat, a.lon, b.lat, b.lon)) }
        let total = cum.last!
        guard total > 300 else { return nil }
        var out: [Double] = [], k = 0
        for i in 0..<Self.samples {
            let d = total * Double(i) / Double(Self.samples - 1)
            while k + 2 < cum.count, cum[k + 1] < d { k += 1 }
            let u = cum[k + 1] > cum[k] ? min(1, (d - cum[k]) / (cum[k + 1] - cum[k])) : 0
            out += [((p[k].lat + (p[k + 1].lat - p[k].lat) * u) * 1e5).rounded() / 1e5, ((p[k].lon + (p[k + 1].lon - p[k].lon) * u) * 1e5).rounded() / 1e5]
        }
        line = out
        meters = total
        speed = total / (to - from)
    }

    private func at(_ i: Int) -> (Double, Double) { (line[2 * i], line[2 * i + 1]) }

    /// Metro gibi yer altı yolculuklarında konum kabadır: 300 m pay bırakılır,
    /// ama uçlar da toplam uzunluk da tutmalıdır.
    public func matches(_ o: LearnedRoute) -> Bool {
        guard line.count == 2 * Self.samples, o.line.count == line.count else { return false }
        guard o.meters / meters > 0.75, o.meters / meters < 1.33, o.speed / speed > 0.4, o.speed / speed < 2.5 else { return false }
        for back in [false, true] {
            var near = 0
            var ends = true
            for i in 0..<Self.samples {
                let a = at(i), b = o.at(back ? Self.samples - 1 - i : i), d = TrackerCore.meters(a.0, a.1, b.0, b.1)
                // Uzun yolda örnekler birbirinden uzak düşebilir.
                if d <= max(300, meters * 0.03) { near += 1 }
                if (i == 0 || i == Self.samples - 1) && d > 500 { ends = false }
            }
            if ends && near >= Self.samples * 17 / 20 { return true }
        }
        return false
    }
}
