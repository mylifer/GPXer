import OSLog
import SwiftUI
import TrackerCore

enum AppTab: Int, CaseIterable {
    case today, history, places, passport

    var title: String {
        switch self {
        case .today: "Bugün"
        case .history: "Geçmiş"
        case .places: "Yerler"
        case .passport: "Pasaport"
        }
    }

    var icon: String {
        switch self {
        case .today: "location.fill"
        case .history: "clock.fill"
        case .places: "mappin.and.ellipse"
        case .passport: "globe.europe.africa.fill"
        }
    }
}

/// Uygulamanın her yerinden geçilen ekranlar.
enum Route: Hashable {
    case day(String), places, place(String), journeys, journey(String), calendar, regions, record(String), period(DaySet)
    /// Bilgisayar kayıtlarının tek günü: çok günlük dosyanın tamamı açılmaz.
    case part([String], String)
    /// Haritada basılı tutulan yer.
    case spot(Spot)
    case firsts, photos, photoDay(String)
    case city(String), travels, bests
    /// İki şehir arasındaki yol (`Road.id`).
    case road(String)
    /// Kayıt Durumu: telefon hazır mı, geçen günler düzgün mü.
    case status

    static func month(_ m: String) -> Route { .period(.month(m)) }

    /// Gösterdiği asıl haritada olan ekran.
    var onMap: Bool {
        switch self {
        case .period(.week), .period(.days): true
        case .day, .record, .part, .road, .journey, .photoDay, .regions, .firsts, .city, .travels, .bests: true
        default: false
        }
    }

    @MainActor @ViewBuilder var screen: some View {
        switch self {
        case .day(let d): DayView(day: d)
        case .places: PlacesView()
        case .place(let id): PlaceDetail(id: id)
        case .journeys: JourneysView()
        case .journey(let id): JourneyView(id: id)
        case .calendar: CalendarView()
        case .regions: VisitedView()
        case .record(let id): RecordView(id: id)
        case .part(let ids, let day): RecordDayView(ids: ids, day: day)
        case .period(let g): PeriodView(g)
        // Haritada başka yere basılınca ekran o yer için baştan kurulur.
        case .spot(let s): SpotView(spot: s).id(s)
        case .firsts: VisitedView(order: .first)
        case .photos: PhotosView()
        case .photoDay(let d): PhotoDayView(day: d)
        case .city(let n): CityView(name: n)
        case .travels: TravelsView()
        case .bests: BestsView()
        case .road(let id): RoadView(id: id)
        case .status: StatusView()
        }
    }

    /// Bir günün açılacağı ekran. Toplamlardaki kaynağın aynısı: kartta hangi
    /// yol yazıyorsa dokununca o açılır.
    /// `computer`: bilgisayardan gelen kayıtlar da sayılıyor mu (Pasaport ayarı).
    @MainActor static func opening(_ day: String, computer: Bool = true) -> Route? {
        let records = HealthRoute.counted(Archive.shared.byDay[day] ?? [], computer: computer)
        // Tek günün sorgusu: "2019-08-11" dahil, ondan hemen sonraki ad hariç.
        let one = Passport.sources(days: History.shared.days.filter { $0.day == day }, records: records, from: day, to: day + "0")
        switch one[day] {
        case .phone: return .day(day)
        case .records(let ids):
            if ids.count == 1, let r = records.first(where: { $0.id == ids[0] }) { return piece(r, on: day) }
            return .part(ids, day)
        case nil: return nil
        }
    }

    static func piece(_ r: ArchiveRecord, on day: String) -> Route { (r.days?.count ?? 1) > 1 ? .part([r.id], day) : .record(r.id) }

    /// Kaydın o günkü ekranı; kayıt artık yoksa kendi ekranı bunu söyler.
    @MainActor static func on(_ day: String, record id: String) -> Route {
        (Archive.shared.byDay[day] ?? []).first { $0.id == id }.map { piece($0, on: day) } ?? .record(id)
    }

