import Foundation

/// İze kullanıcının yaptığı düzeltme. Ham günlük değişmez: düzeltmeler her
/// okumada uygulanır, silinince iz eski haline döner.
public struct TrackEdit: Codable, Equatable, Identifiable, Sendable {
    public var id: String
    public var from: Double
    public var to: Double
    /// Doluysa bu aralık o yerde duruştur; boşsa aralık silinir.
    public var lat: Double?
    public var lon: Double?
    public var made: Double

    public init(id: String = UUID().uuidString.lowercased(), from: Double, to: Double, lat: Double? = nil, lon: Double? = nil, made: Double) {
        self.id = id; self.from = from; self.to = to; self.lat = lat; self.lon = lon; self.made = made
    }

    public var isRemoval: Bool { lat == nil }
}

extension [TrackEdit] {
    /// Yapılış sırasıyla uygulanır.
    public func apply(_ track: [Segment]) -> [Segment] {
        sorted { ($0.made, $0.id) < ($1.made, $1.id) }.reduce(track) { t, e in
            if let la = e.lat, let lo = e.lon { return Self.stay(t, e.from, e.to, la, lo) }
            return Self.remove(t, e.from, e.to)
        }
    }

    private static func remove(_ track: [Segment], _ from: Double, _ to: Double) -> [Segment] {
        var out: [Segment] = []
        // Parça arada bitse de sonraki parçanın nedeni silinmedir.
        var pending = false
        for s in track {
            guard let a = s.points.first, let b = s.points.last, b.t > from, a.t < to else {
                out.append(pending && !s.points.isEmpty && out.count > 0 ? Segment(gap: .removed, points: s.points) : s)
                pending = false
                continue
            }
            // Uçtaki duruş noktaları komşu duruşa aittir: kalır.
            let head = s.points.filter { $0.t < from || ($0.t == from && $0.role != .arrive) }
            let tail = s.points.filter { $0.t > to || ($0.t == to && $0.role != .depart) }
            if !head.isEmpty { out.append(Segment(gap: pending ? .removed : s.gap, points: head)) }
            if !tail.isEmpty {
                out.append(Segment(gap: out.isEmpty ? nil : .removed, points: tail))
                pending = false
            } else { pending = !out.isEmpty }
        }
        return out
    }

    private static func stay(_ track: [Segment], _ from: Double, _ to: Double, _ lat: Double, _ lon: Double) -> [Segment] {
        guard let i = track.firstIndex(where: { ($0.points.last?.t ?? 0) >= from }), let j = track.lastIndex(where: { ($0.points.first?.t ?? .infinity) <= to }), i <= j else { return track }
        let all = track[i...j].flatMap(\.points)
        guard let near = all.first(where: { $0.t >= from }) ?? all.last else { return track }
        var a = near
        a.t = from; a.lat = lat; a.lon = lon; a.role = .arrive; a.motion = .stationary; a.hr = nil
        var b = a
        b.t = to; b.role = .depart
        let head = all.filter { $0.t < from }, tail = all.filter { $0.t > to }
        var out = [Segment](track[..<i])
        out.append(Segment(gap: track[i].gap, points: head + [a, b] + tail))
        out.append(contentsOf: track[(j + 1)...])
        return out
    }
}
