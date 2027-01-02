import Foundation

/// Keşif haritası: dünya ~460 m'lik karelere bölünür, içinden geçilen kare
/// gezilmiştir. Uçuşlar sayılmaz. Uzaktan bakmak için büyük kareler hazırdır.
public struct Explored: Sendable {
    /// En küçük kare 2^12 harita birimidir (41° enlemde ~460 m).
    static let base = 12
    struct Level: Sendable { let shift: Int; var cells: Set<UInt32> }
    let levels: [Level]
    public var count: Int { levels[0].cells.count }

    /// Kare iki 16 bitlik sayıdır: x, y.
    private static func pack(_ x: Int, _ y: Int) -> UInt32 { UInt32(truncatingIfNeeded: min(65_535, max(0, x)) << 16 | min(65_535, max(0, y))) }

    /// - Parameters:
    ///   - lines: yerdeki izler: parça → [enlem, boylam, enlem, boylam…]
    ///   - points: tek tek yerler (fotoğraflar)
    public init(lines: some Sequence<[Double]>, points: [(lat: Double, lon: Double)] = []) {
        var cells = Set<UInt32>(), last = UInt32.max
        let side = Double(1 << Self.base)
        func add(_ x: Double, _ y: Double) {
            let c = Self.pack(Int(x / side), Int(y / side))
            if c != last { last = c; cells.insert(c) }
        }
        for l in lines where l.count >= 2 {
            var a = TrackIndex.project(lat: l[0], lon: l[1]), la = l[0], lo = l[1]
            add(Double(a.x), Double(a.y))
            for i in stride(from: 2, to: l.count - 1, by: 2) {
                let b = TrackIndex.project(lat: l[i], lon: l[i + 1]), dx = Double(b.x) - Double(a.x), dy = Double(b.y) - Double(a.y)
                let n = Int(max(abs(dx), abs(dy)) / (side / 2)) + 1
                // Uzun düz parça uçuştur: altı gezilmiş sayılmaz.
                let from = n > 20 && meters(la, lo, l[i], l[i + 1]) > Spot.hop ? n : 1
                for k in from...n { let t = Double(k) / Double(n); add(Double(a.x) + dx * t, Double(a.y) + dy * t) }
                a = b; la = l[i]; lo = l[i + 1]
            }
        }
        for p in points { let q = TrackIndex.project(lat: p.lat, lon: p.lon); add(Double(q.x), Double(q.y)) }
        var out = [Level(shift: Self.base, cells: cells)]
        while let l = out.last, l.shift < 24 {
            out.append(Level(shift: l.shift + 2, cells: Set(l.cells.map { ($0 >> 18) << 16 | ($0 & 0xffff) >> 2 })))
        }
        levels = out
    }

    /// Bir harita karesindeki gezilmiş yerler (sol üst köşeleri) ve kare boyu.
    /// - Parameter least: karenin en az boyu (harita birimi); uzaktan bakınca büyür
    public func cells(x: Double, y: Double, width: Double, height: Double, least: Double) -> (side: Double, at: [(x: Double, y: Double)]) {
        let l = levels.first { Double(1 << $0.shift) >= least } ?? levels[levels.count - 1], side = Double(1 << l.shift), top = 268_435_456 >> l.shift
        // Yuvarlak kenarlar komşu kareye taşar.
        let x0 = max(0, Int(x / side) - 1), x1 = min(top - 1, Int((x + width) / side) + 1), y0 = max(0, Int(y / side) - 1), y1 = min(top - 1, Int((y + height) / side) + 1)
        guard x0 <= x1, y0 <= y1, !l.cells.isEmpty else { return (side, []) }
        var out: [(x: Double, y: Double)] = []
        for i in x0...x1 { for j in y0...y1 where l.cells.contains(UInt32(i << 16 | j)) { out.append((Double(i) * side, Double(j) * side)) } }
        return (side, out)
    }

    /// Bir bölgenin gezilen payı.
    public struct Share: Identifiable, Codable, Equatable, Sendable {
        public var name: String
        public var seen: Int
        public var total: Int
        /// km²
        public var area: Double
        public var id: String { name }
        public var part: Double { min(1, Double(seen) / Double(max(1, total))) }
        /// Bölgenin tamamı, km²
        public var whole: Double { part > 0 ? area / part : 0 }
    }

    /// Gezilen ilçelerin payları, büyükten küçüğe.
    public func shares(_ d: Districts) -> [Share] {
        var seen = [Int](repeating: 0, count: d.all.count), area = seen.map { _ in 0.0 }, last = -1
        let side = Double(1 << Self.base)
        // Sıralı kareler yan yanadır: önce bir öncekinin ilçesine bakılır.
        for c in levels[0].cells.sorted() {
            let p = Self.place((Double(c >> 16) + 0.5) * side, (Double(c & 0xffff) + 0.5) * side)
            if last < 0 || !d.contains(last, lat: p.lat, lon: p.lon) { last = d.index(lat: p.lat, lon: p.lon) ?? -1 }
            guard last >= 0 else { continue }
            seen[last] += 1
            let m = 0.6115 * cos(p.lat * .pi / 180)
            area[last] += m * m
        }
        return seen.indices.filter { seen[$0] > 0 }.map { i in
            Share(name: d.all[i].key, seen: seen[i], total: max(seen[i], Int(Self.size(d.all[i]) / side / side)), area: area[i])
        }.sorted { ($1.part, $0.name) < ($0.part, $1.name) }
    }

    /// İlçe paylarından iller; gidilmeyen ilçeler de ilin alanındadır.
    public static func provinces(_ s: [Share], _ d: Districts) -> [Share] {
        func il(_ k: String) -> String { k.components(separatedBy: ", ").last ?? k }
        let side = Double(1 << base), mine = Dictionary(s.map { ($0.name, $0) }, uniquingKeysWith: { a, _ in a }), wanted = Set(s.map { il($0.name) })
        var out: [String: Share] = [:]
        for x in d.all where wanted.contains(il(x.key)) {
            var o = out[il(x.key)] ?? Share(name: il(x.key), seen: 0, total: 0, area: 0)
            if let m = mine[x.key] { o.seen += m.seen; o.total += m.total; o.area += m.area } else { o.total += Int(size(x) / side / side) }
            out[o.name] = o
        }
        return out.values.sorted { ($1.part, $0.name) < ($0.part, $1.name) }
    }

    static func place(_ x: Double, _ y: Double) -> (lat: Double, lon: Double) {
        let n = Double.pi * (1 - 2 * y / TrackIndex.world)
        return (atan(sinh(n)) * 180 / .pi, x / TrackIndex.world * 360 - 180)
    }

    /// Bölgenin alanı (harita birimi kare); delikler düşülür.
    private static func size(_ d: Districts.District) -> Double {
        var sum = 0.0
        for rings in d.polys {
            for (i, r) in rings.enumerated() { sum += i == 0 ? size(r) : -size(r) }
        }
        return max(0, sum)
    }

    private static func size(_ ring: [(Double, Double)]) -> Double {
        let p = ring.map { TrackIndex.project(lat: $0.1, lon: $0.0) }
        guard let o = p.first, var a = p.last else { return 0 }
        var twice = 0.0
        for b in p {
            let ax = Double(a.x - o.x), ay = Double(a.y - o.y), bx = Double(b.x - o.x), by = Double(b.y - o.y)
            twice += ax * by - bx * ay
            a = b
        }
        return abs(twice) / 2
    }
}
