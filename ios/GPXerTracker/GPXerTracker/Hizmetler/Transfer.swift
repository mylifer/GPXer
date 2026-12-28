import Foundation
import Observation
import TrackerCore

/// GPXer klasörü: bilgisayarda da seçilen tek ortak klasör. Günler buraya
/// yazılır; eşitleme (`PhoneSync`) ve arşiv (`Archive`) de bunu kullanır.
/// Süren gün hareket ettikçe aralıklı olarak, bitmediği işaretlenerek
/// yazılır; bunu bilmeyen eski masaüstüne yalnızca biten günler gider.
@MainActor @Observable
final class Transfer {
    static let shared = Transfer()
    nonisolated static let folder = PickedFolder(key: "aktarmaKlasoru")

    private var log = SentDays()
    private(set) var error: String?
    private(set) var folderName: String?
    /// Yedek yüklenirken günler düzeltmeleri gelmeden gönderilmez.
    @ObservationIgnored var hold = false
    @ObservationIgnored private var busy = false
    /// Klasör değişince artar: eski klasöre süren gönderimin sonucu sayılmaz.
    @ObservationIgnored private var generation = 0
    /// Gönderim sürerken değişen aralıklar.
    @ObservationIgnored private var dirty: [(from: Double, to: Double)] = []
    @ObservationIgnored private var store = JSONStore<SentDays>("aktarilan")
    /// Bir yazış sürerken başka gün istendi: bitince ona da bakılır.
    @ObservationIgnored private var waiting = false
    /// Süren gün son yazılıştan beri değişti.
    @ObservationIgnored private var todayChanged = true
    @ObservationIgnored private var lastToday = 0.0
    private(set) var todaySent: Date?

    private init() { load() }

    var sent: Set<String> { Set(log.days.keys) }

    /// Telefon açılıştan beri kilitliyse liste okunamaz; okunana dek gönderilmez.
    private func load() {
        if !store.loaded {
            log = store.load() ?? SentDays()
            log.fill { LogStore.date($0).map(LogStore.dayRange) }
        }
        if folderName == nil { folderName = Self.folder.url?.lastPathComponent }
    }

    func choose(_ u: URL) {
        do {
            let old = Self.folder.url, first = !Self.folder.isSet
            try Self.folder.set(u)
            folderName = u.lastPathComponent
            Archive.shared.mainChanged(from: old, to: u, first: first)
            // Yeni klasör boştur: bütün günler yeniden yazılır.
            generation += 1
            log = SentDays()
            save()
            error = nil
            sendFinishedDays()
            Backup.shared.folderChanged()
        } catch { self.error = error.localizedDescription }
    }

    func turnOff() {
        generation += 1
        let old = Self.folder.url
        Self.folder.clear()
        folderName = nil
        Archive.shared.mainChanged(from: old, to: nil, first: false)
        error = nil
    }

    func sendFinishedDays() {
        load()
        let limit = Date().timeIntervalSince1970 - 600
        var all = log, plan: [Job] = []
        for name in LogStore.localDays().reversed() where all.needs(name) {
            guard let day = LogStore.date(name) else { continue }
            let r = LogStore.dayRange(day), s = all.span(name, from: r.from, to: r.to)
            guard s.to < limit else { continue }
            all.mark(name, s)
            plan.append(Job(name: name, span: s))
        }
        send(plan)
    }

    /// Sonradan değişen gün yeniden yazılır.
    func resend(_ day: String) {
        guard let s = log.days[day] else { return }
        send([Job(name: day, span: log.span(day, from: s.from, to: s.to))])
    }

    /// Aktarılmış bir günün izi değişti. Masaüstü değişen günü eskisinin yerine
    /// koyabiliyorsa kendiliğinden yeniden yazılır; yoksa ikinci kopya olurdu.
    func changed(from: Double, to: Double) {
        if to >= Calendar.current.startOfDay(for: .now).timeIntervalSince1970 { todayChanged = true }
        guard PhoneSync.shared.desktopReplaces else { return }
        if busy { dirty.append((from, to)) }
        guard log.touch(from: from, to: to) else { return }
        save()
        Task {
            try? await Task.sleep(for: .seconds(3))
            sendFinishedDays()
        }
    }

