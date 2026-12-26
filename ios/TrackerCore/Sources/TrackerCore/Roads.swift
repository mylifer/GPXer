import Foundation

/// Bir şehirden ötekine yapılan tek yolculuk.
public struct RoadTrip: Identifiable, Equatable, Sendable {
    /// İl adı ya da yurt dışında ülke kodu.
    public var from: String
    public var to: String
    public var depart: Double
    public var arrive: Double
    public var meters: Double
    public var origins: [Origin]
    public var day: String
    /// Kalkılan ve varılan yer: [enlem, boylam, enlem, boylam].
    public var ends: [Double]
    public var id: Double { depart }
    public var seconds: Double { arrive - depart }
}

/// İki şehir arasındaki bütün yolculuklar; gidiş ve dönüş birlikte.
public struct Road: Identifiable, Equatable, Sendable {
    /// İlk gidişin yönü.
    public var a: String
    public var b: String
    /// Yeniden eskiye.
    public var trips: [RoadTrip]
    public var id: String { Self.key(a, b) }
    public var first: RoadTrip { trips[trips.count - 1] }
    public var fastest: RoadTrip { trips.min { ($0.seconds, $0.depart) < ($1.seconds, $1.depart) }! }
    /// `a`'dan `b`'ye olanlar.
    public var there: Int { trips.count { $0.from == a } }

    static func key(_ a: String, _ b: String) -> String { a < b ? "\(a)|\(b)" : "\(b)|\(a)" }

    /// Bir şehirde toplam bu kadar (sn) durulduysa oraya gidilmiştir; daha azı moladır.
    static let rest = 7200.0
    /// Kalkış ve varış bu kadar (sn) süren duruştan sayılır: şehir çıkışındaki
    /// yakıt molası yolu kısaltmasın.
    static let halt = 2700.0
    /// Bundan kısası şehirler arası sayılmaz (m).
    static let least = 20_000.0

    private struct Node {
        var place: String?
        var at: (lat: Double, lon: Double)?
        var from: Double, to: Double
        /// Öncekinden buraya yol (m).
        var run = 0.0
        /// Öncekiyle arası bilinmiyor ya da uçuş.
        var cut = false
        /// Süresi bilinmeyen ama kesin duruş (kaydın iki ucu).
        var solid = false
        var origin: Origin
        var time: Double { to - from }
        var real: Bool { solid || time >= Road.halt }
    }

    private struct Part { var nodes: [Node]; var air = false }

    /// Dosyası okunmadan yolculukları bilinemeyen kayıt: uzun sürmüş ve birden
    /// çok ile (ya da yurt dışına) değmiş. Ötekilerin iki ucu yeter.
    public static func needsFile(_ r: ArchiveRecord) -> Bool {
        guard let a = r.start, let b = r.end, b - a >= rest, r.total >= least else { return false }
        return r.air != nil || r.districts.isEmpty || r.distance > 150_000 || Set(r.districts.compactMap { $0.components(separatedBy: ", ").last }).count > 1
    }

    /// Bütün yollar, çok gidilenden aza.
    /// - Parameters:
    ///   - traces: kayıt → dosyasından okunan özet
    ///   - place: noktanın ili ya da ülkesi
    ///   - now: son durulan yerde ne zamandan beri olunduğu bundan bilinir
    public static func list(days: [DaySummary], records: [ArchiveRecord], traces: [String: Trace] = [:], now: Double = Date().timeIntervalSince1970, timeZone: TimeZone = .current, place: (Double, Double) -> String?) -> [Road] {
        var memo: [Int64: String?] = [:]
        // Aynı yerin (~200 m) adı bir kez aranır.
        func named(_ la: Double, _ lo: Double) -> String? {
            let k = Int64((la * 500).rounded()) * 1_000_000 + Int64((lo * 500).rounded())
            if let n = memo[k] { return n }
            let n = place(la, lo)
            memo[k] = .some(n)
            return n
        }
        var parts = days.flatMap { phone($0, named) }
        for r in records {
            let o = Origin.record(r.id)
            for p in (traces[r.id] ?? Trace(r))?.pieces ?? [] where p.stops.count > 0 {
                parts.append(Part(nodes: p.stops.map { Node(place: named($0.lat, $0.lon), at: ($0.lat, $0.lon), from: $0.from, to: $0.to, run: $0.run, origin: o) }, air: p.air))
            }
        }
        var cal = Calendar(identifier: .gregorian), pairs: [String: [RoadTrip]] = [:]
        cal.timeZone = timeZone
        for t in trips(chain(parts, now)) {
            var t = t
            t.day = DayIndex.name(Date(timeIntervalSince1970: t.depart), cal)
            pairs[key(t.from, t.to), default: []].append(t)
        }
        return pairs.values.map { l in
            let l = l.sorted { $0.depart > $1.depart }
            return Road(a: l[l.count - 1].from, b: l[l.count - 1].to, trips: l)
        }.sorted { ($1.trips.count, $0.id) < ($0.trips.count, $1.id) }
    }

