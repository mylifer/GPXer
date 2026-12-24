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
    public var distance: Double
    /// Parça → [enlem, boylam, enlem, boylam…].
    public var lines: [[Double]]
    public var districts: [String]
}

extension ArchiveRecord {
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
}

/// GPX okur (başka programlarınki de olabilir).
public final class GPXReader: NSObject, XMLParserDelegate {
    public struct Point: Equatable, Sendable { public var lat: Double, lon: Double, t: Double? }
    public private(set) var name: String?
    public private(set) var creator: String?
    public private(set) var segments: [[Point]] = []

    private var point: Point?
    private var text = ""
    private var stack: [String] = []

    public init?(data: Data) {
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

    public func parser(_ parser: XMLParser, didEndElement e: String, namespaceURI: String?, qualifiedName: String?) {
        let e = local(e)
        stack.removeLast()
        switch e {
        case "time" where point != nil: point!.t = Self.time(text.trimmingCharacters(in: .whitespacesAndNewlines))
        case "name" where name == nil && (stack.last == "trk" || stack.last == "metadata" || stack.last == "rte"):
            name = text.trimmingCharacters(in: .whitespacesAndNewlines)
        case "trkpt", "rtept":
            if let p = point { if segments.isEmpty { segments.append([]) }; segments[segments.count - 1].append(p) }
            point = nil
        default: break
        }
    }

    /// ISO 8601: `2026-12-23T21:00:13.997Z`, `…+03:00` ya da dilimsiz (UTC).
    static func time(_ s: String) -> Double? {
        let u = Array(s.utf8)
        func n(_ a: Int, _ b: Int) -> Int? {
            guard b <= u.count else { return nil }
            var v = 0
            for c in u[a..<b] { guard c >= 48, c <= 57 else { return nil }; v = v * 10 + Int(c - 48) }
            return v
        }
        guard let y = n(0, 4), let m = n(5, 7), let d = n(8, 10), let h = n(11, 13), let mi = n(14, 16), let sec = n(17, 19), (1...12).contains(m) else { return nil }
        // Günlerin sayısı (Howard Hinnant, days_from_civil).
        let yy = m <= 2 ? y - 1 : y, era = yy / 400, yoe = yy - era * 400
        let doy = (153 * (m + (m > 2 ? -3 : 9)) + 2) / 5 + d - 1
        let days = era * 146_097 + yoe * 365 + yoe / 4 - yoe / 100 + doy - 719_468
        var t = Double(days * 86_400 + h * 3600 + mi * 60 + sec), i = 19
        if i < u.count, u[i] == 46 {
            var f = 0.1
            i += 1
            while i < u.count, u[i] >= 48, u[i] <= 57 { t += Double(u[i] - 48) * f; f /= 10; i += 1 }
        }
        if i < u.count, u[i] == 43 || u[i] == 45, let oh = n(i + 1, i + 3) {
            let om = n(i + 4, i + 6) ?? n(i + 3, i + 5) ?? 0
            t -= Double((u[i] == 43 ? 1 : -1) * (oh * 3600 + om * 60))
        }
        return t
    }

    /// `id`: arşiv klasöründeki göreli yol.
    public func record(id: String, districts: Districts?) -> ArchiveRecord {
        var dist = 0.0, lines: [[Double]] = [], found = Set<String>()
        var times: (Double, Double)?
        for s in split() {
            for p in s { if let t = p.t { times = (min(times?.0 ?? t, t), max(times?.1 ?? t, t)) } }
            // Durulan yerdeki titreme yolu şişirmesin: 15 m'den kısa adım sayılmaz.
            var kept = s[0], last: Point?
            for p in s {
                let d = meters(kept.lat, kept.lon, p.lat, p.lon)
                if d >= 15 { dist += d; kept = p }
                if let districts, last.map({ meters($0.lat, $0.lon, p.lat, p.lon) >= 400 }) ?? true {
                    last = p
                    if let n = districts.name(lat: p.lat, lon: p.lon) { found.insert(n) }
                }
            }
            lines.append(Simplify.line(s.map { ($0.lat, $0.lon) }, tolerance: 12).flatMap { [($0.0 * 1e5).rounded() / 1e5, ($0.1 * 1e5).rounded() / 1e5] })
        }
        let file = (id as NSString).lastPathComponent
        return ArchiveRecord(id: id, name: name.flatMap { $0.isEmpty ? nil : $0 } ?? (file as NSString).deletingPathExtension,
                             start: times?.0, end: times?.1, distance: dist, lines: lines, districts: found.sorted())
    }

    /// Boşluklar (masaüstündeki kural: 10 dk ve 2 km'den uzun) izi böler.
    private func split() -> [[Point]] {
        segments.flatMap { s -> [[Point]] in
            var out: [[Point]] = [[s[0]]]
            for (a, b) in zip(s, s.dropFirst()) {
                let d = meters(a.lat, a.lon, b.lat, b.lon), dt = (b.t ?? 0) - (a.t ?? 0)
                if d > 2000 && dt > 600 || d > 20_000 { out.append([]) }
                out[out.count - 1].append(b)
            }
            return out
        }
    }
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
