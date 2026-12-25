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
        AppShortcut(intent: StartIntent(), phrases: ["\(.applicationName) kaydını başlat"], shortTitle: "Kaydı başlat", systemImageName: "record.circle")
        AppShortcut(intent: StopIntent(), phrases: ["\(.applicationName) kaydını durdur"], shortTitle: "Kaydı durdur", systemImageName: "stop.circle")
        AppShortcut(intent: ShowTripIntent(), phrases: ["\(.applicationName) yolculuğu göster"], shortTitle: "Yolculuğu göster", systemImageName: "lock.iphone")
    }
}