    /// Telefonun günü: duruşlar ve aralarındaki yol; uçuş zinciri keser.
    private static func phone(_ d: DaySummary, _ named: (Double, Double) -> String?) -> [Part] {
        var out: [Part] = [], nodes: [Node] = [], run = 0.0
        let items = d.stays.map { (from: $0.from, stay: Optional($0), trip: DaySummary.Trip?.none) } + d.trips.map { (from: $0.from, stay: nil, trip: Optional($0)) }
        func edge(_ t: Double) { nodes.append(Node(from: t, to: t, run: run, origin: .phone)); run = 0 }
        for i in items.sorted(by: { ($0.from, $0.stay == nil ? 1 : 0) < ($1.from, $1.stay == nil ? 1 : 0) }) {
            if let s = i.stay {
                nodes.append(Node(place: s.district?.components(separatedBy: ", ").last ?? named(s.lat, s.lon), at: (s.lat, s.lon), from: s.from, to: s.to, run: run, origin: .phone))
                run = 0
            } else if let t = i.trip {
                if nodes.isEmpty { edge(t.from) }
                if t.mode == .flight {
                    if run > 0 { edge(t.from) }
                    out.append(Part(nodes: nodes))
                    out.append(Part(nodes: [Node(from: t.from, to: t.to, origin: .phone)], air: true))
                    nodes = [Node(from: t.to, to: t.to, origin: .phone)]
                } else { run += t.meters }
            }
        }
        if run > 0, let t = d.trips.map(\.to).max() { edge(t) }
        if !nodes.isEmpty { out.append(Part(nodes: nodes)) }
        return out
    }

    /// Bütün kaynakların parçaları tek zaman çizgisinde.
    private static func chain(_ parts: [Part], _ now: Double) -> [Node] {
        var out: [Node] = [], cut = true
        func close() { if !out.isEmpty { out[out.count - 1].solid = true } }
        for p in parts.sorted(by: { ($0.nodes[0].from, $1.nodes.last!.to) < ($1.nodes[0].from, $0.nodes.last!.to) }) {
            var nodes = p.nodes
            // Aynı yolun ikinci kaydı (saat ve telefon) bir daha sayılmaz.
            if let end = out.last?.to, nodes[0].from < end - 60 {
                nodes.removeAll { $0.to <= end }
                guard !nodes.isEmpty, !p.air else { continue }
                nodes[0].from = max(nodes[0].from, end)
            }
            if p.air { cut = true; close(); continue }
            if let l = out.last, !cut {
                let gap = nodes[0].from - l.to, d = l.at.flatMap { a in nodes[0].at.map { meters(a.lat, a.lon, $0.lat, $0.lon) } }
                let same = l.place != nil && l.place == nodes[0].place
                if gap >= rest, !same { cut = true } else if let d, d > 20_000, d / max(1, gap) > 83 { cut = true } else {
                    // Kayıt yokken aynı yerde (uzun sürdüyse aynı şehirde) durulmuştur.
                    if same, let d, d < 1000 {
                        out.removeLast()
                        let to = nodes[0].to, solid = l.solid || nodes[0].solid
                        nodes[0] = l
                        nodes[0].to = to
                        nodes[0].solid = solid
                    } else if gap >= rest { nodes[0].from = l.to } else if let d, d > Trace.near { nodes[0].run += d }
                }
            }
            if cut { close(); nodes[0].cut = true; nodes[0].solid = true; cut = false }
            out += nodes
        }
        if let l = out.last, now - l.to >= rest { close() }
        return out
    }

