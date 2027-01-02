import Foundation
import Observation
import TrackerCore

/// Bilgisayardaki arşivin telefondaki kopyası: klasördeki GPX'ler bir kez
/// okunur, sadeleştirilmiş çizgileri saklanır; sonra internet gerekmez.
/// Kaynak GPXer klasörüdür; istenirse ayrı bir klasör de seçilebilir.
@MainActor @Observable
final class Archive {
    static let shared = Archive()
    /// Yalnızca arşiv için seçilmiş ayrı klasör.
    private nonisolated static let own = PickedFolder(key: "arsivKlasoru")
    private nonisolated static let mainKey = "arsivAnaKlasor"

    private static var main: Bool {
        get { UserDefaults.standard.bool(forKey: mainKey) }
        set { UserDefaults.standard.set(newValue, forKey: mainKey) }
    }
    private static var folder: PickedFolder? { own.isSet ? own : main && Transfer.folder.isSet ? Transfer.folder : nil }

    struct Index: Codable, Sendable {
        var records: [String: ArchiveRecord] = [:]
        /// Göreli yol → boyut ve değişme zamanı.
        var stamps: [String: String] = [:]
        /// Çizgileri sıkı yazılmış dosya; nil: eski biçim.
        var packed: Bool?
    }

    private(set) var records: [ArchiveRecord] = []
    private(set) var progress: (done: Int, total: Int)?
    private(set) var error: String?
    private(set) var skipped = 0
    private(set) var folderName: String?
    /// Kaynak GPXer klasörü mü.
    private(set) var usesMain = false
    /// Bilgisayarın izleri gelmiyorsa ortak klasörde eksik olan adım.
    private(set) var missing: SharedFolderStep?
    /// Bilgisayardan gelen kayıtlar bütün ekranlardan gizlenir; telefondaki
    /// kopya durur, yeniden açınca hemen döner. Gizliyken klasöre de bakılmaz.
    var hidden = UserDefaults.standard.bool(forKey: "arsivGizli") {
        didSet {
            UserDefaults.standard.set(hidden, forKey: "arsivGizli")
            Task { await publish(); if !hidden { refreshIfOld() } }
        }
    }
    /// Klasöre o an ulaşılamasa da eldeki kayıtlar görünür: anahtar bunu söylemeli.
    var showing: Bool { !hidden && (folderName != nil || !empty) }
    /// Görünen kayıtlar arasında bilgisayardan gelen yok (Sağlık'takiler sayılmaz).
    private(set) var empty = true
    /// Bilgisayardan gelen kayıtlar Pasaport'a katılsın mı; harita ve Geçmiş'i
    /// etkilemez.
    var inPassport = UserDefaults.standard.object(forKey: "pasaportBilgisayar") == nil || UserDefaults.standard.bool(forKey: "pasaportBilgisayar") {
        didSet { UserDefaults.standard.set(inPassport, forKey: "pasaportBilgisayar") }
    }
    /// Görünen kayıtların ilçeleri.
    private(set) var districts: Set<String> = []
    /// Yerel gün → o gün süren kayıtlar.
    private(set) var byDay: [String: [ArchiveRecord]] = [:]
    /// Kayıtlar değiştikçe artar: ekranlar neyi yeniden hesaplayacağını bundan bilir.
    private(set) var edition = 0
    @ObservationIgnored private var index = Index()
    @ObservationIgnored private var loading: Task<Void, Never>?
    @ObservationIgnored private var last: Date?
    /// Uygulama önde mi. Arkadayken arşiv okunmaz: kayıt sürdüğü için uygulama
    /// uyumaz, binlerce dosyayı okumak öndeki uygulamaları yavaşlatırdı.
    @ObservationIgnored var active = false
    /// Kaynak değişince artar: eski klasörün süren taraması sayılmaz.
    @ObservationIgnored private var generation = 0

    private nonisolated static let broken = "bozuk|"
    private nonisolated static let file = URL.applicationSupportDirectory.appending(path: "arsiv.json")

    private init() {
        // Eski sürümde iki ayar için aynı klasör seçilmişse artık tek ayardır.
        if Self.own.isSet, PickedFolder.same(Self.own.url, Transfer.folder.url) {
            Self.own.clear()
            Self.main = true
        }
        name()
        loading = Task {
            let saved = await Task.detached { (try? Data(contentsOf: Self.file)).flatMap { try? JSONDecoder().decode(Index.self, from: $0) } ?? Index() }.value
            guard generation == 0 else { return }
            index = saved
            await HealthRoutes.shared.load()
            await publish()
            // Eski biçim bir kez yeniden yazılır: her açılışta yavaş ve bellek yiyerek okunuyordu.
            if saved.packed == nil, !saved.records.isEmpty, generation == 0 { await save(saved) }
        }
    }

