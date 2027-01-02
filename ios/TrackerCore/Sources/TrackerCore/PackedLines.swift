import Foundation

/// Çizgilerin sıkı hâli, hem dosyada hem bellekte: noktalar 0,00001 derecelik (~1 m)
/// tam sayıların farkları olarak durur. Ondalık sayı dizisi olarak nokta 16 bayttı,
/// böyle yaklaşık 4; binlerce kayıt belleği yüzlerce megabayt dolduruyordu.
/// Parçalar okunurken tek tek açılır. Dosyanın eski biçimi de okunur.
public struct PackedLines: Codable, Equatable, Sendable, Sequence, ExpressibleByArrayLiteral {
    fileprivate enum Store: Sendable { case packed([UInt8]), open([[Double]]) }

    private let store: Store
    /// Parça sayısı.
    public let count: Int
    /// Bütün parçalardaki sayı (nokta sayısının iki katı).
    public let values: Int
    private let hash: Int
    public var isEmpty: Bool { count == 0 }
    /// Bellekte tuttuğu yer (bayt).
    public var bytes: Int { if case .packed(let b) = store { b.count } else { values * 8 } }
    /// Çizgi değişince değişen sayı; açılıştan açılışa aynı kalmaz, saklanmaz.
    public var mark: Int { if case .open(let p) = store { p.hashValue } else { hash } }

    /// Bütün parçalar açılmış: parça → [enlem, boylam, enlem, boylam…].
    public var parts: [[Double]] { if case .open(let p) = store { p } else { Array(self) } }

    public init(_ p: [[Double]]) {
        if let b = Self.pack(p) { store = .packed(b); hash = Self.hash(b) } else { store = .open(p); hash = 0 }
        count = p.count
        values = p.reduce(0) { $0 + $1.count }
    }

    public init(arrayLiteral p: [Double]...) { self.init(p) }

    /// Kısa süre kullanılacak çizgiler: olduğu gibi durur.
    init(open p: [[Double]]) {
        store = .open(p)
        hash = 0
        count = p.count
        values = p.reduce(0) { $0 + $1.count }
    }

    init?(bytes b: [UInt8]) {
        guard let (parts, values) = Self.measure(b) else { return nil }
        store = .packed(b)
        hash = Self.hash(b)
        count = parts
        self.values = values
    }

    public init(from decoder: Decoder) throws {
        let c = try decoder.singleValueContainer()
        guard let d = try? c.decode(Data.self) else { self.init(try c.decode([[Double]].self)); return }
        guard let p = Self(bytes: [UInt8](d)) else { throw DecodingError.dataCorruptedError(in: c, debugDescription: "çizgi bozuk") }
        self = p
    }

    public func encode(to encoder: Encoder) throws {
        var c = encoder.singleValueContainer()
        switch store {
        case .packed(let b): try c.encode(Data(b))
        case .open(let p): if let b = Self.pack(p) { try c.encode(Data(b)) } else { try c.encode(p) }
        }
    }

    public static func == (a: Self, b: Self) -> Bool {
        guard a.count == b.count, a.values == b.values else { return false }
        if case .packed(let x) = a.store, case .packed(let y) = b.store { return a.hash == b.hash && x == y }
        return a.parts == b.parts
    }

    private static func hash(_ b: [UInt8]) -> Int {
        var h = Hasher()
        b.withUnsafeBytes { h.combine(bytes: $0) }
        return h.finalize()
    }

    // MARK: Okuma

    /// Parçaları sırayla açar.
    public struct Iterator: IteratorProtocol {
        private let store: Store
        private var at = 0, index = 0, count: Int
        private var last: (Int64, Int64) = (0, 0)

        fileprivate init(_ s: Store, _ n: Int) {
            store = s
            count = n
            if case .packed(let b) = s { _ = b.withUnsafeBufferPointer { PackedLines.take($0, &at) } }
        }

        public mutating func next() -> [Double]? {
            guard index < count else { return nil }
            index += 1
            switch store {
            case .open(let p): return p[index - 1]
            case .packed(let b):
                return b.withUnsafeBufferPointer { b in
                    guard let m = PackedLines.take(b, &at) else { return nil }
                    return [Double](unsafeUninitializedCapacity: Int(m)) { out, n in
                        while n < Int(m), let z = PackedLines.take(b, &at) {
                            let v = last.0 &+ (Int64(z >> 1) ^ -Int64(z & 1))
                            (out.baseAddress! + n).initialize(to: Double(v) / 1e5)
                            last = (last.1, v)
                            n += 1
                        }
                    }
                }
            }
        }
    }

    public func makeIterator() -> Iterator { Iterator(store, count) }
    public var underestimatedCount: Int { count }

    private static func take(_ b: UnsafeBufferPointer<UInt8>, _ at: inout Int) -> UInt64? {
        var v: UInt64 = 0, shift: UInt64 = 0
        while at < b.count, shift < 64 {
            let x = b[at]
            at += 1
            v |= UInt64(x & 127) << shift
            if x < 128 { return v }
            shift += 7
        }
        return nil
    }