    private static func trips(_ nodes: [Node]) -> [RoadTrip] {
        /// Bir şehirde peş peşe duruşlar.
        struct Stay { var place: String; var at: [Int]; var time: Double; var solid: Bool; var cut: Bool }
        var stays: [Stay] = [], cut = false
        for (i, n) in nodes.enumerated() {
            cut = cut || n.cut
            // Yolun ortasında kalan ad yoktur; kopukluk sonrakine geçer.
            guard let p = n.place else { continue }
            if !cut, let l = stays.last, l.place == p {
                stays[stays.count - 1].at.append(i)
                stays[stays.count - 1].time += n.time
                stays[stays.count - 1].solid = l.solid || n.solid
            } else { stays.append(Stay(place: p, at: [i], time: n.time, solid: n.solid, cut: cut)) }
            cut = false
        }
        // Yalnızca mola verilen şehirler çıkar; iki yanı aynı şehirse birleşir.
        var bases: [Stay] = [], broken = false
        for var s in stays {
            broken = broken || s.cut
            guard s.solid || s.time >= rest else { continue }
            s.cut = broken
            broken = false
            if !s.cut, let l = bases.last, l.place == s.place { bases[bases.count - 1].at += s.at } else { bases.append(s) }
        }
        return zip(bases, bases.dropFirst()).compactMap { x, y in
            guard !y.cut else { return nil }
            func longest(_ l: [Int]) -> Int { l.max { nodes[$0].time < nodes[$1].time }! }
            let i = x.at.last { nodes[$0].real } ?? longest(x.at), j = y.at.first { nodes[$0].real } ?? longest(y.at)
            let a = nodes[i], b = nodes[j], s = b.from - a.to
            var m = 0.0, origins: [Origin] = []
            for n in nodes[(i + 1)...j] {
                m += n.run
                if n.run > 0, !origins.contains(n.origin) { origins.append(n.origin) }
            }
            // Hızlı trenden hızlısı yanlış saatli kayıttır.
            guard m >= least, s > 0, m / s <= 75, !origins.isEmpty, let p = a.at, let q = b.at else { return nil }
            return RoadTrip(from: x.place, to: y.place, depart: a.to, arrive: b.from, meters: m, origins: origins, day: "", ends: [p.lat, p.lon, q.lat, q.lon])
        }
    }

    /// Bu yolculukların haritadaki izleri. Aylar süren dosyanın yalnızca bu
    /// yolun çevresindeki parçaları çizilir.
    public static func tracks(_ trips: [RoadTrip], phone: [String: [[Double]]], records: [ArchiveRecord], timeZone: TimeZone = .current) -> [[Double]] {
        var cal = Calendar(identifier: .gregorian)
        cal.timeZone = timeZone
        var out: [[Double]] = [], boxes: [String: (s: Double, w: Double, n: Double, e: Double)] = [:], days = Set<String>()
        for t in trips {
            let e = t.ends
            for o in t.origins {
                switch o {
                case .photo: break
                case .phone: days.formUnion([t.day, DayIndex.name(Date(timeIntervalSince1970: t.arrive), cal)])
                case .record(let id):
                    let b = boxes[id] ?? (90, 180, -90, -180)
                    boxes[id] = (min(b.s, e[0], e[2]), min(b.w, e[1], e[3]), max(b.n, e[0], e[2]), max(b.e, e[1], e[3]))
                }
            }
        }
        for d in days { out += phone[d] ?? [] }
        for r in records {
            guard let b = boxes[r.id] else { continue }
            out += r.ground.filter { l in
                stride(from: 0, to: l.count - 1, by: 2).contains { l[$0] > b.s - 0.3 && l[$0] < b.n + 0.3 && l[$0 + 1] > b.w - 0.3 && l[$0 + 1] < b.e + 0.3 }
            }
        }
        return out
    }
}
