import Foundation
import TrackerCore

/// Ham günlük dosyaları: Belgeler/ham/ham-YYYY-AA-GG.jsonl (UTC günü).
/// Dosyalar uygulamasında "GPXer Tracker" altında görünür.
struct LogStore {
    static let documents = FileManager.default.urls(for: .documentDirectory, in: .userDomainMask)[0]
    static let raw = documents.appending(path: "ham", directoryHint: .isDirectory)
    static let gpx = documents.appending(path: "gpx", directoryHint: .isDirectory)

    private var lines: [(day: String, text: String)] = []
    /// Yazılamayan satırlar birikiyorsa (disk dolu) false.
    var isHealthy: Bool { lines.count < 600 }

    init() {
        for d in [Self.raw, Self.gpx] { try? FileManager.default.createDirectory(at: d, withIntermediateDirectories: true) }
    }

    static func utcDay(_ t: Double) -> String {
        Date(timeIntervalSince1970: t).formatted(.iso8601.year().month().day())
    }

    static func file(day: String) -> URL { raw.appending(path: "ham-\(day).jsonl") }

    mutating func append(_ e: RawEvent) {
        lines.append((Self.utcDay(e.t), RawLog.encode(e)))
        if lines.count >= 20 { flush() }
    }

    /// Diske yazar; yazılamayanlar (telefon açılıştan beri kilitli) bellekte bekler.
    mutating func flush() {
        guard !lines.isEmpty else { return }
        var left: [(day: String, text: String)] = []
        for (day, group) in Dictionary(grouping: lines, by: \.day) {
            let data = Data((group.map(\.text).joined(separator: "\n") + "\n").utf8)
            do { try Self.write(data, to: Self.file(day: day)) } catch { left += group }
        }
        lines = left
    }

    private static func write(_ data: Data, to url: URL) throws {
        let fm = FileManager.default
        if !fm.fileExists(atPath: url.path) {
            // Kilitli ekranda da yazılabilmeli.
            try data.write(to: url, options: .completeFileProtectionUntilFirstUserAuthentication)
            return
        }
        let h = try FileHandle(forWritingTo: url)
        defer { try? h.close() }
        let end = try h.seekToEnd()
        // Yarım kalmış son satır yeni satırı bozmasın.
        if end > 0 { try h.write(contentsOf: Data("\n".utf8)) }
        try h.write(contentsOf: data)
    }

    static func events(days: [String]) -> [RawEvent] {
        days.flatMap { d in (try? String(contentsOf: file(day: d), encoding: .utf8)).map(RawLog.events) ?? [] }
    }

    /// Günlüğü olan günler, yeniden eskiye.
    static func days() -> [String] {
        let names = (try? FileManager.default.contentsOfDirectory(atPath: raw.path)) ?? []
        return names.filter { $0.hasPrefix("ham-") && $0.hasSuffix(".jsonl") }.map { String($0.dropFirst(4).dropLast(6)) }.sorted(by: >)
    }

    /// Listelenecek yerel günler: gece yarısından sonra UTC günü henüz
    /// değişmemiş olabilir, bugün yine de görünmelidir.
    static func localDays() -> [String] {
        var d = days()
        // Gece yarısı ile UTC gününün başı arasında duran kayıt yalnızca bir
        // önceki UTC dosyasındadır; o günün kendi dosyası yoktur.
        for x in d {
            guard let next = date(x).flatMap({ Calendar.current.date(byAdding: .day, value: 1, to: $0) }), !d.contains(dayName(next)),
                  let last = lastTime(file(day: x)), last >= next.timeIntervalSince1970 else { continue }
            d.append(dayName(next))
        }
        d.sort(by: >)
        let today = dayName(Date())
        if let newest = d.first, newest < today, newest == utcDay(Date().timeIntervalSince1970) { d.insert(today, at: 0) }
        return d
    }

    private static func lastTime(_ u: URL) -> Double? {
        guard let h = try? FileHandle(forReadingFrom: u) else { return nil }
        defer { try? h.close() }
        guard let end = try? h.seekToEnd(), (try? h.seek(toOffset: end > 4096 ? end - 4096 : 0)) != nil, let d = try? h.readToEnd() else { return nil }
        return RawLog.events(in: String(decoding: d, as: UTF8.self)).last?.t
    }

    static func dayRange(_ localDay: Date) -> (from: Double, to: Double) {
        let from = Calendar.current.startOfDay(for: localDay)
        return (from.timeIntervalSince1970, Calendar.current.date(byAdding: .day, value: 1, to: from)!.timeIntervalSince1970)
    }

    static func dayName(_ d: Date) -> String { d.formatted(Date.ISO8601FormatStyle(timeZone: .current).year().month().day()) }
    static func date(_ day: String) -> Date? { try? Date(day, strategy: Date.ISO8601FormatStyle(timeZone: .current).year().month().day()) }

