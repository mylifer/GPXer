import Foundation
import Observation
import TrackerCore

/// Bilgisayardaki arşivin telefondaki kopyası: seçilen klasördeki GPX'ler bir
/// kez okunur, sadeleştirilmiş çizgileri saklanır; sonra internet gerekmez.
@MainActor @Observable
final class Archive {
    static let shared = Archive()
    nonisolated static let folder = PickedFolder(key: "arsivKlasoru")

    struct Index: Codable, Sendable {
        var records: [String: ArchiveRecord] = [:]
        /// Göreli yol → boyut ve değişme zamanı.
        var stamps: [String: String] = [:]
    }

    private(set) var records: [ArchiveRecord] = []
    private(set) var progress: (done: Int, total: Int)?
    private(set) var error: String?
    private(set) var skipped = 0
    private(set) var folderName = folder.url?.lastPathComponent
    @ObservationIgnored private var index = Index()

    private nonisolated static let file = URL.applicationSupportDirectory.appending(path: "arsiv.json")

    private init() {
        Task {
            index = await Task.detached { (try? Data(contentsOf: Self.file)).flatMap { try? JSONDecoder().decode(Index.self, from: $0) } ?? Index() }.value
            publish()
        }
    }

    private func publish() { records = index.records.values.sorted { ($0.start ?? 0, $0.id) > ($1.start ?? 0, $1.id) } }

    func choose(_ u: URL) {
        do { try Self.folder.set(u); folderName = u.lastPathComponent; refresh() } catch { self.error = error.localizedDescription }
    }

    func refresh() {
        guard progress == nil, Self.folder.isSet else { return }
        progress = (0, 0)
        error = nil
        Task {
            // İlçe sınırları açılışta arka planda okunur; onlarsız ilçeler boş kalırdı.
            for _ in 0..<100 where AppData.shared.districts == nil { try? await Task.sleep(for: .milliseconds(200)) }
            let old = index, districts = AppData.shared.districts
            let r = await Task.detached { await Self.scan(old, districts) { d, t in await MainActor.run { self.progress = (d, t) } } }.value
            progress = nil
            switch r {
            case .success(let (new, bad)):
                index = new
                skipped = bad
                publish()
                AppData.shared.addVisited(new.records.values.flatMap(\.districts))
            case .failure(let e): error = e.localizedDescription
            }
        }
    }

    private nonisolated static func scan(_ old: Index, _ districts: Districts?, _ report: @escaping @Sendable (Int, Int) async -> Void) async -> Result<(Index, Int), Error> {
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
        do {
            try FileManager.default.createDirectory(at: .applicationSupportDirectory, withIntermediateDirectories: true)
            try JSONEncoder().encode(new).write(to: file, options: .atomic)
            return .success((new, bad))
        } catch { return .failure(error) }
    }
}
