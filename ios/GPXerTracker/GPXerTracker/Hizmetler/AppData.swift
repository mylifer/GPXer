import Foundation
import Observation
import TrackerCore

/// Belgeler/veri/ altındaki bir JSON dosyası. Okunamayan dosyanın üzerine asla
/// yazılmaz: telefon açılıştan beri kilitliyse sonra yeniden denenir, bozuksa
/// kenara alınır.
struct JSONStore<T: Codable> {
    let url: URL
    private(set) var loaded = false

    init(_ name: String) {
        url = LogStore.documents.appending(path: "veri/\(name).json")
    }

    mutating func load() -> T? {
        guard FileManager.default.fileExists(atPath: url.path) else { loaded = true; return nil }
        guard let d = try? Data(contentsOf: url) else { return nil }
        loaded = true
        if let v = try? JSONDecoder().decode(T.self, from: d) { return v }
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

/// Kullanıcının verdiği bilgiler: yer adları, notlar, tür düzeltmeleri, gezilen ilçeler.
@MainActor @Observable
final class AppData {
    static let shared = AppData()

    private(set) var places: [NamedPlace] = []
    private(set) var notes: [UserNote] = []
    private(set) var fixes: [ModeFix] = []
    private(set) var edits: [TrackEdit] = []
    private(set) var journeys: [Journey] = []
    private(set) var visited: Set<String> = []
    private(set) var districts: Districts?
    let airports: Airports?

    @ObservationIgnored private var placeStore = JSONStore<[NamedPlace]>("yerler")
    @ObservationIgnored private var noteStore = JSONStore<[UserNote]>("notlar")
    @ObservationIgnored private var fixStore = JSONStore<[ModeFix]>("turler")
    @ObservationIgnored private var editStore = JSONStore<[TrackEdit]>("duzeltmeler")
    @ObservationIgnored private var journeyStore = JSONStore<[Journey]>("geziler")
    @ObservationIgnored private var visitedStore = JSONStore<[String]>("ilceler")
    @ObservationIgnored private var watcher = DistrictWatcher(visited: [])
    @ObservationIgnored private var seeded = false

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
        if !placeStore.loaded { places = placeStore.load() ?? [] }
        if !noteStore.loaded { notes = noteStore.load() ?? [] }
        if !fixStore.loaded { fixes = fixStore.load() ?? [] }
        if !editStore.loaded { edits = editStore.load() ?? [] }
        if !journeyStore.loaded { journeys = journeyStore.load() ?? [] }
        if !visitedStore.loaded {
            let v = visitedStore.load()
            seeded = v != nil
            visited = Set(v ?? [])
            watcher.add(visited)
        }
    }

    /// Bütün dosyalar okundu mu; okunmadan eşitlenirse her şey silinmiş sanılır.
    var ready: Bool { placeStore.loaded && noteStore.loaded && fixStore.loaded && editStore.loaded && journeyStore.loaded }

    /// Eşitleme ya da yedekten dönüş: listelerin tamamı değişir.
    func replace(places p: [NamedPlace]? = nil, notes n: [UserNote]? = nil, fixes f: [ModeFix]? = nil) {
        if let p, p != places { places = p; placeStore.save(p) }
        if let n, n != notes { notes = n; noteStore.save(n) }
        if let f, f != fixes { fixes = f; fixStore.save(f) }
    }

    /// Yedekten dönüş: eksikler eklenir, yereldekiler kalır.
    func restore(_ name: String, _ d: Data) {
        let j = JSONDecoder()
        switch name {
        case "yerler": if let v = try? j.decode([NamedPlace].self, from: d) { places = BackupMerge.list(places, v); placeStore.save(places) }
        case "notlar": if let v = try? j.decode([UserNote].self, from: d) { notes = BackupMerge.list(notes, v); noteStore.save(notes) }
        case "duzeltmeler": if let v = try? j.decode([TrackEdit].self, from: d) { edits = BackupMerge.list(edits, v); editStore.save(edits) }
        case "geziler": if let v = try? j.decode([Journey].self, from: d) { journeys = BackupMerge.list(journeys, v); journeyStore.save(journeys) }
        case "ilceler": if let v = try? j.decode([String].self, from: d) { seeded = true; addVisited(v) }
        case "turler":
            guard let v = try? j.decode([ModeFix].self, from: d) else { return }
            fixes = v.filter { x in !fixes.contains { $0.from < x.to && $0.to > x.from } } + fixes
            fixStore.save(fixes)
        default: break
        }
    }

    // MARK: İz düzeltmeleri

    func add(_ e: TrackEdit) { edits.append(e); editStore.save(edits); editChanged(e) }
    func remove(_ e: TrackEdit) { edits.removeAll { $0.id == e.id }; editStore.save(edits); editChanged(e) }

    func edits(from: Double, to: Double) -> [TrackEdit] { edits.filter { $0.to > from && $0.from < to }.sorted { $0.made < $1.made } }

    private func editChanged(_ e: TrackEdit) {
        var t = e.from
        while t < e.to + 86_400 {
            let day = LogStore.dayName(Date(timeIntervalSince1970: min(t, e.to)))
            Transfer.shared.changed(day)
            t += 86_400
        }
    }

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
        if let i = notes.firstIndex(where: { $0.id == n.id }) { notes[i] = n } else { notes.append(n) }
        noteStore.save(notes)
        PhoneSync.shared.soon()
    }

