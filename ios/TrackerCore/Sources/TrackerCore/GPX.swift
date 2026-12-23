import Foundation

/// İzi GPX 1.1 olarak yazar. Doğruluk, hareket türü ve boşluk nedeni `gpxer`
/// ad alanındaki uzantılardadır; tanımayan programlar bunları atlar.
public enum GPX {
    static let namespace = "https://github.com/mylifer/GPXer/tracker/1"

    public static func write(_ segments: [Segment], name: String) -> String {
        let time = Date.ISO8601FormatStyle(includingFractionalSeconds: true)
        func num(_ v: Double, _ digits: Int) -> String {
            String(format: "%.\(digits)f", locale: Locale(identifier: "en_US_POSIX"), v)
        }
        var o = """
        <?xml version="1.0" encoding="UTF-8"?>
        <gpx version="1.1" creator="GPXer Tracker" xmlns="http://www.topografix.com/GPX/1/1" xmlns:gpxer="\(namespace)">
          <trk>
            <name>\(escape(name))</name>

        """
        for s in segments where !s.points.isEmpty {
            o += "    <trkseg>\n"
            for (i, p) in s.points.enumerated() {
                o += "      <trkpt lat=\"\(num(p.lat, 7))\" lon=\"\(num(p.lon, 7))\">"
                if let e = p.ele { o += "<ele>\(num(e, 1))</ele>" }
                o += "<time>\(Date(timeIntervalSince1970: p.t).formatted(time))</time><extensions>"
                o += "<gpxer:acc>\(num(p.acc, 0))</gpxer:acc>"
                if p.motion != .unknown { o += "<gpxer:motion>\(p.motion.rawValue)</gpxer:motion>" }
                if p.role != .move { o += "<gpxer:stop>\(p.role.rawValue)</gpxer:stop>" }
                if i == 0, let g = s.gap { o += "<gpxer:gap>\(g.rawValue)</gpxer:gap>" }
                o += "</extensions></trkpt>\n"
            }
            o += "    </trkseg>\n"
        }
        return o + "  </trk>\n</gpx>\n"
    }

    static func escape(_ s: String) -> String {
        s.replacingOccurrences(of: "&", with: "&amp;").replacingOccurrences(of: "<", with: "&lt;").replacingOccurrences(of: ">", with: "&gt;")
    }

    /// Yalnızca verilen zaman aralığındaki noktalar (gün dosyası için).
    public static func clip(_ segments: [Segment], from: Double, to: Double) -> [Segment] {
        segments.compactMap { s in
            let p = s.points.filter { $0.t >= from && $0.t < to }
            return p.isEmpty ? nil : Segment(gap: p.first == s.points.first ? s.gap : nil, points: p)
        }
    }
}

extension [Segment] {
    /// Parça içi toplam yol (m); boşluklar sayılmaz.
    public var distance: Double {
        reduce(0) { sum, s in
            sum + zip(s.points, s.points.dropFirst()).reduce(0) { $0 + meters($1.0.lat, $1.0.lon, $1.1.lat, $1.1.lon) }
        }
    }
}
