import SwiftUI
import TrackerCore

enum AppTab: Int { case days, passport, archive, search }

/// Uygulamanın her yerinden geçilen ekranlar.
enum Route: Hashable {
    case day(String), places, place(String), journeys, journey(String), calendar, regions, record(String)

    @MainActor @ViewBuilder var screen: some View {
        switch self {
        case .day(let d): DayView(day: d)
        case .places: PlacesView()
        case .place(let id): PlaceDetail(id: id)
        case .journeys: JourneysView()
        case .journey(let id): JourneyView(id: id)
        case .calendar: CalendarView()
        case .regions: RegionsView()
        case .record(let id): RecordView(id: id)
        }
    }

    /// Benzetici denemesi: `-gun 2026-12-22` ya da `-ac takvim` doğrudan açar.
    static func launch(_ tab: AppTab) -> [Route] {
        let d = UserDefaults.standard, open = d.string(forKey: "ac")
        if tab == .days {
            if let g = d.string(forKey: "gun") { return [.day(g)] }
            switch open {
            case "yerler": return [.places]
            case "takvim": return [.calendar]
            case "gezi": return [.journeys, .journey("deneme")]
            default: break
            }
        }
        return tab == .passport && open == "bolge" ? [.regions] : []
    }
}

/// Arkada tek harita, önünde hiç kapanmayan yüzen kart. Sekmeler kartın içindedir.
struct RootView: View {
    @Environment(Recorder.self) private var recorder
    @Environment(\.scenePhase) private var phase
    @State private var stage = MapStage.shared
    /// Benzetici denemesi: `-sekme 1` o sekmeyle açar.
    @State private var tab = AppTab(rawValue: UserDefaults.standard.integer(forKey: "sekme")) ?? .days
    @State private var detent = UserDefaults.standard.bool(forKey: "buyuk") ? PresentationDetent.large : RootView.half
    /// Kayıt sürerken uygulama arkada da uyumaz: harita ayakta kalsa telefonu yorardı.
    @State private var asleep = false
    @State private var note: UserNote?

    static let half = PresentationDetent.fraction(0.56)
    private static let low = PresentationDetent.height(190)

    var body: some View {
        GeometryReader { g in
            let height = g.size.height + g.safeAreaInsets.top + g.safeAreaInsets.bottom
            ZStack(alignment: .topTrailing) {
                if asleep { Design.panel.ignoresSafeArea() } else {
                    StageMap(scene: stage.scene, satellite: satellite, bottom: detent == Self.low ? 190 : height * 0.56, locate: stage.locate).ignoresSafeArea()
                    buttons.padding(.trailing, 16).padding(.top, 6)
                }
            }
        }
        .sheet(isPresented: .constant(true)) {
            panel
                .presentationDetents([Self.low, Self.half, .large], selection: $detent)
                .presentationBackgroundInteraction(.enabled(upThrough: Self.half))
                .presentationContentInteraction(.scrolls)
                .presentationBackground(Design.panel)
                .presentationDragIndicator(.visible)
                .interactiveDismissDisabled()
                .sheet(item: $note) { NoteSheet(note: $0) }
        }
        .task(id: phase) {
            guard phase == .background else { asleep = false; return }
            // Sistem uygulama değiştirici için ekranın resmini çeksin diye beklenir.
            try? await Task.sleep(for: .seconds(2))
            if !Task.isCancelled { asleep = true }
        }
    }

    private var satellite: Bool {
        switch stage.look {
        case .auto: stage.scene.wide
        case .plain: false
        case .satellite: true
        }
    }

    private var panel: some View {
        TabView(selection: $tab) {
            Tab("Günlerim", systemImage: "point.topleft.down.to.point.bottomright.curvepath.fill", value: AppTab.days) { DaysView() }
            Tab("Pasaport", systemImage: "person.text.rectangle.fill", value: AppTab.passport) { PassportView() }
            Tab("Arşiv", systemImage: "archivebox.fill", value: AppTab.archive) { ArchiveView() }
            Tab(value: AppTab.search, role: .search) { SearchView() }
        }
        .tint(Design.accent)
        // Rota izleme başlayınca kayıt kartına dönülür.
        .onChange(of: recorder.guide?.id) { _, g in if g != nil { tab = .days; detent = Self.half } }
        // Arama klavyesi yarım kartı doldururdu.
        .onChange(of: tab) { old, t in if t == .search { detent = .large } else if old == .search { detent = Self.half } }
    }

    private var buttons: some View {
        VStack(spacing: 10) {
            Menu {
                Picker("Harita", selection: $stage.look) { ForEach(MapLook.allCases, id: \.self) { Text($0.title).tag($0) } }
                Toggle("Ham GPS ölçümleri", systemImage: "circle.dotted", isOn: .init(get: { recorder.showsRaw }, set: { recorder.showsRaw = $0 }))
            } label: { icon("map.fill") }
            .accessibilityLabel("Harita görünümü")
            Button { stage.goToUser() } label: { icon("location.fill") }.accessibilityLabel("Bulunduğum yer")
            Button {
                guard let h = recorder.here else { return }
                note = UserNote(t: Date().timeIntervalSince1970, lat: h.lat, lon: h.lon, text: "")
            } label: { icon("square.and.pencil") }
            .accessibilityLabel("Buraya not")
            .disabled(recorder.recording == false)
        }
        .tint(.primary)
    }

    private func icon(_ n: String) -> some View {
        Image(systemName: n).font(.system(size: 18, weight: .semibold)).frame(width: 48, height: 48).contentShape(.circle).glass(Circle())
    }
}