    /// Telefondaki kopya okundu.
    func ready() async { await loading?.value }

    /// Sağlık'tan gelen rotalar değişti.
    func healthChanged() async { await publish() }

    private func name() {
        folderName = Self.folder?.url?.lastPathComponent
        usesMain = !Self.own.isSet && Self.folder != nil
    }

    private func publish() async {
        let all = Array(index.records.values), started = generation, shown = records, hide = hidden, health = HealthRoutes.shared.records
        let r = await Task.detached { () -> (list: [ArchiveRecord], days: [String: [ArchiveRecord]], districts: Set<String>, empty: Bool)? in
            // Gizliyken klasörden gelen hiçbir şey görünmez, adı telefonunki gibi olan da:
            // yalnızca bu telefonun günlüğündeki günler kalır.
            let own = Set(LogStore.localDays()), computer = hide ? [] : ArchiveRecord.sane(ArchiveRecord.unique(all, own: own))
            let list = (computer + (health.isEmpty ? [] : ArchiveRecord.sane(HealthRoute.fresh(health, own: own, others: computer)))).sorted { ($0.start ?? 0, $0.id) > ($1.start ?? 0, $1.id) }
            // Değişen bir şey yoksa ekranlar boşuna yenilenmez.
            if list == shown { return nil }
            let byID = Dictionary(list.map { ($0.id, $0) }, uniquingKeysWith: { a, _ in a })
            return (list, DayIndex.build(list).mapValues { $0.compactMap { byID[$0] } }, Set(list.filter(\.proves).flatMap(\.districts)), computer.isEmpty)
        }.value
        if let r, started == generation, hide == hidden { records = r.list; byDay = r.days; districts = r.districts; empty = r.empty; edition += 1 }
    }

    /// Yalnızca arşiv için ayrı klasör.
    func choose(_ u: URL) {
        if PickedFolder.same(u, Transfer.folder.url) { return useMain() }
        let old = Self.folder?.url
        do { try Self.own.set(u); changed(from: old, to: u) } catch { self.error = error.localizedDescription }
    }

    /// Arşiv GPXer klasöründen okunur.
    func useMain() {
        let old = Self.folder?.url
        Self.own.clear()
        Self.main = true
        changed(from: old, to: Transfer.folder.url)
    }

    /// GPXer klasörü seçildi, değişti ya da bırakıldı. İlk seçimde arşiv de açılır.
    func mainChanged(from old: URL?, to new: URL?, first: Bool) {
        if Self.own.isSet {
            guard PickedFolder.same(Self.own.url, new) else { return }
            Self.own.clear()
            Self.main = true
            return name()
        }
        if first { Self.main = true }
        if Self.main { changed(from: old, to: new) }
    }

    private func changed(from old: URL?, to new: URL?) {
        name()
        if !PickedFolder.same(old, new) {
            generation += 1
            index = Index()
            records = []
            byDay = [:]
            districts = []
            empty = true
            edition += 1
            missing = nil
            skipped = 0
            error = nil
            try? FileManager.default.removeItem(at: Self.file)
            // Klasör bırakıldıysa Sağlık'taki rotalar yerinde kalır.
            Task { await publish() }
        }
        refresh()
    }

    /// Ekran açılınca ve uygulamaya dönünce. Değişmeyen dosyalar yeniden okunmaz.
    func refreshIfOld(after s: Double = 30) {
        if last.map({ Date().timeIntervalSince($0) > s }) ?? true { refresh() }
    }

    /// Listeyi aşağı çekince: bitene dek bekler.
    func reload() async {
        refresh()
        while progress != nil { try? await Task.sleep(for: .milliseconds(200)) }
    }

    func refresh() {
        guard progress == nil, !hidden, let folder = Self.folder else { return }
        progress = (0, 0)
        error = nil
        let started = generation
        Task {
            await loading?.value
            // İlçe sınırları açılışta arka planda okunur; onlarsız ilçeler boş kalırdı.
            for _ in 0..<100 where AppData.shared.districts == nil { try? await Task.sleep(for: .milliseconds(200)) }
            let old = index, districts = AppData.shared.districts
            missing = usesMain ? await Task.detached { Self.missingStep(folder) }.value : nil
            let r = await Task.detached(priority: .utility) {
                await Self.scan(folder, old, districts, open: { await self.active }) { d, t, part in await self.step(d, t, part, started) }
            }.value
            progress = nil
            guard started == generation else { return refresh() }
            switch r {
            case .success(let (new, bad, again)):
                let same = new.stamps == index.stamps && new.records.count == index.records.count && again == 0
                index = new
                skipped = bad
                last = Date()
                if !same { await save(new) }
                // Telefonun günleri de değişmiş olabilir: liste her seferinde kurulur.
                await publish()
                AppData.shared.addVisited(new.records.values.filter(\.proves).flatMap(\.districts))
            case .failure(let e): error = e.localizedDescription
            }
        }
    }

