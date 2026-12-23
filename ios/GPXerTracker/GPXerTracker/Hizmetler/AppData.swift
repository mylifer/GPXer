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

/// Kullanıcının verdiği bilgiler: yer adları, notlar, tür düzeltmeleri, gezilen ilçeler.
@MainActor @Observable
final class AppData {
    static let shared = AppData()

    private(set) var places: [NamedPlace] = []
    private(set) var notes: [UserNote] = []
    private(set) var fixes: [ModeFix] = []
    private(set) var visited: Set<String> = []
    private(set) var districts: Districts?
    let airports: Airports?

    @ObservationIgnored private var placeStore = JSONStore<[NamedPlace]>("yerler")
    @ObservationIgnored private var noteStore = JSONStore<[UserNote]>("notlar")
    @ObservationIgnored private var fixStore = JSONStore<[ModeFix]>("turler")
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
        if !visitedStore.loaded {
            let v = visitedStore.load()
            seeded = v != nil
            visited = Set(v ?? [])
            watcher.add(visited)
        }
    }

    // MARK: Yerler

    func save(_ p: NamedPlace) {
        if let i = places.firstIndex(where: { $0.id == p.id }) { places[i] = p } else { places.append(p) }
        placeStore.save(places)
    }

    func delete(_ p: NamedPlace) {
        places.removeAll { $0.id == p.id }
        placeStore.save(places)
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
    }

    func delete(_ n: UserNote) {
        notes.removeAll { $0.id == n.id }
        noteStore.save(notes)
        if let a = n.audio { try? FileManager.default.removeItem(at: Self.audioFolder.appending(path: a)) }
    }

    func notes(from: Double, to: Double) -> [UserNote] { notes.filter { $0.t >= from && $0.t < to }.sorted { $0.t < $1.t } }

    nonisolated static let audioFolder = LogStore.documents.appending(path: "notlar", directoryHint: .isDirectory)

    // MARK: Ulaşım türü

    func setMode(_ m: TravelMode?, from: Double, to: Double) {
        fixes.removeAll { min($0.to, to) - max($0.from, from) > 0.5 * min($0.to - $0.from, to - from) }
        if let m { fixes.append(ModeFix(from: from, to: to, mode: m)) }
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
