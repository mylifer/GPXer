import Foundation
#if canImport(FoundationXML)
import FoundationXML
#endif

/// Arşivdeki bir kaydın telefonda saklanan özeti: çizgisi sadeleştirilmiştir.
public struct ArchiveRecord: Codable, Identifiable, Equatable, Sendable {
    public var id: String
    public var name: String
    public var start: Double?
    public var end: Double?
    /// Yer yolu (m); uçuş ayrıdır.
    public var distance: Double
    /// Çizgiler sıkı durur; `lines` her sorulduğunda açar, bir kez alınıp kullanılır.
    public var packed: PackedLines
    /// Parça → [enlem, boylam, enlem, boylam…].
    public var lines: [[Double]] { packed.parts }
    public var districts: [String]
    /// Yerel gün ("2019-05-12") → o gün gidilen yer yolu. Günler, aylar süren
    /// dosyanın yolu tek güne yazılmasın. nil: eski sürümün okuduğu kayıt.
    public var days: [String: Double]?
    public var air: Double?
    /// Kaydı okuyan sürümün temizlik kuralı.
    public var rule: Int?

    static let rule = 4

    /// Uçuşuyla birlikte bütün yol.
    public var total: Double { distance + (air ?? 0) }

    /// Eski sürümün okuduğu ve yolu şüpheli kayıt: yeniden okunmalı. Ötekiler
    /// okunmaz; binlerce dosyayı baştan okumak telefonu boşuna yorardı.
    public var suspect: Bool {
        guard rule != Self.rule, let a = start, let b = end else { return false }
        if days == nil, b - a > 72_000 || distance > 1_500_000 || distance > 50_000 && distance > 36 * max(1, b - a) { return true }
        // Tek noktalık kopuk parça gidilmemiş bir ilçeyi eklemiş olabilir.
        let lines = lines
        if districts.count > 1, lines.contains(where: { $0.count < 4 }) { return true }
        // Parçaları birbirinden çok uzak: arada başka ülkede görünmüş olabilir.
        return zip(lines, lines.dropFirst()).contains { x, y in
            x.count >= 2 && y.count >= 2 && meters(x[x.count - 2], x[x.count - 1], y[0], y[1]) > 100_000
        }
    }

    /// Kaydın değdiği günlerin yolu; `name`: başladığı gün.
    public func daily(_ name: String) -> [String: Double] { days ?? [name: distance] }
}

extension ArchiveRecord {
    /// İlçeden geçen son bilgisayar ya da Sağlık kaydının başlangıcı. Bir aydan uzun kayıtta
    /// oradan ne zaman geçildiği bilinmez: nil.
    public static func last(in district: String, _ records: [ArchiveRecord]) -> Double? {
        let mine = records.filter { $0.start != nil && (phoneDay($0.id) == nil || HealthRoute.isHealth($0.id)) && $0.districts.contains(district) }
        guard let r = mine.max(by: { ($0.end ?? $0.start!) < ($1.end ?? $1.start!) }), let a = r.start, (r.end ?? a) - a <= 31 * 86_400 else { return nil }
        return a
    }

    /// Telefonun masaüstüne yazdığı günün adı: `GPXer-2026-01-02.gpx`. Masaüstünün
    /// kopyasında adın sonuna ek gelebilir.
    public static func phoneDay(_ path: String) -> String? {
        let f = (path as NSString).lastPathComponent
        guard f.hasPrefix("GPXer-") else { return nil }
        let rest = Array(f.dropFirst(6).utf8), day = rest.prefix(10)
        guard day.count == 10, day.enumerated().allSatisfy({ $0 == 4 || $0 == 7 ? $1 == 45 : (48...57).contains($1) }),
              rest.count == 10 || !(48...57).contains(rest[10]) else { return nil }
        return String(decoding: day, as: UTF8.self)
    }