    /// Benzetici denemesi: `-gun 2026-12-22` ya da `-ac takvim` açılan sekmede doğrudan açar.
    @MainActor static func launch(_ tab: AppTab) -> [Route] {
        let d = UserDefaults.standard
        guard d.integer(forKey: "sekme") == tab.rawValue else { return [] }
        if let g = d.string(forKey: "gun") { return [.day(g)] }
        switch d.string(forKey: "ac") {
        case "takvim": return [.calendar]
        case "durum": return [.status]
        case "gezi": return [.journeys, .journey("deneme")]
        case "geziler": return [.journeys]
        case "bolge", "sehirler", "kesif": return [.regions]
        case "burasi": return [.spot(Spot(lat: 41.037, lon: 28.985))]
        case "ilkler": return [.firsts]
        case "foto": return [.photos]
        case "sehir": return [.city("İstanbul")]
        case "ucuslar", "yollar": return [.travels]
        case "rekorlar": return [.bests]
        case "yol": return [.road("Ankara|İstanbul")]
        case "ay": return [.month(d.string(forKey: "ay") ?? String(LogStore.dayName(Date()).prefix(7)))]
        case "donem": return Nav.launched().map { [.period($0)] } ?? []
        case "kayit": return [.record(d.string(forKey: "kayit") ?? "")]
        case "kayit-gun": return [.part([d.string(forKey: "kayit") ?? ""], d.string(forKey: "kayitGun") ?? "")]
        default: return []
        }
    }
}

/// Arkada tek harita, önünde kart. Kart yarım ya da tam boyda durur; aşağı
/// çekilince gezinme çubuğuna dek küçülür. Çubuk kartın içindedir ve hiç kapanmaz.
struct RootView: View {
    @Environment(Recorder.self) private var recorder
    @Environment(\.scenePhase) private var phase
    @State private var stage = MapStage.shared
    @Bindable private var nav = Nav.shared
    /// Kayıt sürerken uygulama arkada da uyumaz: harita ayakta kalsa telefonu yorardı.
    @State private var asleep = false

    private let started = ProcessInfo.processInfo.systemUptime

    var body: some View {
        GeometryReader { g in
            let room = g.size.height + g.safeAreaInsets.bottom
            ZStack(alignment: .top) {
                if asleep { Color(.systemBackground).ignoresSafeArea() } else {
                    StageMap(scene: stage.scene, satellite: stage.satelliteNow, look: stage.lineLook, bottom: max(0, covered(room) - g.safeAreaInsets.bottom), locate: stage.locate).ignoresSafeArea()
                    HStack(alignment: .top) { settings; Spacer(); controls }.padding(.horizontal, 16).padding(.top, 8)
                }
            }
        }
        .sheet(isPresented: .constant(true)) {
            panel
                .onAppear { Logger(subsystem: "gpxer", category: "ekran").notice("kart açıldı: \(ProcessInfo.processInfo.systemUptime - started) sn") }
                .presentationDetents([Nav.peek, Nav.edge, Nav.half, .large], selection: $nav.detent)
                .presentationBackgroundInteraction(.enabled(upThrough: Nav.half))
                .presentationContentInteraction(.scrolls)
                .presentationBackground(Color(.systemGroupedBackground))
                .presentationDragIndicator(.visible)
                .interactiveDismissDisabled()
                .onChange(of: nav.detent) { nav.resized(from: $0, to: $1) }
                .onChange(of: nav.front) { nav.opened(from: $0, to: $1) }
        }
        // Benzetici denemesi: `-cek YES` kartı parmakla kısa çekilmiş gibi bırakır.
        .task {
            guard UserDefaults.standard.bool(forKey: "cek") else { return }
            try? await Task.sleep(for: .seconds(6))
            nav.detent = Nav.edge
        }
        #if targetEnvironment(simulator)
        // `-uyut SANİYE`: uygulama arkaya geçip dönmüş gibi haritayı kaldırıp yeniden kurar.
        .task {
            let s = UserDefaults.standard.double(forKey: "uyut")
            guard s > 0 else { return }
            try? await Task.sleep(for: .seconds(s))
            asleep = true
            try? await Task.sleep(for: .seconds(1))
            asleep = false
        }
        // `-dokun KAYIT`: listeden o kayda dokunulmuş gibi açar; `-dokunGeri YES` sonra geri döner.
        .task {
            guard let id = UserDefaults.standard.string(forKey: "dokun") else { return }
            try? await Task.sleep(for: .seconds(5))
            nav.today.append(.record(id))
            guard UserDefaults.standard.bool(forKey: "dokunGeri") else { return }
            try? await Task.sleep(for: .seconds(4))
            nav.today.removeAll()
        }
        // `-gez YES`: sekmeler arasında gidip gelir; Geçmiş'e her girişte bellek büyümemeli.
        .task {
            guard UserDefaults.standard.bool(forKey: "gez") else { return }
            for i in 0..<14 {
                try? await Task.sleep(for: .seconds(4))
                nav.tab = i % 2 == 0 ? .today : .history
            }
        }
        #endif
        // Rota izleme başlayınca bugüne dönülür.
        .onChange(of: recorder.guide?.id) { _, g in if g != nil { nav.tab = .today; nav.show() } }
        .onAppear {
            Theme.current.apply()
            #if targetEnvironment(simulator)
            FrameMeter.shared.run()
            #endif
        }
        .task(id: phase) {
            guard phase == .background else {
                asleep = false
                while phase == .active, !Task.isCancelled {
                    LoadMeter.shared.peek()
                    try? await Task.sleep(for: .seconds(10))
                }
                return
            }
            // Sistem uygulama değiştirici için ekranın resmini çeksin diye beklenir.
            try? await Task.sleep(for: .seconds(2))
            guard !Task.isCancelled else { return }
            asleep = true
            try? await Task.sleep(for: .seconds(2))
            if !Task.isCancelled { LoadMeter.shared.rest() }
        }
    }

