import OSLog
import SwiftUI
import TrackerCore

enum AppTab: Int { case today, history, places, summary }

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

    /// Benzetici denemesi: `-gun 2026-12-22` ya da `-ac takvim` açılan sekmede doğrudan açar.
    static func launch(_ tab: AppTab) -> [Route] {
        let d = UserDefaults.standard
        guard d.integer(forKey: "sekme") == tab.rawValue else { return [] }
        if let g = d.string(forKey: "gun") { return [.day(g)] }
        switch d.string(forKey: "ac") {
        case "takvim": return [.calendar]
        case "gezi": return [.journeys, .journey("deneme")]
        case "bolge": return [.regions]
        default: return []
        }
    }
}

/// Arkada tek harita, önünde hiç kapanmayan kart. Sekmeler kartın içindedir.
struct RootView: View {
    @Environment(Recorder.self) private var recorder
    @Environment(\.scenePhase) private var phase
    @State private var stage = MapStage.shared
    /// Benzetici denemesi: `-sekme 1` o sekmeyle açar.
    @State private var tab = AppTab(rawValue: UserDefaults.standard.integer(forKey: "sekme")) ?? .today
    @State private var detent = UserDefaults.standard.bool(forKey: "buyuk") ? PresentationDetent.large : RootView.half
    /// Kayıt sürerken uygulama arkada da uyumaz: harita ayakta kalsa telefonu yorardı.
    @State private var asleep = false

    private let started = ProcessInfo.processInfo.systemUptime
    private static let half = PresentationDetent.fraction(0.5)
    private static let lowHeight = 160.0
    private static let low = PresentationDetent.height(lowHeight)

    var body: some View {
        GeometryReader { g in
            let height = g.size.height + g.safeAreaInsets.top + g.safeAreaInsets.bottom
            ZStack(alignment: .topTrailing) {
                if asleep { Color(.systemBackground).ignoresSafeArea() } else {
                    StageMap(scene: stage.scene, satellite: stage.look == .satellite, bottom: covered(height - g.safeAreaInsets.top) - g.safeAreaInsets.bottom, locate: stage.locate).ignoresSafeArea()
                    controls.padding(.trailing, 16).padding(.top, 8)
                }
            }
        }
        .sheet(isPresented: .constant(true)) {
            panel
                .onAppear { Logger(subsystem: "gpxer", category: "ekran").notice("kart açıldı: \(ProcessInfo.processInfo.systemUptime - started) sn") }
                .presentationDetents([Self.low, Self.half, .large], selection: $detent)
                .presentationBackgroundInteraction(.enabled(upThrough: Self.half))
                .presentationContentInteraction(.scrolls)
                .presentationBackground(Color(.systemGroupedBackground))
                .presentationDragIndicator(.visible)
                .interactiveDismissDisabled()
        }
        .task(id: phase) {
            guard phase == .background else { asleep = false; return }
            // Sistem uygulama değiştirici için ekranın resmini çeksin diye beklenir.
            try? await Task.sleep(for: .seconds(2))
            if !Task.isCancelled { asleep = true }
        }
    }

    /// Kartın örttüğü yükseklik; tam boyda harita zaten görünmez, yeri değişmesin.
    private func covered(_ room: CGFloat) -> CGFloat { detent == Self.low ? Self.lowHeight : room * 0.5 }

    private var panel: some View {
        TabView(selection: $tab) {
            Tab("Bugün", systemImage: "location.fill", value: AppTab.today) { TodayView() }
            Tab("Geçmiş", systemImage: "clock.fill", value: AppTab.history) { HistoryView() }
            Tab("Yerler", systemImage: "mappin.and.ellipse", value: AppTab.places) { PlacesTab() }
            Tab("Özet", systemImage: "chart.bar.fill", value: AppTab.summary) { SummaryView() }
        }
        // Rota izleme başlayınca bugüne dönülür.
        .onChange(of: recorder.guide?.id) { _, g in if g != nil { tab = .today; detent = Self.half } }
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
