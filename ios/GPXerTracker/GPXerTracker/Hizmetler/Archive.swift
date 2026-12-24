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
    /// Yerel gün → o gün süren kayıtlar.
    private(set) var byDay: [String: [ArchiveRecord]] = [:]
    @ObservationIgnored private var index = Index()
    @ObservationIgnored private var loading: Task<Void, Never>?
    @ObservationIgnored private var last: Date?
    /// Kaynak değişince artar: eski klasörün süren taraması sayılmaz.
    @ObservationIgnored private var generation = 0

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
            if generation == 0 { index = saved; await publish() }
        }
    }

    private func name() {
        folderName = Self.folder?.url?.lastPathComponent
        usesMain = !Self.own.isSet && Self.folder != nil
    }

    private func publish() async {
        let all = Array(index.records.values), started = generation
        let r = await Task.detached { () -> (list: [ArchiveRecord], days: [String: [ArchiveRecord]]) in
            let list = ArchiveRecord.unique(all, own: Set(LogStore.localDays())).sorted { ($0.start ?? 0, $0.id) > ($1.start ?? 0, $1.id) }
            let byID = Dictionary(list.map { ($0.id, $0) }, uniquingKeysWith: { a, _ in a })
            return (list, DayIndex.build(list).mapValues { $0.compactMap { byID[$0] } })
        }.value
        if started == generation { records = r.list; byDay = r.days }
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

    /// Telefondaki kopya silinir; klasördeki dosyalara dokunulmaz.
    func turnOff() {
        let old = Self.folder?.url
        Self.own.clear()
        Self.main = false
        changed(from: old, to: nil)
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
            missing = nil
            skipped = 0
            error = nil
            try? FileManager.default.removeItem(at: Self.file)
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
        guard progress == nil, let folder = Self.folder else { return }
        progress = (0, 0)
        error = nil
        let started = generation
        Task {
            await loading?.value
            // İlçe sınırları açılışta arka planda okunur; onlarsız ilçeler boş kalırdı.
            for _ in 0..<100 where AppData.shared.districts == nil { try? await Task.sleep(for: .milliseconds(200)) }
            let old = index, districts = AppData.shared.districts
            missing = usesMain ? await Task.detached { Self.missingStep(folder) }.value : nil
            let r = await Task.detached { await Self.scan(folder, old, districts) { d, t in await MainActor.run { self.progress = (d, t) } } }.value
            progress = nil
            guard started == generation else { return refresh() }
            switch r {
            case .success(let (new, bad)):
                let same = new.stamps == index.stamps && new.records.count == index.records.count
                index = new
                skipped = bad
                last = Date()
                if !same { do { try Self.save(new) } catch { self.error = error.localizedDescription } }
                // Telefonun günleri de değişmiş olabilir: liste her seferinde kurulur.
                await publish()
                AppData.shared.addVisited(new.records.values.flatMap(\.districts))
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

    private static func save(_ i: Index) throws {
        try FileManager.default.createDirectory(at: .applicationSupportDirectory, withIntermediateDirectories: true)
        try JSONEncoder().encode(i).write(to: file, options: .atomic)
    }

    private nonisolated static func scan(_ folder: PickedFolder, _ old: Index, _ districts: Districts?, _ report: @escaping @Sendable (Int, Int) async -> Void) async -> Result<(Index, Int), Error> {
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
        if files.isEmpty { return old.records.isEmpty ? .success((Index(), 0)) : .failure(FolderError.missing) }
        // Telefonun kendi yazdığı günler okunmaz; günlükleri burada zaten var.
        let days = Set(LogStore.localDays())
        files.removeAll { ArchiveRecord.phoneDay($0.path).map(days.contains) ?? false }
        var new = Index(), bad = 0
        for (i, f) in files.enumerated() {
            if i % 10 == 0 { await report(i, files.count) }
            let v = try? f.url.resourceValues(forKeys: [.fileSizeKey, .contentModificationDateKey])
            let stamp = "\(v?.fileSize ?? -1)|\(v?.contentModificationDate?.timeIntervalSince1970 ?? 0)"
            if v?.fileSize != nil, old.stamps[f.path] == stamp { new.records[f.path] = old.records[f.path]; new.stamps[f.path] = stamp; continue }
            autoreleasepool {
                if let d = try? Coordinated.read(f.url), let g = GPXReader(data: d) {
                    new.records[f.path] = g.record(id: f.path, districts: districts)
                    let w = try? f.url.resourceValues(forKeys: [.fileSizeKey, .contentModificationDateKey])
                    new.stamps[f.path] = "\(w?.fileSize ?? d.count)|\(w?.contentModificationDate?.timeIntervalSince1970 ?? 0)"
                } else if let o = old.records[f.path] { new.records[f.path] = o; bad += 1 } else { bad += 1 }
            }
        }
        return .success((new, bad))
    }
}
