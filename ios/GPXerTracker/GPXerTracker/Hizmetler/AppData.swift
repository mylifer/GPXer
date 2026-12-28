import Foundation
import Observation
import TrackerCore

/// Belgeler/veri/ altındaki bir JSON dosyası. Okunamayan dosyanın üzerine asla
/// yazılmaz: telefon açılıştan beri kilitliyse sonra yeniden denenir, bozuksa
/// kenara alınır.
struct JSONStore<T: Codable> {
    let url: URL
    private(set) var loaded = false
    /// Dosya yoktu ya da bozuktu.
    private(set) var fresh = false

    init(_ name: String) {
        url = LogStore.documents.appending(path: "veri/\(name).json")
    }

    mutating func load() -> T? {
        guard FileManager.default.fileExists(atPath: url.path) else { loaded = true; fresh = true; return nil }
        guard let d = try? Data(contentsOf: url) else { return nil }
        loaded = true
        if let v = try? JSONDecoder().decode(T.self, from: d) { return v }
        fresh = true
        try? FileManager.default.moveItem(at: url, to: url.appendingPathExtension("bozuk-\(Int(Date().timeIntervalSince1970))"))
        return nil
    }

    func save(_ v: T) {
        guard loaded, let d = try? JSONEncoder().encode(v) else { return }
        try? FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
        try? d.write(to: url, options: [.atomic, .completeFileProtectionUntilFirstUserAuthentication])
    }
}

/// Birkaç günün bir araya getirildiği gezi.
struct Journey: Codable, Equatable, Identifiable {
    var id = UUID().uuidString.lowercased()
    var name: String
    /// Yerel günler (ikisi de dahil).
    var from: String
    var to: String
}

/// Kullanıcının türünü kaldırdığı yolculuk: öğrenilen tür yeniden konmaz.
struct Cleared: Codable, Equatable, Sendable {
    var from: Double
    var to: Double
    func covers(_ f: ModeFix) -> Bool { min(to, f.to) - max(from, f.from) > 0.5 * (f.to - f.from) }
}

/// Kullanıcının verdiği bilgiler: yer adları, notlar, tür düzeltmeleri, gezilen ilçeler.
@MainActor @Observable
final class AppData {
    static let shared = AppData()

    private(set) var places: [NamedPlace] = []
    private(set) var notes: [UserNote] = []
    private(set) var fixes: [ModeFix] = []
    private(set) var edits: [TrackEdit] = []
    private(set) var journeys: [Journey] = []
    private(set) var cleared: [Cleared] = []
    private(set) var visited: Set<String> = []
    /// Ekranlarda gezilmiş sayılan ilçeler: yalnızca eldeki kayıtların gösterdikleri.
    /// `visited` hiç eksilmez; silinen ya da düzeltilen kaydın ilçesi orada kalır.
    var seen: Set<String> { History.shared.districts.union(Archive.shared.districts) }
    private(set) var districts: Districts?
    let airports: Airports?

    @ObservationIgnored private var placeStore = JSONStore<[NamedPlace]>("yerler")
    @ObservationIgnored private var noteStore = JSONStore<[UserNote]>("notlar")
    @ObservationIgnored private var fixStore = JSONStore<[ModeFix]>("turler")
    @ObservationIgnored private var editStore = JSONStore<[TrackEdit]>("duzeltmeler")
    @ObservationIgnored private var journeyStore = JSONStore<[Journey]>("geziler")
    @ObservationIgnored private var clearedStore = JSONStore<[Cleared]>("ogrenilmeyen")
    /// Dosyası bulunamayan listeler: ilk eşitlemede ortak listeden doldurulur,
    /// "hepsi silindi" sayılmaz.
    @ObservationIgnored private(set) var lost: (places: Bool, notes: Bool, fixes: Bool) = (false, false, false)
    @ObservationIgnored private var visitedStore = JSONStore<[String]>("ilceler")
    @ObservationIgnored private var seeded = false
    /// Telefonla gidilen ilçeler. Bildirim yalnızca buna bakar: bilgisayarın
    /// kayıtları da sayılsaydı eskiden gezilen yerde hiç bildirim gelmezdi.
    @ObservationIgnored private var phoneStore = JSONStore<[String]>("telefon-ilceleri")
    @ObservationIgnored private var watcher = DistrictWatcher(visited: [])
    @ObservationIgnored private var watching = false

    private init() {
        airports = Bundle.main.url(forResource: "havalimanlari", withExtension: "tsv").flatMap { try? String(contentsOf: $0, encoding: .utf8) }.map(Airports.init)
        reload()
        Task {
            districts = await Task.detached {
                Bundle.main.url(forResource: "tr-ilceler", withExtension: "geojson").flatMap { try? Data(contentsOf: $0) }.flatMap { try? Districts(geojson: $0) }
            }.value
            await seedVisited()
        }
    }