    /// Süren günü yazar. `every`: iki yazış arasında en az geçecek süre (sn).
    /// `track` yalnızca yazılacaksa istenir; günlük yeniden okunmaz.
    func sendToday(moving: Bool, every: Double, track: (Double, Double) -> [Segment]) {
        if moving { todayChanged = true }
        let now = Date().timeIntervalSince1970
        guard todayChanged, now - lastToday >= every, PhoneSync.shared.desktopLive, Self.folder.isSet, !busy, !hold else { return }
        load()
        let name = LogStore.dayName(.now), r = LogStore.dayRange(.now)
        // Saat dilimi değişince bugünün adı daha önce bitmiş olabilir.
        guard store.loaded, log.days[name] == nil else { return }
        let s = log.span(name, from: r.from, to: r.to), day = track(s.from, s.to)
        // İz henüz okunmadıysa sıra yanmaz, bir dakika sonra yine bakılır.
        guard !day.isEmpty else { lastToday = now - max(0, every - 60); return }
        lastToday = now
        todayChanged = moving
        busy = true
        dirty = []
        let started = generation, fixes = AppData.shared.fixes, airports = AppData.shared.airports
        Task {
            let ok = await Task.detached(priority: .utility) { () -> Bool in
                let day = Roads.fit(day)
                let xml = GPX.write(day, name: "GPXer \(name)", desc: Self.flights(day, fixes, airports), open: true)
                return (try? Self.folder.use { try Coordinated.write(Data(xml.utf8), to: $0.appending(path: "GPXer-\(name).gpx")) }) != nil
            }.value
            busy = false
            // Yazılamadıysa bir sonraki sırada yeniden denenir; bildirim biten günlerin işidir.
            if ok { todaySent = .now } else { todayChanged = true }
            if started != generation || waiting || !dirty.isEmpty { sendFinishedDays() }
        }
    }

    private nonisolated static func flights(_ track: [Segment], _ fixes: [ModeFix], _ airports: Airports?) -> String? {
        let l = DayFlow.items(track, fixes: fixes, airports: airports).filter { !$0.airports.isEmpty }
            .map { "✈ " + $0.airports.map { "\($0.city) (\($0.iata))" }.joined(separator: " → ") }
        return l.isEmpty ? nil : l.joined(separator: ", ")
    }

    /// `t` anının masaüstünde bulunduğu günün adı.
    func day(of t: Double) -> String { log.day(of: t) { LogStore.dayName(Date(timeIntervalSince1970: $0)) } }

    private struct Job: Sendable { var name: String; var span: SentDays.Span }

    private func send(_ days: [Job]) {
        load()
        guard store.loaded, Self.folder.isSet, !hold, !days.isEmpty else { return }
        if busy { waiting = true; return }
        busy = true
        waiting = false
        dirty = []
        let started = generation
        let notes = AppData.shared.notes, airports = AppData.shared.airports, fixes = AppData.shared.fixes, edits = AppData.shared.edits
        // Yeni masaüstü notları kendi eşitlemesinden alır; dosyada da olursa iki kez görünür.
        let withNotes = !PhoneSync.shared.desktopReplaces
        Task {
            let r = await Task.detached(priority: .utility) { () -> (done: [String], error: String?) in
                var done: [String] = []
                do {
                    try Self.folder.use { folder in
                        for job in days {
                            let name = job.name, from = job.span.from, to = job.span.to
                            let track = LogStore.track(day: name, from: from, to: to, edits: edits)
                            let mine = notes.filter { $0.t >= from && $0.t < to }
                            if !track.isEmpty || !mine.isEmpty {
                                let xml = GPX.write(track, name: "GPXer \(name)", notes: withNotes ? mine : [], desc: Self.flights(track, fixes, airports))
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
            busy = false
            guard started == generation else { sendFinishedDays(); return }
            for j in days where r.done.contains(j.name) { log.mark(j.name, j.span) }
            var again = waiting
            for d in dirty where log.touch(from: d.from, to: d.to) { again = true }
            save()
            if let e = r.error, error == nil { Alerts.transfer(e) }
            error = r.error
            if again, r.error == nil { sendFinishedDays() }
        }
    }

    private func save() { store.save(log) }
}
