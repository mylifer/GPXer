import Foundation

/// İzi GPX 1.1 olarak yazar. Doğruluk, hareket türü ve boşluk nedeni `gpxer`
/// ad alanındaki uzantılardadır; tanımayan programlar bunları atlar.
public enum GPX {
    static let namespace = "https://github.com/mylifer/GPXer/tracker/1"

    public static func write(_ segments: [Segment], name: String, notes: [UserNote] = [], desc: String? = nil, open: Bool = false) -> String {
        let time = Date.ISO8601FormatStyle(includingFractionalSeconds: true)
        func num(_ v: Double, _ digits: Int) -> String {
            String(format: "%.\(digits)f", locale: Locale(identifier: "en_US_POSIX"), v)
        }
        var o = """
        <?xml version="1.0" encoding="UTF-8"?>
        <gpx version="1.1" creator="GPXer Tracker"\(open ? " gpxer:open=\"1\"" : "") xmlns="http://www.topografix.com/GPX/1/1" xmlns:gpxer="\(namespace)" xmlns:gpxtpx="http://www.garmin.com/xmlschemas/TrackPointExtension/v1">

        """
        for n in notes {
            o += "  <wpt lat=\"\(num(n.lat, 7))\" lon=\"\(num(n.lon, 7))\"><time>\(Date(timeIntervalSince1970: n.t).formatted(time))</time><name>\(escape(n.title))</name>"
            if let a = n.audio { o += "<link href=\"\(escape("notlar/" + a))\"/>" }
            o += "</wpt>\n"
        }
        o += "  <trk>\n    <name>\(escape(name))</name>\n"
        if let desc { o += "    <desc>\(escape(desc))</desc>\n" }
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
                if let h = p.hr { o += "<gpxtpx:TrackPointExtension><gpxtpx:hr>\(num(h, 0))</gpxtpx:hr></gpxtpx:TrackPointExtension>" }
                o += "</extensions></trkpt>\n"
            }
            o += "    </trkseg>\n"
        }
        return o + "  </trk>\n</gpx>\n"
    }

    static func escape(_ s: String) -> String {
        s.replacingOccurrences(of: "&", with: "&amp;").replacingOccurrences(of: "<", with: "&lt;").replacingOccurrences(of: ">", with: "&gt;").replacingOccurrences(of: "\"", with: "&quot;")
    }

    /// Yalnızca verilen zaman aralığındaki noktalar (gün dosyası için). Sınırı
    /// aşan duruş (gece evde) sınırda bölünür: her gün kendi payını taşır.
    public static func clip(_ segments: [Segment], from: Double, to: Double) -> [Segment] {
        segments.compactMap { s in
            var p = s.points.filter { $0.t >= from && $0.t < to }
            for (a, b) in zip(s.points, s.points.dropFirst()) where a.role == .arrive && b.role == .depart && b.t >= from && a.t < to {
                if a.t < from { var x = a; x.t = from; p.insert(x, at: 0) }
                if b.t >= to { var x = b; x.t = to - 1; if x.t > p.last!.t { p.append(x) } }
            }
            // Yoldayken sınırdan geçilmişse çizgi tam sınırda bölünür: gece yarısında iki günün
            // arasında birkaç yüz metre kaybolmasın.
            for (a, b) in zip(s.points, s.points.dropFirst()) where !(a.role == .arrive && b.role == .depart) && a.t < to && b.t > from {
                func at(_ t: Double) -> TrackPoint {
                    var x = b
                    let k = (t - a.t) / (b.t - a.t)
                    x.t = t; x.lat = a.lat + (b.lat - a.lat) * k; x.lon = a.lon + (b.lon - a.lon) * k; x.role = .move
                    return x
                }
                if a.t < from { var x = at(from); x.guess = nil; if p.first.map({ $0.t > from }) ?? true { p.insert(x, at: 0) } }
                if b.t >= to, to - 0.001 > max(a.t, from) { p.append(at(to - 0.001)) }
            }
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
