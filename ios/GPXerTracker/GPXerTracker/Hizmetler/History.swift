import Foundation
import Observation
import TrackerCore

/// Bütün günlerin özeti: haftalık/aylık döküm, yerler ve arama bundan okur.
/// Özetler önbellektedir; yalnızca değişen gün yeniden hesaplanır.
@MainActor @Observable
final class History {
    static let shared = History()

    /// Yeniden eskiye.
    private(set) var days: [DaySummary] = []
    /// Gün → haritada çizilecek sade çizgiler.
    private(set) var lines: [String: [[Double]]] = [:]
    /// Aynı çizgilerin uçuşsuz olanları: gidilen yerler bunlardan sayılır.
    private(set) var ground: [String: [[Double]]] = [:]
    /// Bitmiş günlerin denetimi (bkz. `TrackAudit`).
    private(set) var audits: [String: TrackAudit] = [:]
    private(set) var loading = true
    private(set) var districts: Set<String> = []
    /// Herhangi bir gün değişince artar; ekranlar yeniden hesaplamak için buna bakar.
    private(set) var edition = 0
    /// Yalnızca geçmiş bir gün değişince ya da yeni gün başlayınca artar: ağır
    /// ekranlar bugün yürüdükçe baştan hesaplanmasın.
    private(set) var past = 0
    @ObservationIgnored private var collected: (edition: Int, named: [NamedPlace], list: [PlaceVisits])?
    @ObservationIgnored private var cache: [String: Entry]?
    @ObservationIgnored private var busy = false
    @ObservationIgnored private var again = false

    private struct Entry: Codable, Sendable { var key: String; var day: DaySummary; var lines: PackedLines; var air: [Int]?; var audit: TrackAudit? }
    private nonisolated static let file = URL.cachesDirectory.appending(path: "ozetler.json")

    private init() {}

    func refresh() {
        guard !busy else { again = true; return }
        busy = true
        Task {
            // İlçe sınırları açılışta arka planda okunur.
            for _ in 0..<100 where AppData.shared.districts == nil { try? await Task.sleep(for: .milliseconds(200)) }
            repeat {
                again = false
                await compute()
            } while again
            busy = false
            loading = false
        }
    }

    private func compute() async {
        let data = AppData.shared, old = cache
        let fixes = data.fixes, edits = data.edits, learned = data.learned, airports = data.airports, districts = data.districts, cleared = data.cleared
        let r = await Task.detached(priority: .utility) { () -> (cache: [String: Entry], found: [ModeFix]) in
            let old = old ?? ((try? Data(contentsOf: Self.file)).flatMap { try? JSONDecoder().decode([String: Entry].self, from: $0) } ?? [:])
            // Öğrenilen yollar değişince bütün günlere yeniden bakılır.
            let routes = learned.map { "\($0.from)\($0.mode.rawValue)" }.joined()
            var out: [String: Entry] = [:], found: [ModeFix] = [], changed = false
            for name in LogStore.localDays() {
                guard let d = LogStore.date(name) else { continue }
                let (from, to) = LogStore.dayRange(d)
                let myFixes = fixes.filter { $0.to > from && $0.from < to }, myEdits = edits.filter { $0.to > from && $0.from < to }
                let mine = cleared.filter { $0.to > from && $0.from < to }
                let key = "9|\(LogStore.stamp(localDay: d))|\(myEdits.map(\.id))|\(myFixes.map { "\($0.from)\($0.mode.rawValue)" })|\(routes)|\(mine.map(\.from))|\(districts != nil)"
                // Eski özetlerde uçuşun iki ucu yoktur: yalnızca o günler yeniden hesaplanır.
                if let o = old[name], o.key == key, !o.day.trips.contains(where: { $0.mode == .flight && $0.ends == nil }) { out[name] = o; continue }
                changed = true
                autoreleasepool {
                    let track = LogStore.track(localDay: d, edits: myEdits)
                    let more = DayFlow.learn(track, fixes: myFixes, learned: learned).filter { f in !mine.contains { $0.covers(f) } }
                    // Süren günün yolculuğu bitmemiş olabilir: kaydedilmez.
                    if to < Date().timeIntervalSince1970 { found += more }
                    let items = DayFlow.items(track, fixes: more + myFixes, airports: airports)
                    let day = DaySummary(day: name, items: items, track: track, districts: districts)
                    let drawn = track.simpleLines(flights: day.trips.filter { $0.mode == .flight }.map { ($0.from, $0.to) })
                    out[name] = Entry(key: key, day: day, lines: PackedLines(drawn.lines), air: drawn.air.isEmpty ? nil : drawn.air,
                                      // Süren gün bitince bir kez denetlenir.
                                      audit: to < Date().timeIntervalSince1970 ? LogStore.audit(localDay: d) : nil)
                }
            }
            if changed || out.count != old.count, let d = try? JSONEncoder().encode(out) { try? d.write(to: Self.file, options: .atomic) }
            return (out, found)
        }.value
        cache = r.cache
        let checked = r.cache.compactMapValues(\.audit)
        if checked != audits { audits = checked }
        let list = r.cache.values.map(\.day).sorted { $0.day > $1.day }
        let drawn = r.cache.mapValues(\.lines.parts), today = LogStore.dayName(Date())
        let newDays = list != days, newLines = drawn != lines
        if newDays || newLines {
            // Sayaçlar en sonda artar: bakan ekran günleri ve izleri birlikte yeni görür.
            let older = drawn.count != lines.count || drawn.contains { $0.key != today && lines[$0.key] != $0.value }
                || list.count != days.count || zip(list, days).contains { $0 != $1 && $0.day != today }
            let first = days.isEmpty
            if newDays {
                days = list
                self.districts = Set(list.flatMap(\.districts))
            }
            if newLines {
                lines = drawn
                ground = r.cache.mapValues { e in e.air.map { air in e.lines.parts.enumerated().filter { !air.contains($0.offset) }.map(\.element) } ?? e.lines.parts }
            }
            edition += 1
            if older { past += 1 }
            if first { Recorder.shared.live(again: true) }
        }
        data.phoneDistricts(past: Set(list.filter { $0.day != today }.flatMap(\.districts)), today: Set(list.filter { $0.day == today }.flatMap(\.districts)))
        data.learn(r.found)
    }

    /// Ziyaretler yer adlarına bağlıdır; ad değişince yeniden toplanır.
    /// Aynı ekran birkaç kez sorar: değişmedikçe yeniden toplanmaz.
    var places: [PlaceVisits] {
        let named = AppData.shared.places, days = days
        if let c = collected, c.edition == edition, c.named == named { return c.list }
        let list = PlaceVisits.collect(days, places: named)
        collected = (edition, named, list)
        return list
    }
}