    /// Ortak klasörde aynı kayıt birkaç yerde durabilir (telefonun yazdığı gün,
    /// bilgisayarların eşitleme alanı). `own`: telefonda günlüğü olan günler;
    /// onlar Günler'de zaten vardır. Üst klasördeki kopya yeğlenir.
    public static func unique(_ all: [ArchiveRecord], own: Set<String>) -> [ArchiveRecord] {
        func depth(_ r: ArchiveRecord) -> Int { r.id.utf8.reduce(0) { $1 == 47 ? $0 + 1 : $0 } }
        var days = Set<String>(), seen = Set<String>()
        let sorted = all.map { (depth($0), $0) }.sorted { ($0.0, $0.1.id) < ($1.0, $1.1.id) }.map(\.1)
        return sorted.filter { r in
            if let d = phoneDay(r.id) { return !own.contains(d) && days.insert(d).inserted }
            let when = r.start.map { "\(Int($0))|\(Int(r.end ?? $0))" } ?? r.name
            return seen.insert("\(when)|\(Int(r.distance))").inserted
        }
    }

    /// Bütünüyle yanlış yerde kaydedilmiş dosyalar ayıklanır; `list` zamana göre sıralı değildir.
    public static func sane(_ list: [ArchiveRecord]) -> [ArchiveRecord] {
        let timed = list.indices.filter { i in
            guard list[i].start != nil, list[i].end != nil else { return false }
            var l = list[i].packed.makeIterator()
            return (l.next()?.count ?? 0) >= 2
        }.sorted { (list[$0].start!, list[$0].id) < (list[$1].start!, list[$1].id) }
        let spans = timed.map { i -> Clean.Span in
            let r = list[i], l = r.lines, a = l[0], z = l.last { $0.count >= 2 } ?? a
            return Clean.Span(first: .init(lat: a[0], lon: a[1], t: r.start), last: .init(lat: z[z.count - 2], lon: z[z.count - 1], t: r.end), still: r.total < 1000)
        }
        let bad = Set(Clean.strays(spans).map { timed[$0] })
        return bad.isEmpty ? list : list.indices.filter { !bad.contains($0) }.map { list[$0] }
    }
}

/// GPX okur (başka programlarınki de olabilir).
public final class GPXReader: NSObject, XMLParserDelegate {
    public struct Point: Equatable, Sendable { public var lat: Double, lon: Double, t: Double?, ele: Float? = nil, hr: Float? = nil }
    public private(set) var name: String?
    public private(set) var creator: String?
    public private(set) var segments: [[Point]] = []

    private var point: Point?
    private var text = ""
    private var stack: [String] = []

    /// Çoğu dosya `GPXScan` ile okunur; onun okuyamadığını `XMLParser` okur.
    public convenience init?(data: Data) {
        if let s = GPXScan(data) { self.init(s) } else { self.init(xml: data) }
    }

    private init?(_ s: GPXScan) {
        super.init()
        name = s.name
        creator = s.creator
        segments = s.segments
        segments.removeAll(where: \.isEmpty)
        if segments.isEmpty { return nil }
    }

    init?(xml data: Data) {
        super.init()
        let p = XMLParser(data: data)
        p.delegate = self
        // Sonu kesik dosyanın okunabilen kısmı yine de işe yarar.
        if !p.parse(), segments.allSatisfy(\.isEmpty) { return nil }
        segments.removeAll(where: \.isEmpty)
        if segments.isEmpty { return nil }
    }

    private func local(_ s: String) -> String { s.split(separator: ":").last.map(String.init) ?? s }

    public func parser(_ parser: XMLParser, didStartElement e: String, namespaceURI: String?, qualifiedName: String?, attributes a: [String: String]) {
        let e = local(e)
        text = ""
        switch e {
        case "gpx": creator = a["creator"]
        case "trkseg", "rte": segments.append([])
        case "trkpt", "rtept":
            if let la = a["lat"].flatMap(Double.init), let lo = a["lon"].flatMap(Double.init), abs(la) <= 90, abs(lo) <= 180, la != 0 || lo != 0 { point = Point(lat: la, lon: lo, t: nil) }
        default: break
        }
        stack.append(e)
    }

    public func parser(_ parser: XMLParser, foundCharacters s: String) { text += s }

    public func parser(_ parser: XMLParser, foundCDATA d: Data) { text += String(decoding: d, as: UTF8.self) }

