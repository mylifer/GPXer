import Foundation
import Observation
import TrackerCore

/// Yer adları, notlar ve ulaşım türleri bilgisayarla iki yönlü eşitlenir.
/// Aktarma klasöründeki `GPXer-telefon/` içinde her cihaz kendi dosyasını yazar,
/// ötekilerinkini okur (ayrıntı: `TrackerCore/Sync.swift`).
@MainActor @Observable
final class PhoneSync {
    static let shared = PhoneSync()
    /// `.json` değil: masaüstünün klasör taraması bu dosyaları kayıt sanmasın.
    private nonisolated static let ext = "veri"
    private nonisolated static let own = "telefon.veri"

    private(set) var last: Date?
    private(set) var error: String?
    /// Bu klasörü izleyen masaüstü eşitlemeyi biliyor.
    private(set) var desktopReplaces = UserDefaults.standard.bool(forKey: "masaustuEslesti")
    /// Masaüstü süren günü de alıyor (0.9.54 ve sonrası).
    private(set) var desktopLive = UserDefaults.standard.bool(forKey: "masaustuCanli")
    @ObservationIgnored private var store = JSONStore<SharedDoc>("esitleme")
    @ObservationIgnored private var doc = SharedDoc()
    /// Saklanan damgalar yok (yeni telefon, silinip kurulan uygulama).
    @ObservationIgnored private var first = false
    @ObservationIgnored private var busy = false
    /// Eşitleme sürerken değişiklik oldu.
    @ObservationIgnored private var again = false
    @ObservationIgnored private var pending: Task<Void, Never>?

    private init() {}

    /// Değişiklikten birkaç saniye sonra eşitler (art arda değişiklikler birleşir).
    func soon() {
        pending?.cancel()
        pending = Task {
            try? await Task.sleep(for: .seconds(4))
            guard !Task.isCancelled else { return }
            // Süren eşitleme bu değişikliği görmemiş olabilir: bitince yinelenir.
            if busy { again = true } else { run() }
        }
    }

    func run() {
        if !store.loaded { doc = store.load() ?? SharedDoc(); first = store.fresh }
        guard store.loaded, AppData.shared.ready, Transfer.folder.isSet, !busy else { return }
        busy = true
        Task {
            defer {
                busy = false
                if again { again = false; soon() }
            }
            do {
                let start = first
                let others = try await Task.detached(priority: .utility) { try Self.read(all: start) }.value
                // Buradan yazmaya kadar araya kullanıcının değişikliği giremez.
                let before = doc
                exchange(others)
                if doc != before { store.save(doc) }
                first = false
                AppData.shared.synced()
                let out = doc
                try await Task.detached(priority: .utility) { try Self.write(out) }.value
                last = Date()
                error = nil
                routes()
            } catch { self.error = error.localizedDescription }
        }
    }

    /// `all`: ilk eşitleme. Bu telefonun önceki dosyası da okunur; okunamayan
    /// (henüz inmemiş) dosya varsa eskisinin üzerine yazmamak için beklenir.
    private nonisolated static func read(all: Bool) throws -> [SharedDoc] {
        try Transfer.folder.use { folder in
            let dir = folder.appending(path: "GPXer-telefon", directoryHint: .isDirectory)
            let names = (try? FileManager.default.contentsOfDirectory(atPath: dir.path)) ?? []
            return try names.compactMap { n in
                // Henüz inmemiş iCloud dosyası: ".ad.veri.icloud"
                let name = n.hasPrefix(".") && n.hasSuffix(".icloud") ? String(n.dropFirst().dropLast(7)) : n
                guard name.hasSuffix("." + ext), all || name != own else { return nil }
                let data = all ? try Coordinated.read(dir.appending(path: name)) : try? Coordinated.read(dir.appending(path: name))
                guard let d = data, let o = try? JSONDecoder().decode(SharedDoc.self, from: d), o.version <= SharedDoc.current else { return nil }
                return o
            }
        }
    }

    private nonisolated static func write(_ doc: SharedDoc) throws {
        let e = JSONEncoder()
        e.outputFormatting = .sortedKeys
        let d = try e.encode(doc)
        try Transfer.folder.use { folder in
            let dir = folder.appending(path: "GPXer-telefon", directoryHint: .isDirectory)
            let file = dir.appending(path: own)
            if (try? Coordinated.read(file)) == d { return }
            try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
            try Coordinated.write(d, to: file)
        }
    }

    private static func ms(_ t: Double) -> Int64 { Int64((t * 1000).rounded()) }

    private func merge(_ others: [SharedDoc]) {
        for o in others {
            SharedDoc.merge(&doc.places, o.places)
            SharedDoc.merge(&doc.notes, o.notes)
            SharedDoc.merge(&doc.modes, o.modes)
        }
    }

    private func local<T>(_ state: inout [String: Stamped<T>], _ known: [String: T], _ now: Int64) {
        if first { SharedDoc.adopt(&state, known, now: now) } else { SharedDoc.stamp(&state, known, now: now) }
    }

