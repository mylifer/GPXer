import Foundation

/// Bir ile ya da ilçeye kaç gün, en son ne zaman gidildiği.
public struct LastVisit: Identifiable, Equatable, Sendable {
    /// "İlçe, İl" ya da "İl".
    public var name: String
    /// Orada olunan gün sayısı; günü bilinmeyen çok günlük kayıt bir sayılır.
    public var days: Int
    /// Son gidilen gün ("2024-08-12").
    public var day: String
    /// Çok günlük kaydın son günü: gidiş bu ikisinin arasındadır.
    public var until: String?
    public var id: String { name }

    public init(name: String, days: Int, day: String, until: String? = nil) { self.name = name; self.days = days; self.day = day; self.until = until }

    /// Bütün ilçeler ve iller.
    public static func all(days: [DaySummary], records: [ArchiveRecord], photos: [PhotoDay] = [], long: [String: RecordDays] = [:], timeZone: TimeZone = .current) -> (districts: [LastVisit], provinces: [LastVisit]) {
        var cal = Calendar(identifier: .gregorian)
        cal.timeZone = timeZone
        /// Yer → kesin günler, ve yer → günü bilinmeyen kayıtların aralıkları.
        struct Seen { var days = Set<String>(); var loose: [(day: String, until: String)] = [] }
        var wards: [String: Seen] = [:], cities: [String: Seen] = [:]
        func il(_ k: String) -> String { k.components(separatedBy: ", ").last ?? k }
        func put(_ day: String, _ list: [String]) {
            for d in list { wards[d, default: Seen()].days.insert(day); cities[il(d), default: Seen()].days.insert(day) }
        }
        for d in days { put(d.day, d.districts) }
        for p in photos { put(p.day, p.districts) }
        for r in records {
            guard r.proves, !r.districts.isEmpty, let s = First.span(r, cal) else { continue }
            if let u = s.until {
                if let l = long[r.id] { for (d, list) in l.districts { put(d, list) }; continue }
                for d in r.districts { wards[d, default: Seen()].loose.append((s.day, u)) }
                for c in Set(r.districts.map(il)) { cities[c, default: Seen()].loose.append((s.day, u)) }
            } else { put(s.day, r.districts) }
        }
        func sum(_ all: [String: Seen]) -> [LastVisit] {
            all.compactMap { name, s in
                let sure = s.days.max(), open = s.loose.max { $0.until < $1.until }, n = s.days.count + s.loose.count
                // Kesin gün, belirsiz kaydın sonundan önceyse gidiş daha yenidir.
                if let o = open, o.until > sure ?? "" { return LastVisit(name: name, days: n, day: max(o.day, sure ?? ""), until: o.until) }
                return sure.map { LastVisit(name: name, days: n, day: $0) }
            }.sorted { ($1.until ?? $1.day, $0.name) < ($0.until ?? $0.day, $1.name) }
        }
        return (sum(wards), sum(cities))
    }

    /// Bundan az gün gidilen yer "sık gidilen" sayılmaz.
    public static let often = 3

    /// Bir zamanlar gidilen, bir yıldır gidilmeyen yerler; en eskisi önce, aynı yılda çok gidilen önce.
    /// - Parameter before: son gidişi bu günden önce olanlar
    public static func missed(_ all: [LastVisit], before: String) -> [LastVisit] {
        all.filter { $0.days >= often && ($0.until ?? $0.day) < before }.sorted { a, b in
            let x = (a.until ?? a.day).prefix(4), y = (b.until ?? b.day).prefix(4)
            return x != y ? x < y : a.days != b.days ? a.days > b.days : a.name < b.name
        }
    }

    // MARK: Söylenen ad

    /// "Ankara'ya", "ankaraya", "izmire" → Ankara, İzmir. Tam uyan önce; aynı adlı il, ilçeden öncedir.
    public static func find(_ said: String, in names: [String]) -> [String] {
        let bare = said.split(whereSeparator: { "'’".contains($0) }).first.map(String.init) ?? said, q = plain(bare)
        guard q.count > 1 else { return [] }
        func rank(_ n: String) -> Int? {
            let k = plain(n.components(separatedBy: ", ")[0])
            if k == q { return 0 }
            if q.hasPrefix(k), endings.contains(String(q.dropFirst(k.count))) { return 1 }
            if k.hasPrefix(q) { return 2 }
            return plain(n).contains(q) ? 3 : nil
        }
        return names.enumerated().compactMap { i, n in rank(n).map { ($0, n.contains(", ") ? 1 : 0, i, n) } }.sorted { ($0.0, $0.1, $0.2) < ($1.0, $1.1, $1.2) }.map(\.3)
    }

    private static let endings: Set<String> = ["a", "e", "ya", "ye", "na", "ne", "da", "de", "ta", "te", "nda", "nde", "dan", "den", "tan", "ten", "i", "u", "yi", "yu", "ni", "nu"]

    /// Küçük harf, Türkçe harfler sade, boşluksuz.
    private static func plain(_ s: String) -> String { Finder.fold(s).filter { $0.isLetter || $0.isNumber } }
}