    private nonisolated static func missingStep(_ folder: PickedFolder) -> SharedFolderStep? {
        try? folder.use { root in
            let fm = FileManager.default
            let names = (try? fm.contentsOfDirectory(atPath: root.appending(path: "GPXer-telefon").path)) ?? []
            return SharedFolderStep.missing(phoneFolder: names, copies: fm.fileExists(atPath: root.appending(path: "GPXer-esitleme/kayitlar").path))
        }
    }

    /// Kaydın hız, rakım ve nabız ayrıntıları; dosyaya ulaşılamazsa nil.
    func detail(_ id: String) async -> TrackDetail? {
        await loading?.value
        guard let stamp = stamp(id) else { return nil }
        let folder = Self.folder
        return await Task.detached(priority: .userInitiated) { DetailCache.load(id, stamp: stamp, from: folder) }.value
    }

    /// Çok günlük kaydın seçilen günleri; dosyaya ulaşılamazsa nil.
    func part(_ id: String, days: [String]) async -> DayPart? {
        await loading?.value
        guard let stamp = stamp(id) else { return nil }
        let folder = Self.folder
        return await Task.detached(priority: .userInitiated) { DetailCache.load(id, days: days, stamp: stamp, from: folder) }.value
    }

    /// Çok günlük kaydın günleri ve uçuşları; bir kez okunur, saklanır.
    func recordDays(_ id: String) async -> RecordDays? {
        await loading?.value
        guard let stamp = stamp(id) else { return nil }
        let folder = Self.folder, districts = AppData.shared.districts, airports = AppData.shared.airports
        return await Task.detached(priority: .utility) { DetailCache.days(id, stamp: stamp, from: folder, districts, airports) }.value
    }

    /// Dosyanın boyutu ve değişme zamanı; değişince içindekiler yeniden okunur.
    func stamp(_ id: String) -> String? { HealthRoute.isHealth(id) ? "saglik" : index.stamps[id] }

    /// Kaydın dosyası; Sağlık'tan gelenler telefondadır, ötekiler klasörde.
    nonisolated static func data(_ id: String, _ folder: PickedFolder?) -> Data? {
        if HealthRoute.isHealth(id) { return try? Data(contentsOf: HealthRoutes.url(id)) }
        return try? folder?.use { try Coordinated.read($0.appending(path: id)) }
    }

    /// Kaydın durakları ve en yüksek yeri; dosyaya ulaşılamazsa nil. Saklamayı `Traces` yapar.
    func trace(_ id: String) async -> Trace? {
        let folder = Self.folder
        return await Task.detached(priority: .utility) {
            autoreleasepool { Self.data(id, folder).flatMap { GPXReader(data: $0) }?.trace() }
        }.value
    }

    /// Kayıtta o yere gelinen günler ve saatler; dosyaya ulaşılamazsa nil.
    func visits(_ id: String, at spot: Spot) async -> (days: [String], times: [SpotTime])? {
        let folder = Self.folder
        return await Task.detached(priority: .utility) {
            autoreleasepool { Self.data(id, folder).flatMap { GPXReader(data: $0) }.map { ($0.days(at: spot), $0.times(at: spot)) } }
        }.value
    }

    /// Tarama sürerken: ilerleme yazılır, okunanlar saklanır. Uygulama yarıda
    /// kapanırsa kalan yerden sürer, her şey baştan okunmaz.
    private func step(_ done: Int, _ total: Int, _ part: Index?, _ started: Int) async {
        guard started == generation else { return }
        progress = (done, total)
        guard let part else { return }
        index = part
        await save(part)
        await publish()
    }

    private func save(_ i: Index) async {
        var i = i
        i.packed = true
        let new = i
        let e = await Task.detached(priority: .utility) { () -> String? in
            do {
                try FileManager.default.createDirectory(at: .applicationSupportDirectory, withIntermediateDirectories: true)
                try JSONEncoder().encode(new).write(to: Self.file, options: .atomic)
                return nil
            } catch { return error.localizedDescription }
        }.value
        if let e { error = e }
    }

