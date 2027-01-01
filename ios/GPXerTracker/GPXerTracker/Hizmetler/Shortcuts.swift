import AppIntents
import Foundation
import TrackerCore

/// Siri, Kısayollar ve Eylem düğmesi.
struct AddNoteIntent: AppIntent {
    static let title: LocalizedStringResource = "Buraya not bırak"
    static let description = IntentDescription("Bulunduğunuz yere yazılı not bırakır.")

    @Parameter(title: "Not", requestValueDialog: "Ne not edeyim?")
    var text: String

    @MainActor
    func perform() async throws -> some IntentResult & ProvidesDialog {
        AppData.shared.reload()
        guard AppData.shared.ready, let h = Recorder.shared.here else { throw IntentFailure.location }
        AppData.shared.save(UserNote(t: Date().timeIntervalSince1970, lat: h.lat, lon: h.lon, text: text))
        return .result(dialog: "Not bırakıldı: \(AppData.shared.name(at: h.lat, h.lon))")
    }
}

struct TodayIntent: AppIntent {
    static let title: LocalizedStringResource = "Bugün ne kadar yol gittim"
    static let description = IntentDescription("Bugün yürüdüğünüz ve toplam gittiğiniz mesafeyi söyler.")

    @MainActor
    func perform() async throws -> some IntentResult & ReturnsValue<Double> & ProvidesDialog {
        Recorder.shared.flush()
        let data = AppData.shared
        let fixes = data.fixes, learned = data.learned, edits = data.edits
        let s = await Task.detached {
            let track = LogStore.track(localDay: Date(), edits: edits)
            return PeriodStats([DaySummary(day: "", items: DayFlow.items(track, fixes: fixes, learned: learned), track: track, districts: nil)])
        }.value
        let walked = (s.modes[.foot]?.meters ?? 0) + (s.modes[.run]?.meters ?? 0)
        let text = walked < 10 && s.ground < 10 ? "Bugün henüz yol gitmediniz." : "Bugün \(Fmt.distance(walked)) yürüdünüz, toplam \(Fmt.distance(s.ground)) yol gittiniz."
        return .result(value: walked / 1000, dialog: "\(text)")
    }
}

/// Gidilmiş bir il, ilçe ya da ad verilen yer. Siri'nin bildiği adlar telefonda kalır.
struct VisitedPlace: AppEntity {
    static let typeDisplayRepresentation: TypeDisplayRepresentation = "Gidilen Yer"
    static let defaultQuery = VisitedPlaces()
    /// "Ankara", "Çankaya, Ankara" ya da ad verilen yerin kimliği.
    let id: String
    let name: String
    var displayRepresentation: DisplayRepresentation { .init(title: "\(name)") }
}

struct VisitedPlaces: EntityStringQuery {
    func entities(for ids: [String]) async throws -> [VisitedPlace] {
        let v = await Visits.load()
        return ids.compactMap { id in v.names.first { $0.id == id } }
    }

    func entities(matching said: String) async throws -> [VisitedPlace] {
        let v = await Visits.load(), byID = Dictionary(v.names.map { ($0.name, $0) }, uniquingKeysWith: { a, _ in a })
        return LastVisit.find(said, in: v.names.map(\.name)).prefix(8).compactMap { byID[$0] }
    }

    /// Siri yalnızca bunları cümlenin içinde tanır: ad verilen yerler ve iller.
    func suggestedEntities() async throws -> [VisitedPlace] { await Visits.load().names.filter { !$0.name.contains(", ") } }
}

/// Sorulunca telefondaki kayıtlardan çıkarılan son gidişler.
struct Visits: Sendable {
    var names: [VisitedPlace] = []
    var last: [String: LastVisit] = [:]

    @MainActor static func load() async -> Visits {
        let history = History.shared, archive = Archive.shared, photos = PhotoLife.shared
        // Siri uygulamayı arkada açmış olabilir: eldeki özetler okunana dek kısa süre beklenir.
        history.refresh()
        photos.refreshIfOld()
        await archive.ready()
        for _ in 0..<40 where history.loading || photos.busy { try? await Task.sleep(for: .milliseconds(200)) }
        let days = history.days, records = archive.records, long = LongRecords.shared.days, proven = await photos.proven(), named = AppData.shared.places, stays = history.places
        return await Task.detached(priority: .userInitiated) {
            let all = LastVisit.all(days: days, records: records, photos: proven, long: long)
            var v = Visits()
            for p in named {
                guard let s = stays.first(where: { $0.place == p.id }), let end = s.visits.last?.to else { continue }
                v.names.append(.init(id: p.id, name: p.name))
                v.last[p.id] = LastVisit(name: p.name, days: s.count(), day: LogStore.dayName(Date(timeIntervalSince1970: end)))
            }
            for l in all.provinces + all.districts { v.names.append(.init(id: l.name, name: l.name)); v.last[l.name] = l }
            return v
        }.value
    }
}

