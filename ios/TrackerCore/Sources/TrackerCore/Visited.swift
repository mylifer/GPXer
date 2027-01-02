import Foundation

/// "Buraya gidildi" demenin tek kuralı. Tek bir hatalı ölçüm, sınıra değip geçen
/// yol ve uçakla üstünden geçilen yer gidilmiş sayılmaz: bölgede en az 400 m
/// arayla iki ölçüm ya da beş dakikalık bir duruş gerekir.
struct RegionTally {
    static let step = 400.0, stay = 300.0

    private let regions: Districts
    private var sure = Set<Int>(), touched = Set<Int>()
    private var sample: (lat: Double, lon: Double, t: Double?)?
    private var before: (lat: Double, lon: Double, t: Double?)?
    private var candidate: Int?

    init(_ r: Districts) { regions = r }

    mutating func add(_ lat: Double, _ lon: Double, _ t: Double?) {
        func seconds(_ o: Double?) -> Double { t.flatMap { x in o.map { x - $0 } } ?? 0 }
        let stayed = before.map { seconds($0.t) >= Self.stay && meters($0.lat, $0.lon, lat, lon) < 200 } ?? false
        before = (lat, lon, t)
        if let s = sample, !stayed, seconds(s.t) < Self.stay, meters(s.lat, s.lon, lat, lon) < Self.step { return }
        sample = (lat, lon, t)
        // Peş peşe ölçümler çoğunlukla aynı ilçededir.
        guard let i = candidate.flatMap({ regions.contains($0, lat: lat, lon: lon) ? $0 : nil }) ?? regions.index(lat: lat, lon: lon) else { candidate = nil; return }
        touched.insert(i)
        if stayed || candidate == i { sure.insert(i) }
        candidate = i
    }

    /// Hiçbiri kesinleşmediyse (birkaç yüz metrelik kayıt) ve tek yer varsa orasıdır.
    var names: Set<String> { Set((sure.isEmpty && touched.count == 1 ? touched : sure).map { regions.all[$0].key }) }
}

public enum Visited {
    /// Yerdeki izlerin ve duruşların geçtiği ülkeler. Ülke sınırları kabadır:
    /// Türkiye'nin bir ilçesinde ya da 1 km yakınında olan nokta Türkiye'dedir.
    /// - Parameter lines: uçuşsuz izler: parça → [enlem, boylam, enlem, boylam…]
    public static func countries(_ c: Districts, turkey: Districts, lines: some Sequence<[Double]>, stays: [DaySummary.Stay] = []) -> Set<String> {
        var out = Set<String>(), touched = Set<String>(), last: Int?
        let b = turkey.bounds
        /// Türkiye'den uzakta binlerce ilçeye tek tek bakılmaz.
        func near(_ la: Double, _ lo: Double) -> Bool { la > b.s - 0.02 && la < b.n + 0.02 && lo > b.w - 0.02 && lo < b.e + 0.02 && turkey.nearestName(lat: la, lon: lo) != nil }
        func code(_ la: Double, _ lo: Double) -> String? {
            last = last.flatMap { c.contains($0, lat: la, lon: lo) ? $0 : nil } ?? c.index(lat: la, lon: lo)
            guard let i = last else { return nil }
            return c.all[i].key != "TR" && near(la, lo) ? "TR" : c.all[i].key
        }
        var candidate: String?
        for l in lines {
            var at: (Double, Double)?
            for i in stride(from: 0, to: l.count - 1, by: 2) {
                // Türkiye'de seyrek bakılır; yurt dışında görünen yer hemen ardından doğrulanır.
                let far = candidate == nil || candidate == "TR" || out.contains(candidate!) ? 2000 : RegionTally.step
                if let a = at, i + 3 < l.count, meters(a.0, a.1, l[i], l[i + 1]) < far { continue }
                if let a = at, meters(a.0, a.1, l[i], l[i + 1]) < RegionTally.step { continue }
                at = (l[i], l[i + 1])
                let n = code(l[i], l[i + 1])
                if let n { touched.insert(n); if n == candidate { out.insert(n) } }
                candidate = n
            }
        }
        for s in stays where s.to - s.from >= RegionTally.stay { if let n = code(s.lat, s.lon) { out.insert(n) } }
        return out.isEmpty && touched.count == 1 ? touched : out
    }
}

extension ArchiveRecord {
    /// Bu kayıt bir yere gidildiğini kanıtlar mı. Saati olmayan dosya önceden
    /// çizilmiş bir rota olabilir; saati gelecekte olan da gidilmiş değildir.
    public var proves: Bool { start.map { $0 < Date().timeIntervalSince1970 + 86_400 } ?? false }
}

extension [Segment] {
    /// Uydu yanıltılınca telefon bir süre başka ülkede görünebilir. Uçağın bile
    /// yetişemeyeceği hızla gidip dönülen parçalar atılır.
    public func sane() -> [Segment] {
        let full = indices.filter { !self[$0].points.isEmpty }
        guard full.count > 1 else { return self }
        let bad = Clean.strays(full.map { k in Clean.Span(self[k].points.map { Clean.Point(lat: $0.lat, lon: $0.lon, t: $0.t) }) })
        guard !bad.isEmpty else { return self }
        var out: [Segment] = [], cut = false
        for (n, k) in full.enumerated() {
            if bad.contains(n) { cut = true; continue }
            var s = self[k]
            if cut { s.gap = out.isEmpty ? nil : .signal; cut = false }
            out.append(s)
        }
        return out
    }

    /// Uçuş parçaları ayrılmış sade çizgiler; `air`: hangilerinin uçuş olduğu.
    public func simpleLines(flights: [(from: Double, to: Double)]) -> (lines: [[Double]], air: [Int]) {
        var lines: [[Double]] = [], air: [Int] = []
        func put(_ p: ArraySlice<TrackPoint>, _ flying: Bool) {
            guard let l = [Segment(gap: nil, points: Array<TrackPoint>(p))].simpleLines().first else { return }
            if flying { air.append(lines.count) }
            lines.append(l)
        }
        for s in self {
            var a = 0
            guard !flights.isEmpty, s.points.count > 1 else { put(s.points[...], false); continue }
            func flying(_ i: Int) -> Bool { flights.contains { s.points[i].t >= $0.from && s.points[i + 1].t <= $0.to } }
            for i in 1..<s.points.count where i == s.points.count - 1 || flying(i) != flying(a) {
                put(s.points[a...i], flying(a))
                a = i
            }
        }
        return (lines, air)
    }
}
