import CoreLocation
import HealthKit
import Observation
import TrackerCore

/// Sağlık'taki eski yürüyüş, koşu ve bisiklet rotaları. Her antrenmana bir kez
/// bakılır, rotası telefonda dosya olarak saklanır; hiçbir şey telefondan çıkmaz.
/// Kullanıcı açmadıkça çalışmaz, yalnızca uygulama öndeyken ve teker teker okur.
@MainActor @Observable
final class HealthRoutes {
    static let shared = HealthRoutes()

    private(set) var enabled = UserDefaults.standard.bool(forKey: "saglikGecmis")
    /// Okunan bütün rotalar; geçmişe hangilerinin katılacağını `Archive` seçer.
    private(set) var records: [ArchiveRecord] = []
    private(set) var progress: (done: Int, total: Int)?
    private(set) var error: String?
    @ObservationIgnored private var saved: Saved?
    @ObservationIgnored private var last: Date?
    @ObservationIgnored private let store = HKHealthStore()

    private struct Saved: Codable, Sendable {
        var records: [String: ArchiveRecord] = [:]
        /// Bir daha bakılmayacak antrenmanlar.
        var checked: Set<String> = []
    }

    private struct Found: Sendable { var record: ArchiveRecord? }

    private nonisolated static let folder = URL.applicationSupportDirectory.appending(path: HealthRoute.folder, directoryHint: .isDirectory)
    private nonisolated static let file = URL.applicationSupportDirectory.appending(path: "saglik.json")
    nonisolated static func url(_ id: String) -> URL { URL.applicationSupportDirectory.appending(path: id) }

    private init() {}

    func turn(_ on: Bool) async {
        error = nil
        if on {
            guard HKHealthStore.isHealthDataAvailable() else { error = "Bu aygıtta Sağlık yok."; return }
            do { try await store.requestAuthorization(toShare: [], read: [.workoutType(), HKSeriesType.workoutRoute()]) } catch { self.error = error.localizedDescription; return }
        }
        enabled = on
        UserDefaults.standard.set(on, forKey: "saglikGecmis")
        if on { last = nil; refresh() } else {
            // Yalnızca telefondaki kopyalar silinir; Sağlık'takiler durur.
            saved = nil
            records = []
            try? FileManager.default.removeItem(at: Self.folder)
            try? FileManager.default.removeItem(at: Self.file)
            await Archive.shared.healthChanged()
        }
    }

    /// Eldeki rotalar; açılışta arşivle birlikte okunur.
    func load() async {
        guard enabled, saved == nil else { return }
        let s = await Task.detached(priority: .userInitiated) { (try? Data(contentsOf: Self.file)).flatMap { try? JSONDecoder().decode(Saved.self, from: $0) } ?? Saved() }.value
        guard enabled, saved == nil else { return }
        saved = s
        records = Array(s.records.values)
    }

    /// Uygulamaya dönünce. Yeni antrenman için günde birkaç kez bakmak yeter.
    func refresh() {
        guard enabled, progress == nil, last.map({ Date().timeIntervalSince($0) > 6 * 3600 }) ?? true else { return }
        progress = (0, 0)
        Task {
            await Archive.shared.ready()
            await load()
            // İlçe sınırları açılışta arka planda okunur; onlarsız ilçeler boş kalırdı.
            for _ in 0..<100 where AppData.shared.districts == nil { try? await Task.sleep(for: .milliseconds(200)) }
            await run()
            progress = nil
        }
    }

