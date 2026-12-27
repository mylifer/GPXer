import Foundation

/// Çizgilerin dosyadaki sıkı hâli: noktalar 0,00001 derecelik (~1 m) tam sayıların
/// farkları olarak yazılır. Binlerce kaydı ondalık yazı olarak okumak saniyeler
/// sürüyor, belleği de katlıyordu. Eski biçim de okunur.
public struct PackedLines: Codable, Equatable, Sendable {
    /// Parça → [enlem, boylam, enlem, boylam…].
    public var parts: [[Double]]

    public init(_ p: [[Double]]) { parts = p }

    public init(from decoder: Decoder) throws {
        let c = try decoder.singleValueContainer()
        guard let d = try? c.decode(Data.self) else { parts = try c.decode([[Double]].self); return }
        guard let p = Self.unpack(d) else { throw DecodingError.dataCorruptedError(in: c, debugDescription: "çizgi bozuk") }
        parts = p
    }

    public func encode(to encoder: Encoder) throws {
        var c = encoder.singleValueContainer()
        if let d = Self.pack(parts) { try c.encode(d) } else { try c.encode(parts) }
    }

    /// Sayılar 5 basamağa yuvarlanmış değilse nil: hiçbir nokta kaymasın.
    static func pack(_ parts: [[Double]]) -> Data? {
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
        return Data(out)
    }

    static func unpack(_ d: Data) -> [[Double]]? {
        d.withUnsafeBytes { b -> [[Double]]? in
            var at = 0
            func take() -> UInt64? {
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
            // Her sayı en az bir bayttır: bozuk dosya dev bir dizi açtırmaz.
            guard let n = take(), n <= UInt64(b.count) else { return nil }
            var out: [[Double]] = [], last: (Int64, Int64) = (0, 0)
            out.reserveCapacity(Int(n))
            for _ in 0..<n {
                guard let m = take(), m <= UInt64(b.count - at) else { return nil }
                var p: [Double] = []
                p.reserveCapacity(Int(m))
                for _ in 0..<m {
                    guard let z = take() else { return nil }
                    let v = last.0 &+ (Int64(z >> 1) ^ -Int64(z & 1))
                    p.append(Double(v) / 1e5)
                    last = (last.1, v)
                }
                out.append(p)
            }
            return at == b.count ? out : nil
        }
    }
}

extension ArchiveRecord {
    private enum Key: String, CodingKey { case id, name, start, end, distance, lines, districts, days, air, rule }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: Key.self)
        self.init(id: try c.decode(String.self, forKey: .id), name: try c.decode(String.self, forKey: .name),
                  start: try c.decodeIfPresent(Double.self, forKey: .start), end: try c.decodeIfPresent(Double.self, forKey: .end),
                  distance: try c.decode(Double.self, forKey: .distance), lines: try c.decode(PackedLines.self, forKey: .lines).parts,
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
        try c.encode(PackedLines(lines), forKey: .lines)
        try c.encode(districts, forKey: .districts)
        try c.encodeIfPresent(days, forKey: .days)
        try c.encodeIfPresent(air, forKey: .air)
        try c.encodeIfPresent(rule, forKey: .rule)
    }
}
