import Foundation

/// Uygulamanın widget'a bıraktığı durum. Konum içermez.
public struct WidgetState: Codable, Equatable, Sendable {
    public var recording: Bool
    /// "Duruyor", "Araçta"…
    public var status: String
    public var meters: Double
    public var day: String
    public var updated: Double

    public init(recording: Bool, status: String, meters: Double, day: String, updated: Double) {
        self.recording = recording; self.status = status; self.meters = meters; self.day = day; self.updated = updated
    }

    /// Kayıt açık görünüyor ama uygulama uzun süredir haber vermedi.
    public func isStale(at t: Double) -> Bool { recording && t - updated > 3600 }
}

extension [Segment] {
    /// O andaki konum (fotoğrafı ize yerleştirmek için). Boşlukta, uçtan en çok
    /// 10 dakika uzaksa en yakın uç; yoksa nil.
    public func position(at t: Double) -> (lat: Double, lon: Double)? {
        var best: (d: Double, p: TrackPoint)?
        for s in self {
            guard let a = s.points.first, let b = s.points.last else { continue }
            if t < a.t { if a.t - t <= 600, a.t - t < best?.d ?? .infinity { best = (a.t - t, a) }; continue }
            if t > b.t { if t - b.t <= 600, t - b.t < best?.d ?? .infinity { best = (t - b.t, b) }; continue }
            let i = s.points.lastIndex { $0.t <= t }!
            guard i + 1 < s.points.count else { return (b.lat, b.lon) }
            let p = s.points[i], q = s.points[i + 1], u = q.t > p.t ? (t - p.t) / (q.t - p.t) : 0
            return (p.lat + (q.lat - p.lat) * u, p.lon + (q.lon - p.lon) * u)
        }
        return best.map { ($0.p.lat, $0.p.lon) }
    }
}
