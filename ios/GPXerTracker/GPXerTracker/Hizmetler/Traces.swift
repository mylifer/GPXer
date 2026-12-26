import Foundation
import Observation
import TrackerCore

/// Bilgisayar kayıtlarının durakları ve en yüksek yerleri (`Trace`). Saat ve
/// rakım yalnızca dosyada yazar: her dosya bir kez okunur, sonucu saklanır.
/// Yalnızca bunu gösteren ekran açılınca başlar; uygulama öndeyken, sırayla ve
/// arada bekleyerek sürer.
@MainActor @Observable
final class Traces {
    static let shared = Traces()

    private struct Entry: Codable, Sendable { var stamp: String; var trace: Trace }

    private(set) var list: [String: Trace] = [:]
    /// Okunanlar çoğaldıkça artar.
    private(set) var edition = 0
    /// Okunacak dosya sayısı.
    private(set) var left = 0
    @ObservationIgnored private var saved: [String: Entry]?
    @ObservationIgnored private var busy = false
    @ObservationIgnored private var again = false
    /// Yalnızca yollar değil, bütün dosyalar (rakım için) istendi.
    @ObservationIgnored private var all = false
    /// Bu açılışta ulaşılamayan dosyalar yeniden beklenmez; arşiv değişince denenir.
    @ObservationIgnored private var failed = Set<String>()
    @ObservationIgnored private var last = -1

    private nonisolated static let file = URL.cachesDirectory.appending(path: "duraklar\(Trace.rule).json")

    private init() {}

    /// - Parameter all: `false`: yalnızca birden çok şehre değen uzun kayıtlar
    func load(all: Bool) {
        self.all = self.all || all
        guard !busy else { again = true; return }
        busy = true
        Task {
            if saved == nil {
                saved = await Task.detached(priority: .userInitiated) { (try? Data(contentsOf: Self.file)).flatMap { try? JSONDecoder().decode([String: Entry].self, from: $0) } ?? [:] }.value
            }
            repeat {
                again = false
                await run()
            } while again
            busy = false
        }
    }

    private func run() async {
        let archive = Archive.shared, records = archive.records, all = all
        if last != archive.edition { last = archive.edition; failed = [] }
        var known = saved ?? [:]
        // Değişen dosyanın eskiden okunanı geçersizdir.
        list = known.filter { $0.value.stamp == archive.stamp($0.key) }.mapValues(\.trace)
        edition += 1
        let have = Set(list.keys).union(failed)
        let queue = await Task.detached(priority: .utility) { () -> [String] in
            let rest = records.filter { !have.contains($0.id) }, roads = rest.filter(Road.needsFile)
            guard all else { return roads.map(\.id) }
            let first = Set(roads.map(\.id))
            return roads.map(\.id) + rest.filter { !first.contains($0.id) }.sorted { $0.total > $1.total }.map(\.id)
        }.value
        guard !queue.isEmpty else { return }
        var new: [String: Trace] = [:], told = Date(), kept = Date(), read = 0
        left = queue.count
        @MainActor func publish() {
            guard !new.isEmpty else { return }
            list.merge(new) { $1 }
            edition += 1
            new = [:]
            told = Date()
        }
        for (i, id) in queue.enumerated() {
            // Arkadayken okunmaz, arşiv değiştiyse sıra yeniden kurulur: kalanı ekran yeniden açılınca sürer.
            guard archive.active, !again, let stamp = archive.stamp(id) else { if archive.active, !again { continue }; break }
            if let t = await archive.trace(id) {
                new[id] = t
                known[id] = Entry(stamp: stamp, trace: t)
                read += 1
            } else { failed.insert(id) }
            // Her yayında ekran yeniden hesaplar: seyrek yapılır.
            if Date().timeIntervalSince(told) > 8 { publish(); left = queue.count - i - 1 }
            if Date().timeIntervalSince(kept) > 30, read > 0 { kept = Date(); read = 0; saved = known; await Self.save(known) }
            try? await Task.sleep(for: .milliseconds(20))
        }
        publish()
        left = 0
        saved = known
        if read > 0 { await Self.save(known) }
    }

    private nonisolated static func save(_ e: [String: Entry]) async {
        await Task.detached(priority: .utility) { if let d = try? JSONEncoder().encode(e) { try? d.write(to: file, options: .atomic) } }.value
    }

    /// Ekranın altında: neyin beklendiği.
    var note: String? { left > 0 ? "Bilgisayar kayıtlarına bir kez bakılıyor, \(left.formatted()) dosya kaldı…" : nil }
}
