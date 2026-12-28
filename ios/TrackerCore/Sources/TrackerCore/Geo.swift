import Foundation

/// Bölge sınırları; masaüstünün `tr-ilceler.geojson` ("İlçe, İl") ya da
/// `tr-iller.geojson` (il), `ulkeler.geojson` (ülke kodu) dosyasını okur.
public struct Districts: Sendable {
    public struct District: Sendable {
        /// "İlçe, İl" (masaüstündeki bölge anahtarı) ya da ülke kodu.
        public let key: String
        let box: (w: Double, s: Double, e: Double, n: Double)
        /// Çokgen → halka → (boylam, enlem).
        public let polys: [[[(Double, Double)]]]
    }

    public let all: [District]

    private struct File: Decodable {
        struct Feature: Decodable {
            struct Props: Decodable { let name: String?; let il: String?; let cc: String? }
            struct Geometry: Decodable { let coordinates: [[[Point]]] }
            let properties: Props
            let geometry: Geometry
        }
        let features: [Feature]
    }

    /// Boylam, enlem. Eksik sayı uygulamayı kapatmaz, dosya okunamamış sayılır;
    /// her nokta için ayrı dizi de kurulmaz.
    private struct Point: Decodable {
        let x, y: Double
        init(from d: Decoder) throws {
            var c = try d.unkeyedContainer()
            x = try c.decode(Double.self)
            y = try c.decode(Double.self)
        }
    }

    public init(geojson: Data) throws {
        all = try JSONDecoder().decode(File.self, from: geojson).features.map { f in
            var b = (w: Double.infinity, s: Double.infinity, e: -Double.infinity, n: -Double.infinity)
            let polys = f.geometry.coordinates.map { $0.filter { !$0.isEmpty }.map { $0.map { ($0.x, $0.y) } } }.filter { !$0.isEmpty }
            for p in polys { for (x, y) in p.first ?? [] { b = (min(b.w, x), min(b.s, y), max(b.e, x), max(b.n, y)) } }
            return District(key: f.properties.cc ?? [f.properties.name, f.properties.il].compactMap { $0 }.joined(separator: ", "), box: b, polys: polys)
        }
    }

    private init(_ list: [District]) { all = list }

    /// Yalnızca seçilen bölgeler.
    public func only(_ keep: (String) -> Bool) -> Districts { Districts(all.filter { keep($0.key) }) }

    public func name(lat: Double, lon: Double) -> String? { index(lat: lat, lon: lon).map { all[$0].key } }

    func index(lat: Double, lon: Double) -> Int? { all.indices.first { contains($0, lat: lat, lon: lon) } }

    func contains(_ i: Int, lat: Double, lon: Double) -> Bool {
        let d = all[i]
        return lon >= d.box.w && lon <= d.box.e && lat >= d.box.s && lat <= d.box.n && d.polys.contains { rings in
            Self.inside(lon, lat, rings[0]) && !rings.dropFirst().contains { Self.inside(lon, lat, $0) }
        }
    }

    /// Hepsini içine alan kutu.
    public var bounds: (s: Double, w: Double, n: Double, e: Double) {
        all.reduce((s: 999.0, w: 999.0, n: -999.0, e: -999.0)) { (min($0.s, $1.box.s), min($0.w, $1.box.w), max($0.n, $1.box.n), max($0.e, $1.box.e)) }
    }

    /// İzin bu bölgelerin çevresinden geçen bir noktası var mı (kaba, hızlı).
    public func near(_ line: [Double]) -> Bool {
        let b = bounds
        for i in stride(from: 0, to: line.count - 1, by: 2) where line[i] >= b.s && line[i] <= b.n && line[i + 1] >= b.w && line[i + 1] <= b.e { return true }
        return false
    }

    /// Ad vermek için: sadeleştirilmiş sınırın azıcık dışında (kıyıda, iskelede)
    /// kalan nokta 1 km içindeki ilçeye verilir. Gezildi sayımında kullanılmaz.
    public func nearestName(lat: Double, lon: Double) -> String? {
        if let n = name(lat: lat, lon: lon) { return n }
        let k = 111_195.0, c = cos(lat * .pi / 180)
        for r in [250.0, 500, 1000] {
            for i in 0..<12 {
                let a = Double(i) * .pi / 6
                if let n = name(lat: lat + r * sin(a) / k, lon: lon + r * cos(a) / k / c) { return n }
            }
        }
        return nil
    }

    private static func inside(_ x: Double, _ y: Double, _ ring: [(Double, Double)]) -> Bool {
        var hit = false, j = ring.count - 1
        for i in ring.indices {
            let (xi, yi) = ring[i], (xj, yj) = ring[j]
            if (yi > y) != (yj > y), x < (xj - xi) * (y - yi) / (yj - yi) + xi { hit.toggle() }
            j = i
        }
        return hit
    }
}

/// İlk kez girilen ilçeyi bildirir. Sınır boyunca gidip gelen iz yanıltmasın
/// diye ilçe, birbirinden en az 400 m uzakta iki ölçümle doğrulanır.
public struct DistrictWatcher: Sendable {
    public private(set) var visited: Set<String>
    private var last: (lat: Double, lon: Double)?
    private var candidate: String?

    public init(visited: Set<String>) { self.visited = visited }

    public mutating func add(_ more: some Sequence<String>) { visited.formUnion(more) }

    public mutating func visit(lat: Double, lon: Double, in districts: Districts) -> String? {
        if let l = last, meters(l.lat, l.lon, lat, lon) < RegionTally.step { return nil }
        last = (lat, lon)
        guard let name = districts.name(lat: lat, lon: lon), !visited.contains(name) else { candidate = nil; return nil }
        guard candidate == name else { candidate = name; return nil }
        candidate = nil
        visited.insert(name)
        return name
    }
}

public struct Airport: Equatable, Sendable {
    public let iata: String
    public let city: String
    public let country: String
    public let lat: Double
    public let lon: Double
}

public struct Airports: Sendable {
    public let all: [Airport]

    /// Satır: IATA, şehir, ülke, enlem, boylam (sekmeyle).
    public init(tsv: String) {
        all = tsv.split(separator: "\n").compactMap { l in
            let c = l.split(separator: "\t", omittingEmptySubsequences: false)
            guard !l.hasPrefix("#"), c.count == 5, let la = Double(c[3]), let lo = Double(c[4]) else { return nil }
            return Airport(iata: String(c[0]), city: String(c[1]), country: String(c[2]), lat: la, lon: lo)
        }
    }

    public func nearest(lat: Double, lon: Double, within: Double = 10_000) -> Airport? {
        let near = all.lazy.filter { abs($0.lat - lat) < 0.2 }.map { ($0, meters($0.lat, $0.lon, lat, lon)) }.filter { $0.1 <= within }
        return near.min { $0.1 < $1.1 }?.0
    }
}