    private nonisolated static func scan(_ folder: PickedFolder, _ old: Index, _ districts: Districts?, open: @escaping @Sendable () async -> Bool, _ report: @escaping @Sendable (Int, Int, Index?) async -> Void) async -> Result<(Index, Int, Int), Error> {
        guard let root = folder.url else { return .failure(FolderError.missing) }
        let ok = root.startAccessingSecurityScopedResource()
        defer { if ok { root.stopAccessingSecurityScopedResource() } }
        var files: [(path: String, url: URL)] = []
        guard let en = FileManager.default.enumerator(at: root, includingPropertiesForKeys: [.fileSizeKey, .contentModificationDateKey]) else { return .failure(FolderError.missing) }
        let base = root.standardizedFileURL.path
        while let u = en.nextObject() as? URL {
            var url = u.standardizedFileURL
            // Henüz inmemiş iCloud dosyası: ".ad.gpx.icloud"
            let n = url.lastPathComponent
            if n.hasPrefix("."), n.hasSuffix(".icloud") { url = url.deletingLastPathComponent().appending(path: String(n.dropFirst().dropLast(7))) }
            guard url.pathExtension.lowercased() == "gpx" else { continue }
            files.append((String(url.path.dropFirst(base.count + 1)), url))
        }
        // Klasör bir an için boş görünürse (iCloud) eldeki arşiv silinmez.
        if files.isEmpty { return old.records.isEmpty ? .success((Index(), 0, 0)) : .failure(FolderError.missing) }
        // Telefonun kendi yazdığı günler okunmaz; günlükleri burada zaten var.
        let days = Set(LogStore.localDays())
        files.removeAll { ArchiveRecord.phoneDay($0.path).map(days.contains) ?? false }
        var new = Index(), bad = 0, read = 0, again = 0, told = Date.distantPast, kept = Date()
        for (i, f) in files.enumerated() {
            let paused = i % 10 == 0 ? await !open() : false
            // Her adım ekranı yeniletir: saniyede ikiden sık yazılmaz.
            if i % 10 == 0, Date().timeIntervalSince(told) > 0.5 { told = Date(); await report(i, files.count, nil) }
            // Arkaya geçince de saklanır: iOS uygulamayı orada kapatabilir. Her
            // saklama bütün arşivi yazar, listeyi ve haritayı yeniler: seyrek yapılır.
            if read >= 150 && Date().timeIntervalSince(kept) > 20 || paused && read > 0 {
                read = 0
                kept = Date()
                // Henüz bakılmayanların eski hali korunur.
                await report(i, files.count, Index(records: old.records.merging(new.records) { $1 }, stamps: old.stamps.merging(new.stamps) { $1 }))
            }
            while paused, await !open() { try? await Task.sleep(for: .seconds(1)) }
            let v = try? f.url.resourceValues(forKeys: [.fileSizeKey, .contentModificationDateKey])
            let stamp = "\(v?.fileSize ?? -1)|\(v?.contentModificationDate?.timeIntervalSince1970 ?? 0)"
            // Eski sürümün yolunu yanlış topladığı kayıtlar bir kez yeniden okunur.
            if v?.fileSize != nil, old.stamps[f.path] == stamp, old.records[f.path]?.suspect != true { new.records[f.path] = old.records[f.path]; new.stamps[f.path] = stamp; continue }
            // İzi olmayan ya da bozuk dosya değişmedikçe yeniden okunmaz.
            if v?.fileSize != nil, old.stamps[f.path] == Self.broken + stamp { new.stamps[f.path] = Self.broken + stamp; new.records[f.path] = old.records[f.path]; bad += 1; continue }
            read += 1
            if old.records[f.path]?.suspect == true { again += 1 }
            autoreleasepool {
                let data = try? Coordinated.read(f.url)
                if let d = data, let g = GPXReader(data: d) {
                    new.records[f.path] = g.record(id: f.path, districts: districts)
                    let w = try? f.url.resourceValues(forKeys: [.fileSizeKey, .contentModificationDateKey])
                    new.stamps[f.path] = "\(w?.fileSize ?? d.count)|\(w?.contentModificationDate?.timeIntervalSince1970 ?? 0)"
                } else {
                    bad += 1
                    new.records[f.path] = old.records[f.path]
                    // İnmemiş dosya sonra yeniden denenir.
                    if data != nil { new.stamps[f.path] = Self.broken + stamp }
                }
            }
        }
        return .success((new, bad, again))
    }
}