    /// Açılışta okunamamış dosyaları (kilitli telefon) yeniden dener.
    func reload() {
        if !placeStore.loaded { places = placeStore.load() ?? []; lost.places = placeStore.fresh }
        if !noteStore.loaded { notes = noteStore.load() ?? []; lost.notes = noteStore.fresh }
        if !fixStore.loaded { fixes = fixStore.load() ?? []; lost.fixes = fixStore.fresh }
        if !editStore.loaded { edits = editStore.load() ?? [] }
        if !journeyStore.loaded { journeys = journeyStore.load() ?? [] }
        if !clearedStore.loaded { cleared = clearedStore.load() ?? [] }
        if !visitedStore.loaded {
            let v = visitedStore.load()
            seeded = v != nil
            visited = Set(v ?? [])
        }
        if !phoneStore.loaded {
            let v = phoneStore.load()
            watching = v != nil
            watcher.add(v ?? [])
        }
    }

    /// Bütün dosyalar okundu mu; okunmadan eşitlenirse her şey silinmiş sanılır.
    var ready: Bool { placeStore.loaded && noteStore.loaded && fixStore.loaded && editStore.loaded && journeyStore.loaded && clearedStore.loaded }

    /// Eşitleme ya da yedekten dönüş: listelerin tamamı değişir.
    func replace(places p: [NamedPlace]? = nil, notes n: [UserNote]? = nil, fixes f: [ModeFix]? = nil) {
        if let p, p != places { places = p; placeStore.save(p) }
        if let n, n != notes { notes = n; noteStore.save(n) }
        if let f, f != fixes { fixes = f; fixStore.save(f) }
    }

    /// Eşitleme bitti: listeler artık ortak listeyle aynıdır.
    func synced() { lost = (false, false, false) }

    /// Yedekten dönüş: eksikler eklenir, yereldekiler kalır. Okunamayan dosyada `false`.
    func restore(_ name: String, _ d: Data) -> Bool {
        let j = JSONDecoder()
        do {
            switch name {
            case "yerler": places = BackupMerge.list(places, try j.decode([NamedPlace].self, from: d)); placeStore.save(places)
            case "notlar": notes = BackupMerge.list(notes, try j.decode([UserNote].self, from: d)); noteStore.save(notes)
            case "geziler": journeys = BackupMerge.list(journeys, try j.decode([Journey].self, from: d)); journeyStore.save(journeys)
            case "ilceler":
                let v = try j.decode([String].self, from: d)
                seeded = true
                addVisited(v)
            case "duzeltmeler":
                let had = Set(edits.map(\.id))
                edits = BackupMerge.list(edits, try j.decode([TrackEdit].self, from: d))
                editStore.save(edits)
                for e in edits where !had.contains(e.id) { editChanged(e) }
            case "turler":
                let v = try j.decode([ModeFix].self, from: d)
                fixes = v.filter { x in !fixes.contains { $0.from < x.to && $0.to > x.from } } + fixes
                fixStore.save(fixes)
            default: break
            }
            return true
        } catch { return false }
    }

    // MARK: İz düzeltmeleri

    func add(_ e: TrackEdit) { edits.append(e); editStore.save(edits); editChanged(e) }
    func remove(_ e: TrackEdit) { edits.removeAll { $0.id == e.id }; editStore.save(edits); editChanged(e) }

    func edits(from: Double, to: Double) -> [TrackEdit] { edits.filter { $0.to > from && $0.from < to }.sorted { $0.made < $1.made } }

    private func editChanged(_ e: TrackEdit) { Transfer.shared.changed(from: e.from, to: e.to) }

    // MARK: Geziler

    func save(_ j: Journey) {
        if let i = journeys.firstIndex(where: { $0.id == j.id }) { journeys[i] = j } else { journeys.append(j) }
        journeyStore.save(journeys)
    }

    func delete(_ j: Journey) { journeys.removeAll { $0.id == j.id }; journeyStore.save(journeys) }

    // MARK: Yerler

    func save(_ p: NamedPlace) {
        if let i = places.firstIndex(where: { $0.id == p.id }) { places[i] = p } else { places.append(p) }
        placeStore.save(places)
        PhoneSync.shared.soon()
    }

    func delete(_ p: NamedPlace) {
        places.removeAll { $0.id == p.id }
        placeStore.save(places)
        PhoneSync.shared.soon()
    }

    func place(at lat: Double, _ lon: Double) -> NamedPlace? {
        places.filter { $0.contains(lat, lon) }.min { meters($0.lat, $0.lon, lat, lon) < meters($1.lat, $1.lon, lat, lon) }
    }

    /// Verilen ad, yoksa ilçe. Çevrimdışıdır; konum hiçbir yere sorulmaz.
    func name(at lat: Double, _ lon: Double) -> String {
        place(at: lat, lon)?.name ?? districts?.nearestName(lat: lat, lon: lon) ?? "Duruş"
    }

    // MARK: Notlar

    func save(_ n: UserNote) {
        if let i = notes.firstIndex(where: { $0.id == n.id }) {
            // Silinen ya da yeniden kaydedilen sesin eskisi yerde kalmasın.
            if let a = notes[i].audio, a != n.audio { Self.removeAudio(a) }
            notes[i] = n
        } else { notes.append(n) }
        noteStore.save(notes)
        PhoneSync.shared.soon()
    }