    /// Motor değişince artırılır: önbellekteki günler yeniden üretilir.
    private static let engineVersion = 14

    /// Günün izi, kullanıcının düzeltmeleriyle (ham günlük değişmez).
    static func track(localDay: Date, edits: [TrackEdit]) -> [Segment] {
        let (from, to) = dayRange(localDay)
        return edits.filter { $0.to > from && $0.from < to }.apply(track(localDay: localDay))
    }

    /// Aktarılan günün izi; sınırları yerel günden farklı olabilir (bkz. `SentDays`).
    static func track(day: String, from: Double, to: Double, edits: [TrackEdit]) -> [Segment] {
        if let d = date(day), dayRange(d) == (from, to) { return track(localDay: d, edits: edits) }
        guard to > from else { return [] }
        return edits.filter { $0.to > from && $0.from < to }.apply(produce(from: from, to: to, days: utcDays(from: from, to: to)))
    }

    /// Aralığın izini üretmek için gereken günlükler.
    private static func utcDays(from: Double, to: Double) -> [String] {
        var days: [String] = []
        for t in stride(from: from - 86_400, through: to + 86_400, by: 43_200) {
            let d = utcDay(t)
            if !days.contains(d) { days.append(d) }
        }
        return days
    }

    /// Günün çizgisi, o günün ham ölçümleriyle karşılaştırılır. Ana iş parçacığında çağrılmamalı.
    static func audit(localDay: Date) -> TrackAudit {
        let (from, to) = dayRange(localDay)
        return TrackAudit(events: events(days: utcDays(from: from, to: to)), track: track(localDay: localDay), from: from, to: to)
    }

    private static func produce(from: Double, to: Double, days: [String]) -> [Segment] {
        let events = events(days: days)
        return RawLog.attachHeart(GPX.clip(Roads.fit(RawLog.replay(events.filter { $0.t < to + 7200 }).snapshot()), from: from, to: to), events: events)
    }

    /// Günün ham dosyaları değişti mi anlamaya yarayan damga.
    static func stamp(localDay: Date) -> String {
        let (from, to) = dayRange(localDay)
        let sizes = [from - 86_400, from, to - 1].map { t in ((try? FileManager.default.attributesOfItem(atPath: file(day: utcDay(t)).path)[.size]) as? Int) ?? 0 }
        return "\(engineVersion)|\(TimeZone.current.identifier)|\(sizes)"
    }

    /// Yerel günün izi; önceki gün de oynatılır ki gece süren duruş bilinsin.
    /// Bitmiş günler önbellekte tutulur. Ana iş parçacığında çağrılmamalı.
    static func track(localDay: Date) -> [Segment] {
        let (from, to) = dayRange(localDay)
        let days = utcDays(from: from, to: to)
        let sizes = days.map { d in ((try? FileManager.default.attributesOfItem(atPath: file(day: d).path)[.size]) as? Int) ?? 0 }
        let key = "\(engineVersion)|\(TimeZone.current.identifier)|\(sizes)"
        let cache = URL.cachesDirectory.appending(path: "gunler/\(dayName(localDay)).json")
        if let d = try? Data(contentsOf: cache), let c = try? JSONDecoder().decode(CachedDay.self, from: d), c.key == key { return c.segments }

        let out = produce(from: from, to: to, days: days)
        if to + 7200 < Date().timeIntervalSince1970, let d = try? JSONEncoder().encode(CachedDay(key: key, segments: out)) {
            try? FileManager.default.createDirectory(at: cache.deletingLastPathComponent(), withIntermediateDirectories: true)
            try? d.write(to: cache, options: .atomic)
        }
        return out
    }

    private struct CachedDay: Codable { var key: String; var segments: [Segment] }

    /// Yerel günün ham dosyaları. Günlük UTC gününe göre bölündüğü için
    /// (Türkiye'de 03.00) bir gün iki dosyaya yayılabilir.
    static func rawFiles(localDay: Date) -> [URL] {
        let (from, to) = dayRange(localDay)
        return Set([from, to - 1].map(utcDay)).sorted().map { file(day: $0) }
            .filter { FileManager.default.fileExists(atPath: $0.path) }
    }

    /// Paylaşılacak GPX'i geçici klasöre yazar.
    static func shareFile(day: Date, track: [Segment], notes: [UserNote], suffix: String = "") throws -> URL {
        let name = "GPXer-\(dayName(day))\(suffix)"
        let url = gpx.appending(path: name + ".gpx")
        try GPX.write(track, name: "GPXer \(dayName(day))", notes: notes).write(to: url, atomically: true, encoding: .utf8)
        return url
    }
}
