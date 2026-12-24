import Foundation
import Observation
import TrackerCore

/// Biten günleri seçilen klasöre yazar; masaüstü GPXer o klasörü izler.
/// Süren gün yazılmaz: masaüstü büyüyen dosyayı her seferinde yeni kayıt sayar.
@MainActor @Observable
final class Transfer {
    static let shared = Transfer()
    nonisolated static let folder = PickedFolder(key: "aktarmaKlasoru")

    private(set) var sent = Set<String>()
    private(set) var error: String?
    private(set) var folderName: String?
    @ObservationIgnored private var busy = false
    @ObservationIgnored private var store = JSONStore<[String]>("aktarilan")

    private init() { load() }

    /// Telefon açılıştan beri kilitliyse liste okunamaz; okunana dek gönderilmez.
    private func load() {
        if !store.loaded { sent = Set(store.load() ?? []) }
        if folderName == nil { folderName = Self.folder.url?.lastPathComponent }
    }

    func choose(_ u: URL) {
        do {
            try Self.folder.set(u)
            folderName = u.lastPathComponent
            // Yeni klasör boştur: bütün günler yeniden yazılır.
            sent = []
            save()
            error = nil
            sendFinishedDays()
        } catch { self.error = error.localizedDescription }
    }

    func turnOff() {
        Self.folder.clear()
        folderName = nil
        error = nil
    }

    func sendFinishedDays() {
        load()
        let limit = Date().timeIntervalSince1970 - 600
        let days = LogStore.localDays().reversed().filter { !sent.contains($0) && (LogStore.date($0).map { LogStore.dayRange($0).to < limit } ?? false) }
        send(Array(days))
    }

    /// Sonradan değişen gün yeniden yazılır.
    func resend(_ day: String) { send([day]) }

    /// Aktarılmış günün izi değişti. Masaüstü değişen günü eskisinin yerine
    /// koyabiliyorsa kendiliğinden yeniden yazılır; yoksa ikinci kopya olurdu.
    func changed(_ day: String) {
        guard PhoneSync.shared.desktopReplaces, sent.contains(day) else { return }
        sent.remove(day)
        save()
        Task {
            try? await Task.sleep(for: .seconds(3))
            sendFinishedDays()
        }
    }

    private func send(_ days: [String]) {
        load()
        guard store.loaded, Self.folder.isSet, !busy, !days.isEmpty else { return }
        busy = true
        let notes = AppData.shared.notes, airports = AppData.shared.airports, fixes = AppData.shared.fixes, edits = AppData.shared.edits
        // Yeni masaüstü notları kendi eşitlemesinden alır; dosyada da olursa iki kez görünür.
        let withNotes = !PhoneSync.shared.desktopReplaces
        Task {
            defer { busy = false }
            let r = await Task.detached { () -> (done: [String], error: String?) in
                var done: [String] = []
                do {
                    try Self.folder.use { folder in
                        for name in days {
                            guard let day = LogStore.date(name) else { continue }
                            let (from, to) = LogStore.dayRange(day)
                            let track = LogStore.track(localDay: day, edits: edits)
                            let mine = notes.filter { $0.t >= from && $0.t < to }
                            if !track.isEmpty || !mine.isEmpty {
                                let flights = DayFlow.items(track, fixes: fixes, airports: airports).filter { !$0.airports.isEmpty }
                                    .map { "✈ " + $0.airports.map { "\($0.city) (\($0.iata))" }.joined(separator: " → ") }
                                let xml = GPX.write(track, name: "GPXer \(name)", notes: withNotes ? mine : [], desc: flights.isEmpty ? nil : flights.joined(separator: ", "))
                                try Coordinated.write(Data(xml.utf8), to: folder.appending(path: "GPXer-\(name).gpx"))
                                for a in mine.compactMap(\.audio) {
                                    guard let sound = try? Data(contentsOf: AppData.audioFolder.appending(path: a)) else { continue }
                                    let dir = folder.appending(path: "notlar", directoryHint: .isDirectory)
                                    try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
                                    try Coordinated.write(sound, to: dir.appending(path: a))
                                }
                            }
                            done.append(name)
                        }
                    }
                    return (done, nil)
                } catch { return (done, error.localizedDescription) }
            }.value
            sent.formUnion(r.done)
            save()
            if let e = r.error, error == nil { Alerts.transfer(e) }
            error = r.error
        }
    }

    private func save() { store.save(sent.sorted()) }
}
