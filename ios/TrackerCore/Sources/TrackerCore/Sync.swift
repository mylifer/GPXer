import Foundation

/// Zaman damgalı değer; `v == nil`: silindi.
public struct Stamped<T: Codable & Equatable & Sendable>: Codable, Equatable, Sendable {
    public var v: T?
    /// Unix ms.
    public var t: Int64
    public init(v: T?, t: Int64) { self.v = v; self.t = t }

    // Silinen değer `"v": null` olarak yazılır.
    enum CodingKeys: String, CodingKey { case v, t }
    public func encode(to e: Encoder) throws {
        var c = e.container(keyedBy: CodingKeys.self)
        try c.encode(v, forKey: .v)
        try c.encode(t, forKey: .t)
    }
}

/// Eşitlenen not; anahtarı zamanı ve yeridir ki masaüstünün kimliksiz harita
/// notlarıyla eşleşsin.
public struct SharedNote: Codable, Equatable, Sendable {
    /// Yerel gün: masaüstünde `GPXer-<day>.gpx` kaydına bağlanır.
    public var day: String
    /// Unix ms.
    public var time: Int64
    public var lat: Double
    public var lon: Double
    public var text: String
    public var audio: String?

    public init(day: String, time: Int64, lat: Double, lon: Double, text: String, audio: String? = nil) {
        self.day = day; self.time = time; self.lat = lat; self.lon = lon; self.text = text; self.audio = audio
    }
    public var key: String { "\(time)-\(Int64((lat * 1e5).rounded()))-\(Int64((lon * 1e5).rounded()))" }
}

public struct SharedMode: Codable, Equatable, Sendable {
    /// Unix ms.
    public var from: Int64
    public var to: Int64
    public var mode: TravelMode
    public init(from: Int64, to: Int64, mode: TravelMode) { self.from = from; self.to = to; self.mode = mode }
    public var key: String { "\(from)-\(to)" }
}

/// Telefon ile bilgisayarlar arasındaki ortak bilgiler. Her cihaz yalnızca
/// kendi dosyasını yazar, ötekilerinkini okur: bulut klasöründe iki cihaz aynı
/// dosyaya yazıp çakışma çıkarmaz. Her öğede en son değişiklik geçerlidir.
/// Masaüstündeki eşi: `src-tauri/src/phone.rs`.
public struct SharedDoc: Codable, Equatable, Sendable {
    public static let current = 1
    public var version = SharedDoc.current
    public var places: [String: Stamped<NamedPlace>] = [:]
    public var notes: [String: Stamped<SharedNote>] = [:]
    public var modes: [String: Stamped<SharedMode>] = [:]
    /// Yazan masaüstü, değişen gün dosyasını eskisinin yerine koyabiliyor.
    public var replaces: Bool?
    /// Yazan masaüstü, süren günün büyüyen dosyasını da alıyor.
    public var live: Bool?

    public init() {}

    /// Yereldeki değişiklikler damgalanır (`known`: yereldeki öğeler).
    public static func stamp<T>(_ state: inout [String: Stamped<T>], _ known: [String: T], now: Int64) {
        for k in Set(state.keys).union(known.keys) where state[k]?.v != known[k] {
            state[k] = Stamped(v: known[k], t: max(now, (state[k]?.t ?? 0) + 1))
        }
    }

    /// Bu cihazın eski damgaları yokken (yeni telefon, yedekten dönüş) ilk
    /// eşitleme: ortak listede bilinen öğede (silinmiş olsa da) liste geçerlidir,
    /// yereldeki eski hali yeni bir değişiklik sayılmaz; bilinmeyenler eklenir.
    public static func adopt<T>(_ state: inout [String: Stamped<T>], _ known: [String: T], now: Int64) {
        for (k, v) in known where state[k] == nil { state[k] = Stamped(v: v, t: now) }
    }

    /// Öbür cihazın daha yeni öğeleri alınır. Aynı damgada iki cihaz da aynı
    /// sonuca varsın diye metni büyük olan kazanır.
    public static func merge<T>(_ state: inout [String: Stamped<T>], _ other: [String: Stamped<T>]) {
        for (k, o) in other {
            guard let s = state[k] else { state[k] = o; continue }
            if o.t > s.t || (o.t == s.t && o.v != s.v && text(o.v) > text(s.v)) { state[k] = o }
        }
    }

    private static func text<T: Encodable>(_ v: T?) -> String {
        let e = JSONEncoder()
        e.outputFormatting = .sortedKeys
        return v.flatMap { try? e.encode($0) }.map { String(decoding: $0, as: UTF8.self) } ?? ""
    }

    public static func live<T>(_ state: [String: Stamped<T>]) -> [String: T] { state.compactMapValues(\.v) }

    /// İki cihazda ayrı ayrı adlandırılmış aynı yerin (aynı ad, 150 m içinde)
    /// tek kopyası kalır: kimliği küçük olan. Gizlilik ikisinden birinde
    /// açıksa korunur.
    public static func dropTwins(_ places: [String: NamedPlace]) -> [String: NamedPlace] {
        var out = places
        let order = places.keys.sorted()
        for (i, a) in order.enumerated() {
            guard var keep = out[a] else { continue }
            for b in order[(i + 1)...] {
                guard let o = out[b], Finder.fold(o.name) == Finder.fold(keep.name), meters(o.lat, o.lon, keep.lat, keep.lon) <= 150 else { continue }
                keep.private = keep.private || o.private
                out[b] = nil
            }
            out[a] = keep
        }
        return out
    }
}

/// Yedekten dönerken aynı güne ait iki günlüğü birleştirir: hiçbir satır
/// kaybolmaz, aynı satır iki kez yazılmaz.
public enum BackupMerge {
    public static func raw(_ a: String, _ b: String) -> String {
        if a == b { return a }
        // Biri ötekini kapsıyorsa o olduğu gibi kalır: satır sırası (olayların
        // geliş sırası) değişirse yeniden üretilen iz de değişebilir.
        let la = Set(a.split(whereSeparator: \.isNewline)), lb = Set(b.split(whereSeparator: \.isNewline).filter { RawLog.decode($0) != nil })
        if lb.isSubset(of: la) { return a }
        if la.filter({ RawLog.decode($0) != nil }).allSatisfy(lb.contains) { return b }
        var seen = Set<Substring>(), rows: [(t: Double, i: Int, s: Substring)] = []
        for s in [a, b] {
            for l in s.split(whereSeparator: \.isNewline) where seen.insert(l).inserted {
                guard let e = RawLog.decode(l) else { continue }
                rows.append((e.t, rows.count, l))
            }
        }
        rows.sort { ($0.t, $0.i) < ($1.t, $1.i) }
        return rows.map(\.s).joined(separator: "\n") + "\n"
    }

    /// Kimliği olan listeler: yereldeki öğe geçerlidir, eksikler eklenir.
    public static func list<T: Identifiable>(_ local: [T], _ backup: [T]) -> [T] {
        let have = Set(local.map(\.id))
        return local + backup.filter { !have.contains($0.id) }
    }
}