    /// Kartın örttüğü yükseklik; tam boyda harita zaten görünmez, yeri değişmesin.
    private func covered(_ room: CGFloat) -> CGFloat { nav.folded ? 96 : room * 0.5 }

    private var panel: some View {
        // Kart küçükken seçili sekmeye yeniden dokunmak da kartı açar.
        TabView(selection: Binding(get: { nav.tab }, set: { t in
            // Bugün'deyken Bugün'e dokunmak başka günden bugüne döndürür.
            if t == .today, nav.tab == .today, !nav.folded, nav.today.isEmpty { nav.backToToday() }
            nav.tab = t
            if nav.folded { nav.show() }
        })) {
            Tab(AppTab.today.title, systemImage: AppTab.today.icon, value: AppTab.today) { page(TodayView()) }
            Tab(AppTab.history.title, systemImage: AppTab.history.icon, value: AppTab.history) { page(HistoryView()) }
            Tab(AppTab.places.title, systemImage: AppTab.places.icon, value: AppTab.places) { page(PlacesTab()) }
            Tab(AppTab.passport.title, systemImage: AppTab.passport.icon, value: AppTab.passport) { page(PassportView()) }
        }
        // Çekerken her karede değil, yalnızca eşik geçilince çalışır.
        .onGeometryChange(for: Bool.self) { $0.size.height < 150 } action: { nav.low = $0 }
        .sheet(isPresented: $nav.settings) { SettingsView() }
    }

    /// Kart çubuğa dek küçülünce ekranın başlığı çubuğun arkasında görünmesin.
    /// Açılırken beklemeden görünür; arkadaki renk kartınkidir, beyaz yanıp sönmez.
    private func page(_ screen: some View) -> some View {
        ZStack {
            Color(.systemGroupedBackground).ignoresSafeArea()
            screen.opacity(nav.low ? 0 : 1).animation(nav.low ? .easeOut(duration: 0.15) : nil, value: nav.low).accessibilityHidden(nav.low)
        }
    }

    private var settings: some View {
        Button { nav.settings = true } label: { control("gearshape") }
            .accessibilityLabel("Ayarlar")
            .tint(.primary)
            .glass(Circle())
    }

    /// Haritanın düğmeleri tek cam parçada durur.
    private var controls: some View {
        VStack(spacing: 0) {
            Menu {
                Picker("Harita", selection: $stage.look) { ForEach(MapLook.allCases, id: \.self) { Label($0.title, systemImage: $0.icon).tag($0) } }
                Toggle("Ham GPS Ölçümleri", systemImage: "circle.dotted", isOn: .init(get: { recorder.showsRaw }, set: { recorder.showsRaw = $0 }))
            } label: { control("map") }
            .accessibilityLabel("Harita görünümü")
            Button { stage.goToUser() } label: { control("location") }.accessibilityLabel("Bulunduğum yer")
        }
        .tint(.primary)
        .glass(Capsule())
    }

    private func control(_ name: String) -> some View {
        Image(systemName: name).font(.body.weight(.medium)).frame(width: 44, height: 48).contentShape(.rect)
    }
}