    private func run() async {
        guard var s = saved else { return }
        let districts = AppData.shared.districts, store = store
        var told = Date(), new = 0
        func publish(_ s: Saved) async {
            guard enabled else { return }
            saved = s
            records = Array(s.records.values)
            await Self.save(s)
            await Archive.shared.healthChanged()
            new = 0
            told = Date()
        }
        // Listesi kaybolmuş dosyalar (yarıda kapanma) yeniden okunur.
        let have = Set(s.records.keys)
        let lost = await Task.detached(priority: .utility) { () -> [String] in
            let names: [String] = (try? FileManager.default.contentsOfDirectory(atPath: Self.folder.path)) ?? []
            return names.filter { $0.hasSuffix(".gpx") }.map { HealthRoute.folder + $0 }.filter { !have.contains($0) }
        }.value
        for id in lost { if let r = await Self.record(id, districts) { s.records[id] = r; new += 1 } }
        if new > 0 { await publish(s) }

        let query = HKSampleQueryDescriptor<HKWorkout>(predicates: [HKSamplePredicate<HKWorkout>.workout()], sortDescriptors: [SortDescriptor(\HKWorkout.startDate, order: .reverse)])
        guard let all: [HKWorkout] = try? await query.result(for: store) else { return }
        let todo = all.filter { !s.checked.contains($0.uuid.uuidString) }
        for (i, w) in todo.enumerated() {
            // Arkadayken okunmaz: kalanı uygulamaya dönünce sürer.
            guard enabled, Archive.shared.active else { break }
            let day = LogStore.dayName(w.startDate), id = HealthRoute.folder + HealthRoute.file(day: day, id: w.uuid.uuidString)
            guard let found = await Self.read(w, as: id, store, districts) else { continue }
            if let r = found.record { s.records[id] = r; new += 1 }
            // Saatin rotası telefona sonradan gelebilir: yeni antrenmana yine bakılır.
            if found.record != nil || w.endDate.timeIntervalSinceNow < -3 * 86_400 { s.checked.insert(w.uuid.uuidString) }
            if i % 10 == 0 { progress = (i, todo.count) }
            // Her yayında bütün liste yeniden kurulur: seyrek yapılır.
            if new > 0, Date().timeIntervalSince(told) > 15 { await publish(s) }
            try? await Task.sleep(for: .milliseconds(20))
        }
        guard enabled else { return }
        if Archive.shared.active { last = Date() }
        if new > 0 { await publish(s) } else if s.checked != saved?.checked { saved = s; await Self.save(s) }
    }

    /// nil: okunamadı, sonra yeniden denenir. `record` nil: antrenmanın rotası yok.
    private nonisolated static func read(_ w: HKWorkout, as id: String, _ store: HKHealthStore, _ districts: Districts?) async -> Found? {
        do {
            let mine = HKSamplePredicate<HKWorkoutRoute>.workoutRoute(HKQuery.predicateForObjects(from: w))
            let query = HKSampleQueryDescriptor<HKWorkoutRoute>(predicates: [mine], sortDescriptors: [SortDescriptor(\HKWorkoutRoute.startDate)])
            let routes: [HKWorkoutRoute] = try await query.result(for: store)
            var points: [HealthRoute.Point] = []
            for r in routes {
                for try await l in HKWorkoutRouteQueryDescriptor(r).results(for: store) {
                    points.append(.init(t: l.timestamp.timeIntervalSince1970, lat: l.coordinate.latitude, lon: l.coordinate.longitude, ele: l.altitude, acc: l.horizontalAccuracy))
                }
            }
            guard let text = HealthRoute.gpx(points, name: name(w.workoutActivityType)) else { return Found(record: nil) }
            try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
            try Data(text.utf8).write(to: url(id), options: .atomic)
            return Found(record: await record(id, districts))
        } catch { return nil }
    }

    private nonisolated static func record(_ id: String, _ districts: Districts?) async -> ArchiveRecord? {
        autoreleasepool { (try? Data(contentsOf: url(id))).flatMap { GPXReader(data: $0) }?.record(id: id, districts: districts) }
    }

    private nonisolated static func save(_ s: Saved) async {
        if let d = try? JSONEncoder().encode(s) { try? d.write(to: file, options: .atomic) }
    }

    private nonisolated static func name(_ t: HKWorkoutActivityType) -> String {
        switch t {
        case .walking: "Yürüyüş"
        case .running: "Koşu"
        case .cycling: "Bisiklet"
        case .hiking: "Doğa Yürüyüşü"
        default: "Antrenman"
        }
    }
}
