import Foundation

/// Süren yolculuk: son uzun duruştan bu yana gidilen yol.
public struct CurrentTrip: Equatable, Sendable {
    public var start: Double
    public var meters: Double

    /// Son duruş `DayFlow.minStay`'i geçtiyse yolculuk bitmiştir, nil döner.
    /// Yarım saatten uzun boşluk da yolculuğu böler.
    public init?(_ segments: [Segment]) { self.init(items: DayFlow.items(segments)) }

    public init?(items: [DayItem]) {
        var found = false
        start = 0
        meters = 0
        for i in items.reversed() {
            switch i.kind {
            case .trip:
                found = true
                start = i.from
                meters += i.distance
            case .stay where i.duration < DayFlow.minStay: break
            case .gap where i.duration < 1800: break
            default: if found { return }; return nil
            }
        }
        if !found { return nil }
    }
}

extension [Segment] {
    /// Haritada bütün günleri birden çizmek için sade çizgiler (bkz. `ArchiveRecord.lines`).
    /// 12 m'lik pay ara sokaklarda köşeleri belirgin kesiyordu. Yola oturmuş parçada 4 m de
    /// çoktu: yakından bakınca çizginin beşte biri sokağın yanına düşüyordu, orada pay 1 m'dir.
    /// Yola oturmayan izde 1 m yalnızca ölçümün titremesini çizer ve haritayı ağırlaştırır.
    public func simpleLines(tolerance: Double = 4, fine: Double = 1) -> [[Double]] {
        compactMap { s in
            let p = s.points
            guard p.count > 1 else { return nil }
            func on(_ i: Int) -> Bool { p[i].fine == true && p[i + 1].fine == true }
            var line = [(p[0].lat, p[0].lon)], a = 0
            for i in 1..<p.count where i == p.count - 1 || on(i) != on(a) {
                line += Simplify.line(p[a...i].map { ($0.lat, $0.lon) }, tolerance: on(a) ? fine : tolerance).dropFirst()
                a = i
            }
            return line.flatMap { [($0.0 * 1e5).rounded() / 1e5, ($0.1 * 1e5).rounded() / 1e5] }
        }
    }
}

/// "O gün neredeydim?": arşiv kayıtlarının değdiği yerel günler.
public enum DayIndex {
    /// Gün ("2019-05-12") → kayıtların kimlikleri, başlangıca göre.
    public static func build(_ records: [ArchiveRecord], timeZone: TimeZone = .current) -> [String: [String]] {
        var cal = Calendar(identifier: .gregorian), out: [String: [String]] = [:]
        cal.timeZone = timeZone
        for r in records.sorted(by: { ($0.start ?? 0, $0.id) < ($1.start ?? 0, $1.id) }) {
            guard let s = r.start else { continue }
            let end = max(s, r.end ?? s)
            var d = Date(timeIntervalSince1970: s), last = ""
            // Tek noktası bozuk tarihli kayıt bütün takvimi doldurmasın.
            for _ in 0..<(end - s > 400 * 86_400 ? 1 : 401) {
                last = name(d, cal)
                out[last, default: []].append(r.id)
                guard let next = cal.date(byAdding: .day, value: 1, to: cal.startOfDay(for: d)), next.timeIntervalSince1970 < end else { break }
                d = next
            }
        }
        return out
    }

    /// "2026-12-22" → o günün başı.
    public static func date(_ name: String, _ cal: Calendar) -> Date? {
        let n = name.split(separator: "-").compactMap { Int($0) }
        return n.count == 3 ? cal.date(from: DateComponents(year: n[0], month: n[1], day: n[2])) : nil
    }

    public static func name(_ d: Date, _ cal: Calendar) -> String { name(cal.dateComponents([.year, .month, .day], from: d)) }

    public static func name(_ c: DateComponents) -> String {
        func two(_ n: Int?) -> String { let n = n ?? 0; return n < 10 ? "0\(n)" : "\(n)" }
        let y = String(c.year ?? 0)
        return String(repeating: "0", count: max(0, 4 - y.count)) + y + "-" + two(c.month) + "-" + two(c.day)
    }
}

/// Bilgisayardaki izlerin telefona gelmesi için ortak klasörde eksik olan adım.
public enum SharedFolderStep: Equatable, Sendable {
    /// Bilgisayardaki GPXer bu klasöre hiç yazmamış.
    case desktop
    /// Yer ve notları eşitliyor ama izlerini kopyalamıyor.
    case tracks

    /// `phoneFolder`: `GPXer-telefon` içindeki adlar, `copies`: `GPXer-esitleme/kayitlar` var mı.
    public static func missing(phoneFolder: [String], copies: Bool) -> SharedFolderStep? {
        if copies { return nil }
        return phoneFolder.contains { $0.contains(".veri") && !$0.contains("telefon.veri") } ? .tracks : .desktop
    }
}