    public func parser(_ parser: XMLParser, didEndElement e: String, namespaceURI: String?, qualifiedName: String?) {
        let e = local(e)
        stack.removeLast()
        switch e {
        case "time" where point != nil: point!.t = Self.time(text.trimmingCharacters(in: .whitespacesAndNewlines))
        case "ele" where point != nil: point!.ele = Float(text.trimmingCharacters(in: .whitespacesAndNewlines)).flatMap { $0.isFinite ? $0 : nil }
        case "hr" where point != nil: point!.hr = Float(text.trimmingCharacters(in: .whitespacesAndNewlines)).flatMap { $0.isFinite ? $0 : nil }
        case "name" where name == nil && (stack.last == "trk" || stack.last == "metadata" || stack.last == "rte"):
            name = text.trimmingCharacters(in: .whitespacesAndNewlines)
        case "trkpt", "rtept":
            if let p = point { if segments.isEmpty { segments.append([]) }; segments[segments.count - 1].append(p) }
            point = nil
        default: break
        }
    }

    /// ISO 8601: `2026-12-23T21:00:13.997Z`, `…+03:00` ya da dilimsiz (UTC).
    static func time(_ s: String) -> Double? { time(Array(s.utf8)) }

    static func time<Text: RandomAccessCollection>(_ u: Text) -> Double? where Text.Element == UInt8, Text.Index == Int {
        let o = u.startIndex, end = u.endIndex
        func n(_ a: Int, _ b: Int) -> Int? {
            guard o + b <= end else { return nil }
            var v = 0
            for i in (o + a)..<(o + b) { guard u[i] >= 48, u[i] <= 57 else { return nil }; v = v * 10 + Int(u[i] - 48) }
            return v
        }
        guard let y = n(0, 4), let m = n(5, 7), let d = n(8, 10), let h = n(11, 13), let mi = n(14, 16), let sec = n(17, 19), (1...12).contains(m) else { return nil }
        // Günlerin sayısı (Howard Hinnant, days_from_civil).
        let yy = m <= 2 ? y - 1 : y, era = yy / 400, yoe = yy - era * 400
        let doy = (153 * (m + (m > 2 ? -3 : 9)) + 2) / 5 + d - 1
        let days = era * 146_097 + yoe * 365 + yoe / 4 - yoe / 100 + doy - 719_468
        var t = Double(days * 86_400 + h * 3600 + mi * 60 + sec), i = o + 19
        if i < end, u[i] == 46 {
            var f = 0.1
            i += 1
            while i < end, u[i] >= 48, u[i] <= 57 { t += Double(u[i] - 48) * f; f /= 10; i += 1 }
        }
        if i < end, u[i] == 43 || u[i] == 45, let oh = n(i - o + 1, i - o + 3) {
            let om = n(i - o + 4, i - o + 6) ?? n(i - o + 3, i - o + 5) ?? 0
            t -= Double((u[i] == 43 ? 1 : -1) * (oh * 3600 + om * 60))
        }
        return t
    }

    /// Çok günlük dosyanın tek günü. Temizlik bütün ize bakar: önce o yapılır,
    /// gün sonra ayrılır. O günden nokta yoksa nil.
    public func day(_ name: String, timeZone: TimeZone = .current) -> DayPart? { part([name], timeZone: timeZone) }

    /// Çok günlük kaydın seçilen günleri; dosya bir kez ayıklanır.
    public func part(_ names: [String], timeZone: TimeZone = .current) -> DayPart? {
        var cal = Calendar(identifier: .gregorian)
        cal.timeZone = timeZone
        let days = names.compactMap { DayIndex.date($0, cal).flatMap { cal.dateInterval(of: .day, for: $0) } }.map { ($0.start.timeIntervalSince1970, $0.end.timeIntervalSince1970) }
        // Ardışık noktalar çoğu kez aynı gündedir: önce son bulunan güne bakılır.
        var last = (0.0, 0.0)
        func outside(_ t: Double) -> Bool {
            if t >= last.0 && t < last.1 { return false }
            guard let d = days.first(where: { t >= $0.0 && t < $0.1 }) else { return true }
            last = d
            return false
        }
        let pieces = Clean.pieces(segments).flatMap { piece in
            piece.points.split { p in p.t.map(outside) ?? true }.map { Clean.Piece(points: Array($0), air: piece.air) }
        }
        return pieces.isEmpty ? nil : DayPart(detail: TrackDetail(pieces: pieces, timeZone: timeZone), lines: pieces.map { Self.outline($0.points, Self.fine) })
    }

    /// Tek kaydın ekranında çizginin payı (m): köşeler kesilmez.
    static let fine = 2.0

