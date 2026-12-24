import Foundation

/// Masaüstüne aktarılmış günler ve her birinin kapsadığı zaman. Saat dilimi
/// değişince yerel günün sınırları kayar; aktarılmış günün sınırı sabit kalır,
/// sonraki gün onun bittiği yerden başlar. Yoksa batıya gidince aradaki
/// saatler hiçbir dosyaya girmez, doğuya gidince ikisine birden girerdi.
public struct SentDays: Codable, Equatable, Sendable {
    public struct Span: Codable, Equatable, Sendable {
        public var from: Double
        public var to: Double
        /// Aktarıldıktan sonra değişti; yeniden yazılmalı.
        public var stale: Bool?
        public init(from: Double, to: Double) { self.from = from; self.to = to }
    }

    public private(set) var days: [String: Span] = [:]

    public init() {}

    /// Eski biçim yalnızca gün adlarıydı; sınırlar `fill` ile tamamlanır.
    public init(from d: Decoder) throws {
        let c = try d.singleValueContainer()
        if let names = try? c.decode([String].self) {
            days = Dictionary(names.map { ($0, Span(from: 0, to: 0)) }, uniquingKeysWith: { a, _ in a })
        } else {
            days = try c.decode([String: Span].self)
        }
    }

    public func encode(to e: Encoder) throws {
        var c = e.singleValueContainer()
        try c.encode(days)
    }

    public mutating func fill(_ range: (String) -> (from: Double, to: Double)?) {
        for (name, s) in days where s.to == 0 {
            if let r = range(name) { days[name] = Span(from: r.from, to: r.to) } else { days[name] = nil }
        }
    }

    /// Yazılacak günün sınırları (`from`–`to`: şimdiki saat dilimindeki yerel gün).
    public func span(_ name: String, from: Double, to: Double) -> Span {
        if var s = days[name] { s.stale = nil; return s }
        var out = Span(from: from, to: to)
        // Aradaki kayıtsız günler doldurulmaz.
        if let p = days.filter({ $0.key < name }).max(by: { $0.key < $1.key }), from - p.value.to < 86_400 || Self.follows(name, p.key) { out.from = p.value.to }
        if let n = days.filter({ $0.key > name }).min(by: { $0.key < $1.key })?.value { out.to = min(out.to, n.from) }
        out.to = max(out.from, out.to)
        return out
    }

    private static func follows(_ b: String, _ a: String) -> Bool {
        let f = Date.ISO8601FormatStyle(timeZone: .gmt).year().month().day()
        guard let x = try? Date(a, strategy: f), let y = try? Date(b, strategy: f) else { return false }
        return y.timeIntervalSince(x) < 90_000
    }

    public mutating func mark(_ name: String, _ s: Span) { days[name] = s }

    /// Aralığa değen günler değişti; varsa `true`.
    public mutating func touch(from: Double, to: Double) -> Bool {
        var hit = false
        for (name, s) in days where s.to > from && s.from <= to { days[name]?.stale = true; hit = true }
        return hit
    }

    public func needs(_ name: String) -> Bool { days[name].map { $0.stale == true } ?? true }

    /// `t` anının bulunduğu günün adı; `name`: bir anın şimdiki yerel günü.
    public func day(of t: Double, name: (Double) -> String) -> String {
        for d in [-86_400.0, 0, 86_400] {
            if let s = days[name(t + d)], s.from <= t, t < s.to { return name(t + d) }
        }
        // Yerel günü çoktan kapanmış an, bir sonraki dosyaya girecektir.
        if let s = days[name(t)], t >= s.to { return name(t + 86_400) }
        return name(t)
    }
}
