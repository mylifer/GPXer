import Foundation
import TrackerCore

/// Ham günlük dosyaları: Belgeler/ham/ham-YYYY-AA-GG.jsonl (UTC günü).
/// Dosyalar uygulamasında "GPXer Tracker" altında görünür.
struct LogStore {
    static let documents = FileManager.default.urls(for: .documentDirectory, in: .userDomainMask)[0]
    static let raw = documents.appending(path: "ham", directoryHint: .isDirectory)
    static let gpx = documents.appending(path: "gpx", directoryHint: .isDirectory)

    private var lines: [(day: String, text: String)] = []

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
        let today = Date().formatted(Date.ISO8601FormatStyle(timeZone: .current).year().month().day())
        if let newest = d.first, newest < today, newest == utcDay(Date().timeIntervalSince1970) { d.insert(today, at: 0) }
        return d
    }

    /// Yerel günün izi; önceki gün de oynatılır ki gece süren duruş bilinsin.
    static func track(localDay: Date) -> [Segment] {
        let cal = Calendar.current
        let from = cal.startOfDay(for: localDay)
        let to = cal.date(byAdding: .day, value: 1, to: from)!
        var days: [String] = []
        for h in stride(from: -24.0, through: 48, by: 12) {
            let d = utcDay(from.timeIntervalSince1970 + h * 3600)
            if !days.contains(d) { days.append(d) }
        }
        let events = events(days: days).filter { $0.t < to.timeIntervalSince1970 + 7200 }
        return GPX.clip(RawLog.replay(events).snapshot(), from: from.timeIntervalSince1970, to: to.timeIntervalSince1970)
    }

    /// Yerel günün ham dosyaları. Günlük UTC gününe göre bölündüğü için
    /// (Türkiye'de 03.00) bir gün iki dosyaya yayılabilir.
    static func rawFiles(localDay: Date) -> [URL] {
        let from = Calendar.current.startOfDay(for: localDay)
        let to = Calendar.current.date(byAdding: .day, value: 1, to: from)!.addingTimeInterval(-1)
        return Set([from, to].map { utcDay($0.timeIntervalSince1970) }).sorted().map { file(day: $0) }
            .filter { FileManager.default.fileExists(atPath: $0.path) }
    }

    /// Günün GPX dosyasını yazar; dosya ve mesafe (km) döner.
    static func exportGPX(localDay: Date) throws -> (URL, Double) {
        let day = localDay.formatted(Date.ISO8601FormatStyle(timeZone: .current).year().month().day())
        let url = gpx.appending(path: "GPXer-\(day).gpx")
        let track = track(localDay: localDay)
        try GPX.write(track, name: "GPXer \(day)").write(to: url, atomically: true, encoding: .utf8)
        return (url, track.distance / 1000)
    }
}
