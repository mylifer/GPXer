import Foundation

/// Bir günün özeti: haftalık/aylık döküm, yerde geçen süre ve arama bundan çıkar.
public struct DaySummary: Codable, Equatable, Identifiable, Sendable {
    public struct Trip: Codable, Equatable, Sendable {
        public var mode: TravelMode
        public var from: Double
        public var to: Double
        public var meters: Double
        /// Uçuşun iki ucu: [enlem, boylam, enlem, boylam]; eski önbellekte yok.
        public var ends: [Double]?
    }
    public struct Stay: Codable, Equatable, Sendable {
        public var from: Double
        public var to: Double
        public var lat: Double
        public var lon: Double
        public var district: String?
    }

    /// Yerel gün: "2026-12-23".
    public var day: String
    public var trips: [Trip]
    public var stays: [Stay]
    public var districts: [String]
    /// Hız, süre, rakım ve nabız; eski önbellekte yok.
    public var metrics: TrackMetrics?
    public var id: String { day }
    public var meters: Double { trips.reduce(0) { $0 + $1.meters } }

    public init(day: String, items: [DayItem], track: [Segment], districts d: Districts?) {
        self.day = day
        trips = items.compactMap { i in if case .trip(let m) = i.kind { Trip(mode: m, from: i.from, to: i.to, meters: i.distance, ends: m == .flight ? [i.start.lat, i.start.lon, i.end.lat, i.end.lon] : nil) } else { nil } }
        stays = items.filter { $0.kind == .stay }.map { Stay(from: $0.from, to: $0.to, lat: $0.start.lat, lon: $0.start.lon, district: d?.nearestName(lat: $0.start.lat, lon: $0.start.lon)) }
        if let d {
            // Üstünden uçulan ilçeye gidilmiş sayılmaz.
            let flights = trips.filter { $0.mode == .flight }
            var tally = RegionTally(d)
            for s in track { for p in s.points where !flights.contains(where: { p.t > $0.from && p.t < $0.to }) { tally.add(p.lat, p.lon, p.t) } }
            districts = tally.names.sorted()
        } else { districts = [] }
        metrics = TrackDetail(track).total
    }
}

/// Bir dönemin (hafta, ay, yıl) toplamı.
public struct PeriodStats: Equatable, Sendable {
    public struct Total: Equatable, Sendable { public var meters = 0.0; public var seconds = 0.0; public var count = 0 }

    public var modes: [TravelMode: Total] = [:]
    public var days = 0
    /// Uçuş dışı mesafe: tek uçuş bütün dönemi ezmesin.
    public var ground: Double { modes.filter { $0.key != .flight }.reduce(0) { $0 + $1.value.meters } }
    public var travelSeconds: Double { modes.values.reduce(0) { $0 + $1.seconds } }

    public init(_ list: some Sequence<DaySummary>) {
        for d in list {
            days += 1
            for t in d.trips {
                modes[t.mode, default: Total()].meters += t.meters
                modes[t.mode]!.seconds += t.to - t.from
                modes[t.mode]!.count += 1
            }
        }
    }
}

/// Bir yere yapılan ziyaretler.
public struct PlaceVisits: Equatable, Identifiable, Sendable {
    public struct Visit: Equatable, Sendable { public var from: Double; public var to: Double }

    /// Adlandırılmış yerin kimliği; adsızsa nil.
    public var place: String?
    public var name: String
    public var lat: Double
    public var lon: Double
    public var visits: [Visit]

    public var id: String { place ?? "\(name)|\(lat)|\(lon)" }
    public var last: Double { visits.last?.to ?? 0 }

    public func seconds(from: Double = -.infinity, to: Double = .infinity) -> Double {
        visits.reduce(0) { $0 + max(0, min($1.to, to) - max($1.from, from)) }
    }

    public func count(from: Double = -.infinity, to: Double = .infinity) -> Int { visits.count { $0.to > from && $0.from < to } }

    /// Duruşları yere göre toplar: adı olan yer kendi çevresiyle, olmayan
    /// 150 m içindeki öbür duruşlarla. Gece yarısında bölünen duruş tek ziyarettir.
    public static func collect(_ days: some Sequence<DaySummary>, places: [NamedPlace]) -> [PlaceVisits] {
        var out: [PlaceVisits] = [], byPlace: [String: Int] = [:]
        /// Adsız yerler: ~220 m'lik kareler, komşularına da bakılır.
        var grid: [Int64: [Int]] = [:]
        func cell(_ la: Double, _ lo: Double) -> (Int64, Int64) { (Int64((la / 0.002).rounded(.down)), Int64((lo / 0.002).rounded(.down))) }
        func key(_ a: Int64, _ b: Int64) -> Int64 { a * 1_000_000 + b }
        for s in days.flatMap(\.stays).sorted(by: { $0.from < $1.from }) {
            var at: Int?
            if let p = places.filter({ $0.contains(s.lat, s.lon) }).min(by: { TrackerCore.meters($0.lat, $0.lon, s.lat, s.lon) < TrackerCore.meters($1.lat, $1.lon, s.lat, s.lon) }) {
                at = byPlace[p.id]
                if at == nil {
                    at = out.count
                    byPlace[p.id] = at
                    out.append(PlaceVisits(place: p.id, name: p.name, lat: p.lat, lon: p.lon, visits: []))
                }
            } else {
                let c = cell(s.lat, s.lon)
                for a in -1...1 {
                    for b in -1...1 {
                        for i in grid[key(c.0 + Int64(a), c.1 + Int64(b))] ?? [] where at == nil && TrackerCore.meters(out[i].lat, out[i].lon, s.lat, s.lon) <= 150 { at = i }
                    }
                }
                if at == nil {
                    at = out.count
                    grid[key(c.0, c.1), default: []].append(out.count)
                    out.append(PlaceVisits(place: nil, name: s.district ?? "Duruş", lat: s.lat, lon: s.lon, visits: []))
                }
            }
            if let l = out[at!].visits.last, s.from - l.to < 120 { out[at!].visits[out[at!].visits.count - 1].to = max(l.to, s.to) }
            else { out[at!].visits.append(Visit(from: s.from, to: s.to)) }
        }
        return out
    }
}

/// Türkçe'ye duyarsız arama: "sisli" Şişli'yi, "ISTANBUL" İstanbul'u bulur.
public enum Finder {
    public static func fold(_ s: String) -> String {
        var o = ""
        for c in s.lowercased().unicodeScalars {
            switch c {
            case "ı", "î", "i": o += "i"
            case "ş": o += "s"
            case "ğ": o += "g"
            case "ü", "û": o += "u"
            case "ö": o += "o"
            case "ç": o += "c"
            case "â": o += "a"
            case "\u{307}": break
            default: o.unicodeScalars.append(c)
            }
        }
        return o
    }

    /// Bütün sözcükler (sırasız) geçmeli.
    public static func matches(_ query: String, _ text: String) -> Bool {
        let t = fold(text), q = fold(query).split(whereSeparator: \.isWhitespace)
        return !q.isEmpty && q.allSatisfy { t.contains($0) }
    }
}