    /// Haritada çizilecek sade çizgi: [enlem, boylam, enlem, boylam…].
    static func outline(_ s: [Point], _ tolerance: Double = 12) -> [Double] {
        Simplify.line(s.map { ($0.lat, $0.lon) }, tolerance: tolerance).flatMap { [($0.0 * 1e5).rounded() / 1e5, ($0.1 * 1e5).rounded() / 1e5] }
    }

    /// `id`: arşiv klasöründeki göreli yol.
    public func record(id: String, districts: Districts?, timeZone: TimeZone = .current) -> ArchiveRecord {
        var dist = 0.0, air = 0.0, lines: [[Double]] = [], tally = districts.map(RegionTally.init), days: [String: Double] = [:]
        var times: (Double, Double)?
        var cal = Calendar(identifier: .gregorian)
        cal.timeZone = timeZone
        // Günün adı her adımda değil, gün değişince hesaplanır.
        var day = (from: 0.0, to: 0.0, name: "")
        func count(_ d: Double, _ t: Double?) {
            dist += d
            guard let t = t ?? times?.0 else { return }
            if t < day.from || t >= day.to {
                let date = Date(timeIntervalSince1970: t)
                guard let i = cal.dateInterval(of: .day, for: date) else { return }
                day = (i.start.timeIntervalSince1970, i.end.timeIntervalSince1970, DayIndex.name(date, cal))
            }
            days[day.name, default: 0] += d
        }
        for piece in Clean.pieces(segments) {
            let s = piece.points
            for p in s { if let t = p.t { times = (min(times?.0 ?? t, t), max(times?.1 ?? t, t)) } }
            // Durulan yerdeki titreme yolu şişirmesin: 15 m'den kısa adım sayılmaz.
            var kept = s[0]
            for p in s {
                let d = meters(kept.lat, kept.lon, p.lat, p.lon)
                if d >= 15 { if piece.air { air += d } else { count(d, p.t) }; kept = p }
                // Üstünden uçulan ilçeye gidilmiş sayılmaz.
                if !piece.air { tally?.add(p.lat, p.lon, p.t) }
            }
            lines.append(Self.outline(s))
        }
        // Hiç yol gidilmediyse de kayıt o günündür.
        if let t = times?.0 { count(0, t) }
        let file = (id as NSString).lastPathComponent
        return ArchiveRecord(id: id, name: name.flatMap { $0.isEmpty ? nil : $0 } ?? (file as NSString).deletingPathExtension,
                             start: times?.0, end: times?.1, distance: dist, packed: PackedLines(lines), districts: tally?.names.sorted() ?? [], days: days, air: air > 0 ? air : nil, rule: ArchiveRecord.rule)
    }
}

/// Çok günlük bir kaydın tek günü: ölçüleri ve haritadaki çizgisi.
public struct DayPart: Codable, Equatable, Sendable {
    public var detail: TrackDetail
    public var lines: [[Double]]
}

public enum Simplify {
    /// Douglas–Peucker (m); yığın kullanır, uzun izde taşmaz.
    public static func line(_ p: [(Double, Double)], tolerance: Double) -> [(Double, Double)] {
        guard p.count > 2 else { return p }
        let ky = 111_195.0, kx = ky * cos(p[0].0 * .pi / 180)
        let q = p.map { (x: ($0.1 - p[0].1) * kx, y: ($0.0 - p[0].0) * ky) }
        var keep = [Bool](repeating: false, count: p.count), work = [(0, p.count - 1)]
        keep[0] = true; keep[p.count - 1] = true
        while let (a, b) = work.popLast() {
            guard b - a > 1 else { continue }
            let dx = q[b].x - q[a].x, dy = q[b].y - q[a].y, l2 = dx * dx + dy * dy
            var worst = 0.0, at = a
            for i in (a + 1)..<b {
                let u = l2 > 0 ? max(0, min(1, ((q[i].x - q[a].x) * dx + (q[i].y - q[a].y) * dy) / l2)) : 0
                let d = hypot(q[i].x - q[a].x - u * dx, q[i].y - q[a].y - u * dy)
                if d > worst { worst = d; at = i }
            }
            if worst > tolerance { keep[at] = true; work.append((a, at)); work.append((at, b)) }
        }
        return p.indices.filter { keep[$0] }.map { p[$0] }
    }
}
