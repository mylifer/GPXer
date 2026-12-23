import Foundation

/// Adlandırılmış yer; masaüstünün `places.json` biçimiyle aynıdır.
public struct NamedPlace: Codable, Equatable, Identifiable, Sendable {
    public var id: String
    public var name: String
    public var lat: Double
    public var lon: Double
    public var radiusM: Double
    /// Gizlilik bölgesi: paylaşırken çevresi çıkarılır.
    public var `private`: Bool

    public init(id: String = UUID().uuidString.lowercased(), name: String, lat: Double, lon: Double, radiusM: Double = 100, private p: Bool = false) {
        self.id = id; self.name = name; self.lat = lat; self.lon = lon; self.radiusM = radiusM; self.private = p
    }

    public func contains(_ la: Double, _ lo: Double) -> Bool { meters(lat, lon, la, lo) <= radiusM }
}

/// Bulunulan yere bırakılan yazılı ya da sesli not.
public struct UserNote: Codable, Equatable, Identifiable, Sendable {
    public var id: String
    public var t: Double
    public var lat: Double
    public var lon: Double
    public var text: String
    /// `notlar/` klasöründeki ses dosyasının adı.
    public var audio: String?

    public init(id: String = UUID().uuidString.lowercased(), t: Double, lat: Double, lon: Double, text: String, audio: String? = nil) {
        self.id = id; self.t = t; self.lat = lat; self.lon = lon; self.text = text; self.audio = audio
    }

    public var title: String {
        let s = text.trimmingCharacters(in: .whitespacesAndNewlines)
        return s.isEmpty ? (audio == nil ? "Not" : "Sesli not") : s
    }
}

public enum Privacy {
    /// Masaüstündekiyle aynı kural: en az 300 m.
    static func hidden(_ lat: Double, _ lon: Double, _ places: [NamedPlace]) -> Bool {
        places.contains { $0.private && meters($0.lat, $0.lon, lat, lon) <= max(300, $0.radiusM) }
    }

    /// Gizli yerlerin çevresindeki noktalar çıkar; iz orada bölünür.
    public static func strip(_ segments: [Segment], places: [NamedPlace]) -> [Segment] {
        guard places.contains(where: \.private) else { return segments }
        var out: [Segment] = []
        for s in segments {
            var cur = Segment(gap: s.gap, points: [])
            for p in s.points {
                if hidden(p.lat, p.lon, places) {
                    if !cur.points.isEmpty { out.append(cur) }
                    cur = Segment(gap: nil, points: [])
                } else { cur.points.append(p) }
            }
            if !cur.points.isEmpty { out.append(cur) }
        }
        return out
    }

    public static func strip(_ notes: [UserNote], places: [NamedPlace]) -> [UserNote] {
        notes.filter { !hidden($0.lat, $0.lon, places) }
    }
}
