import Foundation

/// Sağlık uygulamasındaki yürüyüş ve koşu rotaları: telefonda GPX dosyası olarak
/// saklanır, öteki kayıtlar gibi okunur.
public enum HealthRoute {
    public struct Point: Sendable {
        public var t: Double, lat: Double, lon: Double, ele: Double, acc: Double
        public init(t: Double, lat: Double, lon: Double, ele: Double, acc: Double) { self.t = t; self.lat = lat; self.lon = lon; self.ele = ele; self.acc = acc }
    }

    /// Kayıtların kimliği bununla başlar; yalnızca telefondadır.
    public static let folder = "saglik/"
    public static func isHealth(_ id: String) -> Bool { id.hasPrefix(folder) }

    /// "GPXer-2021-05-03-1a2b3c.gpx": adından günü okunur (`ArchiveRecord.phoneDay`).
    public static func file(day: String, id: String) -> String { "GPXer-\(day)-\(id.lowercased().filter { $0.isLetter || $0.isNumber }.prefix(12)).gpx" }

    /// Sayılacak kayıtlar. Bilgisayar arşivi kapalıyken de Sağlık'takiler sayılır: kendi izniyle açılır.
    public static func counted(_ all: [ArchiveRecord], computer: Bool) -> [ArchiveRecord] { all.filter { $0.proves && (computer || isHealth($0.id)) } }

    /// Bundan (m) belirsiz ölçüm atılır; saat ilk saniyelerde kaba konum verir.
    static let worst = 50.0
    /// Saniyede bir ölçüm dosyayı şişirir: bu kadar (m, sn) ilerleyince biri yazılır.
    static let step = (way: 6.0, time: 15.0)

    /// Ölçümler zamana göre sıralıdır. Çizilecek kadar yol yoksa nil.
    public static func gpx(_ all: [Point], name: String) -> String? {
        var kept: [Point] = []
        for p in all where p.acc >= 0 && p.acc <= worst && abs(p.lat) <= 90 && abs(p.lon) <= 180 {
            if let l = kept.last {
                guard p.t > l.t, p.t - l.t >= step.time || meters(l.lat, l.lon, p.lat, p.lon) >= step.way else { continue }
            }
            kept.append(p)
        }
        guard kept.count >= 5 else { return nil }
        func num(_ v: Double, _ d: Int) -> String { String(format: "%.\(d)f", locale: Locale(identifier: "en_US_POSIX"), v) }
        let time = Date.ISO8601FormatStyle()
        var o = "<?xml version=\"1.0\" encoding=\"UTF-8\"?>\n<gpx version=\"1.1\" creator=\"GPXer Tracker\" xmlns=\"http://www.topografix.com/GPX/1/1\"><trk><name>\(GPX.escape(name))</name><trkseg>\n"
        for p in kept { o += "<trkpt lat=\"\(num(p.lat, 6))\" lon=\"\(num(p.lon, 6))\"><ele>\(num(p.ele, 1))</ele><time>\(Date(timeIntervalSince1970: p.t).formatted(time))</time></trkpt>\n" }
        return o + "</trkseg></trk></gpx>\n"
    }

    /// Geçmişe katılacak rotalar: telefonun kendi kaydettiği gün ve aynı saatlerin başka
    /// kaydı varsa rota ikinci kez sayılmaz.
    /// - Parameters:
    ///   - own: telefonda günlüğü olan günler
    ///   - others: görünen öteki kayıtlar
    public static func fresh(_ routes: [ArchiveRecord], own: Set<String>, others: [ArchiveRecord]) -> [ArchiveRecord] {
        // Günler, aylar süren dosya her rotayla örtüşür: o günü gerçekten kapsadığı bilinmez.
        let taken = others.compactMap { r in r.start.flatMap { a in r.end.map { (a, $0) } } }.filter { $0.1 - $0.0 < 172_800 }.sorted { $0.0 < $1.0 }
        var out: [ArchiveRecord] = []
        for r in routes.sorted(by: { ($0.start ?? 0, $0.id) < ($1.start ?? 0, $1.id) }) {
            if let d = ArchiveRecord.phoneDay(r.id), own.contains(d) { continue }
            guard let a = r.start, let b = r.end, b > a else { continue }
            func covers(_ s: (Double, Double)) -> Bool { min(s.1, b) - max(s.0, a) > 0.5 * (b - a) }
            // Aynı antrenman Sağlık'a iki uygulamadan yazılmış olabilir.
            if out.suffix(3).contains(where: { covers(($0.start ?? 0, $0.end ?? 0)) }) { continue }
            var low = 0, high = taken.count
            while low < high { let m = (low + high) / 2; if taken[m].0 < a - 172_800 { low = m + 1 } else { high = m } }
            if taken[low...].prefix(while: { $0.0 < b }).contains(where: covers) { continue }
            out.append(r)
        }
        return out
    }
}