struct LastVisitIntent: AppIntent {
    static let title: LocalizedStringResource = "En son ne zaman gittim"
    static let description = IntentDescription("Bir ile, ilçeye ya da ad verdiğiniz yere en son ne zaman gittiğinizi söyler.")

    @Parameter(title: "Yer", requestValueDialog: "Nereye?")
    var place: VisitedPlace

    @MainActor
    func perform() async throws -> some IntentResult & ProvidesDialog {
        guard let v = await Visits.load().last[place.id], let d = LogStore.date(v.until ?? v.day) else { return .result(dialog: "\(place.name) için kayıt yok.") }
        let cal = Calendar.current
        if cal.isDateInToday(d) { return .result(dialog: "\(place.name): bugün oradaydınız.") }
        if cal.isDateInYesterday(d) { return .result(dialog: "\(place.name): dün oradaydınız.") }
        let ago = d.formatted(.relative(presentation: .numeric)), date = d.formatted(.dateTime.day().month(.wide).year())
        return .result(dialog: "\(place.name): en son \(date), \(ago).")
    }
}

struct StartIntent: AppIntent {
    static let title: LocalizedStringResource = "Kaydı başlat"
    static let description = IntentDescription("İz kaydını başlatır.")
    // Konum oturumu yalnızca uygulama öndeyken açılabilir.
    static let openAppWhenRun = true

    @MainActor
    func perform() async throws -> some IntentResult {
        Recorder.shared.start()
        return .result()
    }
}

struct StopIntent: AppIntent {
    static let title: LocalizedStringResource = "Kaydı durdur"
    static let description = IntentDescription("İz kaydını durdurur.")

    @MainActor
    func perform() async throws -> some IntentResult & ProvidesDialog {
        let was = Recorder.shared.recording
        Recorder.shared.stop()
        return .result(dialog: was ? "Kayıt durduruldu." : "Kayıt zaten kapalıydı.")
    }
}

/// Arka planda da çalışır: araca binince ya da Bluetooth bağlanınca çalışan
/// bir otomasyona konabilir.
struct ShowTripIntent: LiveActivityIntent {
    static let title: LocalizedStringResource = "Yolculuğu kilit ekranında göster"
    static let description = IntentDescription("O anki yolculuğun mesafesini ve süresini kilit ekranında gösterir.")

    @MainActor
    func perform() async throws -> some IntentResult {
        guard Recorder.shared.recording else { throw IntentFailure.off }
        LiveTrip.enabled = true
        await Recorder.shared.live(start: true)?.value
        return .result()
    }
}

enum IntentFailure: Error, CustomLocalizedStringResourceConvertible {
    case location, off
    var localizedStringResource: LocalizedStringResource {
        switch self {
        case .location: "Konum bilinmiyor. Uygulamayı açıp yeniden deneyin."
        case .off: "Kayıt kapalı. Önce kaydı başlatın."
        }
    }
}

struct TrackerShortcuts: AppShortcutsProvider {
    static var appShortcuts: [AppShortcut] {
        AppShortcut(intent: AddNoteIntent(), phrases: ["\(.applicationName) ile buraya not bırak", "\(.applicationName) not bırak"], shortTitle: "Buraya not", systemImageName: "square.and.pencil")
        AppShortcut(intent: TodayIntent(), phrases: ["\(.applicationName) bugün ne kadar yürüdüm", "\(.applicationName) ile bugün ne kadar yol gittim"], shortTitle: "Bugün ne kadar", systemImageName: "figure.walk")
        AppShortcut(intent: LastVisitIntent(), phrases: ["\(.applicationName) ile en son ne zaman \(\.$place) gittim", "\(.applicationName) en son ne zaman gittim", "\(.applicationName) \(\.$place) son gidiş"], shortTitle: "En son ne zaman", systemImageName: "calendar.badge.clock")
        AppShortcut(intent: StartIntent(), phrases: ["\(.applicationName) kaydını başlat"], shortTitle: "Kaydı başlat", systemImageName: "record.circle")
        AppShortcut(intent: StopIntent(), phrases: ["\(.applicationName) kaydını durdur"], shortTitle: "Kaydı durdur", systemImageName: "stop.circle")
        AppShortcut(intent: ShowTripIntent(), phrases: ["\(.applicationName) yolculuğu göster"], shortTitle: "Yolculuğu göster", systemImageName: "lock.iphone")
    }

    /// Siri, cümlenin içindeki yer adını bu listeden tanır. Günde bir, açılışın işleri bitince yenilenir.
    @MainActor static func refreshNames() {
        let day = LogStore.dayName(Date()), key = "siriAdlari"
        guard UserDefaults.standard.string(forKey: key) != day else { return }
        Task(priority: .utility) {
            try? await Task.sleep(for: .seconds(20))
            guard Archive.shared.active, UserDefaults.standard.string(forKey: key) != day else { return }
            UserDefaults.standard.set(day, forKey: key)
            updateAppShortcutParameters()
        }
    }
}