    /// Parça ve sayı adedi; veri bozuksa nil. Sonradan okurken denetlenmez.
    private static func measure(_ bytes: [UInt8]) -> (parts: Int, values: Int)? {
        bytes.withUnsafeBufferPointer { b in
            var at = 0, values = 0
            // Her sayı en az bir bayttır: bozuk dosya dev bir dizi açtırmaz.
            guard let n = take(b, &at), n <= UInt64(b.count) else { return nil }
            for _ in 0..<n {
                guard let m = take(b, &at), m <= UInt64(b.count - at) else { return nil }
                for _ in 0..<m { guard take(b, &at) != nil else { return nil } }
                values += Int(m)
            }
            return at == b.count ? (Int(n), values) : nil
        }
    }

    // MARK: Yazma

    /// Sayılar 5 basamağa yuvarlanmış değilse nil: hiçbir nokta kaymasın.
    static func pack(_ parts: [[Double]]) -> [UInt8]? {
        var out: [UInt8] = []
        out.reserveCapacity(parts.reduce(8) { $0 + $1.count * 2 + 2 })
        func put(_ v: UInt64) {
            var v = v
            while v > 127 { out.append(UInt8(v & 127) | 128); v >>= 7 }
            out.append(UInt8(v))
        }
        put(UInt64(parts.count))
        var last: (Int64, Int64) = (0, 0)
        for p in parts {
            put(UInt64(p.count))
            for v in p {
                guard abs(v) <= 1000 else { return nil }
                let n = Int64((v * 1e5).rounded())
                guard Double(n) / 1e5 == v else { return nil }
                let d = n - last.0
                put(UInt64(bitPattern: (d << 1) ^ (d >> 63)))
                last = (last.1, n)
            }
        }
        // Dizi büyürken iki katı yer ayırır: uzun süre duracak olan tam boyunda saklanır.
        return out.capacity > out.count + out.count / 8 + 64 ? out.withUnsafeBufferPointer { Array($0) } : out
    }
}

/// Haritaya ve çizimlere verilen izler. Kayıtlar sıkı hâliyle durur, her parça
/// yalnızca okunurken açılır: binlerce kaydın bir de açık kopyası tutulmaz.
public struct Tracks: Sequence, Sendable, ExpressibleByArrayLiteral {
    private var pieces: [PackedLines] = []
    /// Parça sayısı.
    public private(set) var count = 0
    /// Bütün parçalardaki sayı (nokta sayısının iki katı).
    public private(set) var values = 0
    public var isEmpty: Bool { count == 0 }

    public init() {}
    public init(_ p: PackedLines) { self += p }
    public init(_ p: [[Double]]) { self += p }
    public init(arrayLiteral p: [Double]...) { self += p }
    public init(_ list: some Sequence<ArchiveRecord>) { for r in list { self += r.packed } }

    public static func += (a: inout Tracks, b: PackedLines) {
        guard !b.isEmpty else { return }
        a.pieces.append(b)
        a.count += b.count
        a.values += b.values
    }

    public static func += (a: inout Tracks, b: Tracks) {
        a.pieces += b.pieces
        a.count += b.count
        a.values += b.values
    }

    /// Sıkıştırılmadan eklenir: telefonun günleri gibi az ve kısa süreli izler için.
    public static func += (a: inout Tracks, b: [[Double]]) { a += PackedLines(open: b) }

    /// Yalnızca istenen parçalar, yine sıkı.
    public func only(_ keep: ([Double]) -> Bool) -> Tracks {
        var out = Tracks()
        for p in pieces {
            let some = p.filter(keep)
            if some.count == p.count { out += p } else if !some.isEmpty { out += PackedLines(some) }
        }
        return out
    }

    public func makeIterator() -> FlattenSequence<[PackedLines]>.Iterator { pieces.joined().makeIterator() }
    public var underestimatedCount: Int { count }
}

extension ArchiveRecord {
    public init(id: String, name: String, start: Double?, end: Double?, distance: Double, lines: [[Double]], districts: [String], days: [String: Double]? = nil, air: Double? = nil, rule: Int? = nil) {
        self.init(id: id, name: name, start: start, end: end, distance: distance, packed: PackedLines(lines), districts: districts, days: days, air: air, rule: rule)
    }

    private enum Key: String, CodingKey { case id, name, start, end, distance, lines, districts, days, air, rule }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: Key.self)
        self.init(id: try c.decode(String.self, forKey: .id), name: try c.decode(String.self, forKey: .name),
                  start: try c.decodeIfPresent(Double.self, forKey: .start), end: try c.decodeIfPresent(Double.self, forKey: .end),
                  distance: try c.decode(Double.self, forKey: .distance), packed: try c.decode(PackedLines.self, forKey: .lines),
                  districts: try c.decode([String].self, forKey: .districts), days: try c.decodeIfPresent([String: Double].self, forKey: .days),
                  air: try c.decodeIfPresent(Double.self, forKey: .air), rule: try c.decodeIfPresent(Int.self, forKey: .rule))
    }

    public func encode(to encoder: Encoder) throws {
        var c = encoder.container(keyedBy: Key.self)
        try c.encode(id, forKey: .id)
        try c.encode(name, forKey: .name)
        try c.encodeIfPresent(start, forKey: .start)
        try c.encodeIfPresent(end, forKey: .end)
        try c.encode(distance, forKey: .distance)
        try c.encode(packed, forKey: .lines)
        try c.encode(districts, forKey: .districts)
        try c.encodeIfPresent(days, forKey: .days)
        try c.encodeIfPresent(air, forKey: .air)
        try c.encodeIfPresent(rule, forKey: .rule)
    }
}