    private func exchange(_ others: [SharedDoc]) {
        let data = AppData.shared, now = Self.ms(Date().timeIntervalSince1970)
        if first { merge(others) }
        // Yereldekiler
        var places = Dictionary(data.places.map { ($0.id, $0) }, uniquingKeysWith: { a, _ in a })
        if data.lost.places { places.merge(SharedDoc.live(doc.places)) { a, _ in a } }
        local(&doc.places, places, now)
        var notes: [String: SharedNote] = [:], mine: [String: UserNote] = [:]
        for n in data.notes {
            var s = SharedNote(day: Transfer.shared.day(of: n.t), time: Self.ms(n.t), lat: n.lat, lon: n.lon, text: n.text, audio: n.audio)
            // Saat dilimi değişince eski notun günü değişmiş sayılmaz.
            if let old = doc.notes[s.key]?.v { s.day = old.day }
            notes[s.key] = s
            mine[s.key] = n
        }
        if data.lost.notes { notes.merge(SharedDoc.live(doc.notes)) { a, _ in a } }
        local(&doc.notes, notes, now)
        var modes: [String: SharedMode] = [:], fixes: [String: ModeFix] = [:]
        for f in data.fixes {
            let m = SharedMode(from: Self.ms(f.from), to: Self.ms(f.to), mode: f.mode)
            modes[m.key] = m
            fixes[m.key] = f
        }
        if data.lost.fixes { modes.merge(SharedDoc.live(doc.modes)) { a, _ in a } }
        local(&doc.modes, modes, now)

        merge(others)
        SharedDoc.stamp(&doc.places, SharedDoc.dropTwins(SharedDoc.live(doc.places)), now: now)

        // Yerele işlenir; sıra korunur, yeniler sona eklenir.
        var left = SharedDoc.live(doc.places)
        var newPlaces = data.places.compactMap { left.removeValue(forKey: $0.id) }
        newPlaces += left.values.sorted { $0.id < $1.id }

        var newNotes: [UserNote] = []
        for (k, s) in SharedDoc.live(doc.notes) {
            var n = mine[k] ?? UserNote(id: k, t: Double(s.time) / 1000, lat: s.lat, lon: s.lon, text: s.text, audio: s.audio)
            n.text = s.text
            n.audio = s.audio
            newNotes.append(n)
        }
        newNotes.sort { ($0.t, $0.id) < ($1.t, $1.id) }

        var newFixes: [ModeFix] = []
        for (k, m) in SharedDoc.live(doc.modes) {
            if let f = fixes[k], f.mode == m.mode { newFixes.append(f) } else { newFixes.append(ModeFix(from: Double(m.from) / 1000, to: Double(m.to) / 1000, mode: m.mode)) }
        }
        // Bilgisayarda kaldırılan tür, öğrenilen yoldan geri gelmez.
        data.clear(fixes.filter { k, f in doc.modes[k]?.v == nil && !newFixes.contains { min($0.to, f.to) - max($0.from, f.from) > 0.5 * (f.to - f.from) } }
            .map { Cleared(from: $0.value.from, to: $0.value.to) })
        // Sonuncu geçerli olduğundan öğrenilenler başta durur.
        newFixes.sort { a, b in (a.learned == true ? 0 : 1, a.from) < (b.learned == true ? 0 : 1, b.from) }
        let current = data.fixes.sorted { a, b in (a.learned == true ? 0 : 1, a.from) < (b.learned == true ? 0 : 1, b.from) }

        let kept = Set(newNotes.compactMap(\.audio))
        for a in data.notes.compactMap(\.audio) where !kept.contains(a) { try? FileManager.default.removeItem(at: AppData.audioFolder.appending(path: a)) }
        data.replace(places: newPlaces, notes: newNotes == data.notes.sorted { ($0.t, $0.id) < ($1.t, $1.id) } ? nil : newNotes, fixes: newFixes == current ? nil : newFixes)

        if !desktopLive, others.contains(where: { $0.live == true }) {
            desktopLive = true
            UserDefaults.standard.set(true, forKey: "masaustuCanli")
        }
        if !desktopReplaces, others.contains(where: { $0.replaces == true }) {
            // Notlar artık buradan gidiyor: dosyasında not olan günler notsuz yeniden yazılır.
            desktopReplaces = true
            UserDefaults.standard.set(true, forKey: "masaustuEslesti")
            for n in newNotes { Transfer.shared.changed(from: n.t, to: n.t) }
        }
    }

    /// Bilgisayarda düzeltilen yolculuğun yolu bulunur ki sonrakiler de tanınsın.
    private func routes() {
        let missing = AppData.shared.fixes.filter { $0.route == nil && $0.learned != true }.suffix(20)
        guard !missing.isEmpty else { return }
        let edits = AppData.shared.edits
        Task {
            for f in missing {
                let r = await Task.detached { LearnedRoute(LogStore.track(localDay: Date(timeIntervalSince1970: f.from), edits: edits), from: f.from, to: f.to) }.value
                if let r { AppData.shared.setRoute(r, for: f) }
            }
        }
    }
}