    func delete(_ n: UserNote) {
        let sounds = Set((notes.filter { $0.id == n.id } + [n]).compactMap(\.audio))
        notes.removeAll { $0.id == n.id }
        noteStore.save(notes)
        PhoneSync.shared.soon()
        sounds.forEach(Self.removeAudio)
    }

    static func removeAudio(_ name: String) {
        try? FileManager.default.removeItem(at: audioFolder.appending(path: name))
    }

    func notes(from: Double, to: Double) -> [UserNote] { notes.filter { $0.t >= from && $0.t < to }.sorted { $0.t < $1.t } }

    nonisolated static let audioFolder = LogStore.documents.appending(path: "notlar", directoryHint: .isDirectory)

    // MARK: Ulaşım türü

    /// Kullanıcının düzelttiği yollar; aynı yoldan sonraki yolculuklar bu türü alır.
    var learned: [ModeFix] { fixes.filter { $0.route != nil && $0.learned != true } }

    func setMode(_ m: TravelMode?, from: Double, to: Double, track: [Segment]) {
        // Öğrenilenler yeni düzeltmeye göre baştan bulunur (bkz. History).
        fixes.removeAll { $0.learned == true || min($0.to, to) - max($0.from, from) > 0.5 * min($0.to - $0.from, to - from) }
        cleared.removeAll { min($0.to, to) - max($0.from, from) > 0.5 * min($0.to - $0.from, to - from) }
        if m == nil { cleared.append(Cleared(from: from, to: to)) }
        clearedStore.save(cleared)
        if let m { fixes.append(ModeFix(from: from, to: to, mode: m, route: LearnedRoute(track, from: from, to: to))) }
        fixStore.save(fixes)
        PhoneSync.shared.soon()
        History.shared.refresh()
    }

    /// Öğrenilen yollardan bulunan türler (geçmiş günler dahil).
    func learn(_ found: [ModeFix]) {
        let new = found.filter { f in !cleared.contains { $0.covers(f) } && !fixes.contains { min($0.to, f.to) - max($0.from, f.from) > 0.5 * (f.to - f.from) } }
        guard !new.isEmpty else { return }
        fixes.insert(contentsOf: new, at: 0)
        fixStore.save(fixes)
        PhoneSync.shared.soon()
    }

    /// Türü masaüstünde kaldırılan yolculuklar.
    func clear(_ list: [Cleared]) {
        let new = list.filter { !cleared.contains($0) }
        guard !new.isEmpty else { return }
        cleared += new
        clearedStore.save(cleared)
    }

    /// Masaüstünde düzeltilen yolculuğun yolu sonradan bulunur.
    func setRoute(_ r: LearnedRoute, for f: ModeFix) {
        guard let i = fixes.firstIndex(where: { $0.from == f.from && $0.to == f.to && $0.route == nil }) else { return }
        fixes[i].route = r
        fixStore.save(fixes)
    }

    // MARK: İlçeler

    func passed(lat: Double, lon: Double) {
        guard watching, let districts, let new = watcher.visit(lat: lat, lon: lon, in: districts) else { return }
        phoneStore.save(watcher.visited.sorted())
        let known = !visited.insert(new).inserted
        if !known, seeded { visitedStore.save(visited.sorted()) }
        Alerts.newDistrict(new, known: known, last: known ? ArchiveRecord.last(in: new, Archive.shared.records) : nil)
    }

    /// Telefonun günlerinde geçilen ilçeler bilinir sayılır. Bugünküler yalnızca ilk
    /// seferde katılır: sonra katılsalardı az önce girilen ilçe bildirilmeden bilinirdi.
    func phoneDistricts(past: Set<String>, today: Set<String>) {
        guard phoneStore.loaded else { return }
        let more = watching ? past : past.union(today)
        if seeded { addVisited(more) }
        // Hiç kayıt yoksa ilk görülen ilçe başlangıç sayılır, sonra bildirilir.
        guard !more.isSubset(of: watcher.visited) else { return }
        watching = true
        watcher.add(more)
        phoneStore.save(watcher.visited.sorted())
    }

    func addVisited(_ names: some Sequence<String>) {
        let before = visited.count
        visited.formUnion(names)
        if visited.count != before { visitedStore.save(visited.sorted()) }
    }

    /// İlk kurulumda kayıtlı günlerde gezilenler gezilmiş sayılır.
    private func seedVisited() async {
        guard !seeded, visitedStore.loaded, let districts else { return }
        let found = await Task.detached {
            var s = Set<String>()
            for d in LogStore.localDays().compactMap(LogStore.date) {
                let track = LogStore.track(localDay: d)
                s.formUnion(DaySummary(day: "", items: DayFlow.items(track), track: track, districts: districts).districts)
            }
            return s
        }.value
        guard !found.isEmpty else { return }
        seeded = true
        visited.formUnion(found)
        visitedStore.save(visited.sorted())
    }

    func retrySeed() { Task { await seedVisited() } }
}