    func delete(_ n: UserNote) {
        notes.removeAll { $0.id == n.id }
        noteStore.save(notes)
        PhoneSync.shared.soon()
        if let a = n.audio { try? FileManager.default.removeItem(at: Self.audioFolder.appending(path: a)) }
    }

    func notes(from: Double, to: Double) -> [UserNote] { notes.filter { $0.t >= from && $0.t < to }.sorted { $0.t < $1.t } }

    nonisolated static let audioFolder = LogStore.documents.appending(path: "notlar", directoryHint: .isDirectory)

    // MARK: Ulaşım türü

    /// Kullanıcının düzelttiği yollar; aynı yoldan sonraki yolculuklar bu türü alır.
    var learned: [ModeFix] { fixes.filter { $0.route != nil && $0.learned != true } }

    func setMode(_ m: TravelMode?, from: Double, to: Double, track: [Segment]) {
        // Öğrenilenler yeni düzeltmeye göre baştan bulunur (bkz. History).
        fixes.removeAll { $0.learned == true || min($0.to, to) - max($0.from, from) > 0.5 * min($0.to - $0.from, to - from) }
        if let m { fixes.append(ModeFix(from: from, to: to, mode: m, route: LearnedRoute(track, from: from, to: to))) }
        fixStore.save(fixes)
        PhoneSync.shared.soon()
        History.shared.refresh()
    }

    /// Öğrenilen yollardan bulunan türler (geçmiş günler dahil).
    func learn(_ found: [ModeFix]) {
        let new = found.filter { f in !fixes.contains { min($0.to, f.to) - max($0.from, f.from) > 0.5 * (f.to - f.from) } }
        guard !new.isEmpty else { return }
        fixes.insert(contentsOf: new, at: 0)
        fixStore.save(fixes)
        PhoneSync.shared.soon()
    }

    /// Masaüstünde düzeltilen yolculuğun yolu sonradan bulunur.
    func setRoute(_ r: LearnedRoute, for f: ModeFix) {
        guard let i = fixes.firstIndex(where: { $0.from == f.from && $0.to == f.to && $0.route == nil }) else { return }
        fixes[i].route = r
        fixStore.save(fixes)
    }

    // MARK: İlçeler

    func passed(lat: Double, lon: Double) {
        guard seeded, let districts, let new = watcher.visit(lat: lat, lon: lon, in: districts) else { return }
        visited.insert(new)
        visitedStore.save(visited.sorted())
        Alerts.newDistrict(new)
    }

    func addVisited(_ names: some Sequence<String>) {
        let before = visited.count
        visited.formUnion(names)
        watcher.add(visited)
        if visited.count != before { visitedStore.save(visited.sorted()) }
    }

    /// İlk kurulumda kayıtlı günlerde gezilenler bilinir sayılır; ev her gün
    /// "yeni ilçe" diye bildirilmez.
    private func seedVisited() async {
        guard !seeded, visitedStore.loaded, let districts else { return }
        let found = await Task.detached {
            var s = Set<String>()
            for d in LogStore.localDays().compactMap(LogStore.date) {
                for p in LogStore.track(localDay: d).flatMap(\.points) { if let n = districts.name(lat: p.lat, lon: p.lon) { s.insert(n) } }
            }
            return s
        }.value
        // Hiç kayıt yoksa ilk görülen ilçe başlangıç sayılır, sonra bildirilir.
        guard !found.isEmpty else { return }
        seeded = true
        visited.formUnion(found)
        watcher.add(visited)
        visitedStore.save(visited.sorted())
    }

    func retrySeed() { Task { await seedVisited() } }
}
