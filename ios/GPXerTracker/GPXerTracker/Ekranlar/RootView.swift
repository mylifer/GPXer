import OSLog
import SwiftUI
import TrackerCore

enum AppTab: Int {
    case today, history, places, passport

    var title: String {
        switch self {
        case .today: "Bugün"
        case .history: "Geçmiş"
        case .places: "Yerler"
        case .passport: "Pasaport"
        }
    }
}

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

/// Arkada tek harita, önünde kart. Kart üç boyda durur; aşağı çekilince bütünüyle
/// kapanır ve yalnızca harita kalır. Sekmeler kartın içindedir.
struct RootView: View {
    @Environment(Recorder.self) private var recorder
    @Environment(\.scenePhase) private var phase
    @State private var stage = MapStage.shared
    @Bindable private var nav = Nav.shared
    /// Kayıt sürerken uygulama arkada da uyumaz: harita ayakta kalsa telefonu yorardı.
    @State private var asleep = false

    private let started = ProcessInfo.processInfo.systemUptime
    private static let lowHeight = 160.0
    private static let low = PresentationDetent.height(lowHeight)

    var body: some View {
        GeometryReader { g in
            let room = g.size.height + g.safeAreaInsets.bottom
            ZStack(alignment: .topTrailing) {
                if asleep { Color(.systemBackground).ignoresSafeArea() } else {
                    StageMap(scene: stage.scene, satellite: stage.look == .satellite || stage.scene.satellite, bottom: max(0, covered(room) - g.safeAreaInsets.bottom), locate: stage.locate).ignoresSafeArea()
                    controls.padding(.trailing, 16).padding(.top, 8)
                }
                if !nav.open {
                    reopen.frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .bottom).padding(.bottom, 8).transition(.move(edge: .bottom).combined(with: .opacity))
                    // Bugün'ün ekranı yokken de canlı iz sürsün.
                    if nav.tab == .today, nav.today.isEmpty { Color.clear.frame(width: 0, height: 0).stage(TodayView.scene(recorder)) }
                }
            }
            .animation(.smooth, value: nav.open)
        }
        .sheet(isPresented: $nav.open) {
            panel
                .onAppear { Logger(subsystem: "gpxer", category: "ekran").notice("kart açıldı: \(ProcessInfo.processInfo.systemUptime - started) sn") }
                .presentationDetents([Self.low, Nav.half, .large], selection: $nav.detent)
                .presentationBackgroundInteraction(.enabled(upThrough: Nav.half))
                .presentationContentInteraction(.scrolls)
                .presentationBackground(Color(.systemGroupedBackground))
                .presentationDragIndicator(.visible)
        }
        // Rota izleme başlayınca bugüne dönülür.
        .onChange(of: recorder.guide?.id) { _, g in if g != nil { nav.tab = .today; nav.show() } }
        .task(id: phase) {
            guard phase == .background else { asleep = false; return }
            // Sistem uygulama değiştirici için ekranın resmini çeksin diye beklenir.
            try? await Task.sleep(for: .seconds(2))
            if !Task.isCancelled { asleep = true }
        }
    }

    /// Kartın örttüğü yükseklik; tam boyda harita zaten görünmez, yeri değişmesin.
    private func covered(_ room: CGFloat) -> CGFloat { !nav.open ? 0 : nav.detent == Self.low ? Self.lowHeight : room * 0.5 }

    private var panel: some View {
        TabView(selection: $nav.tab) {
            Tab(AppTab.today.title, systemImage: "location.fill", value: AppTab.today) { TodayView() }
            Tab(AppTab.history.title, systemImage: "clock.fill", value: AppTab.history) { HistoryView() }
            Tab(AppTab.places.title, systemImage: "mappin.and.ellipse", value: AppTab.places) { PlacesTab() }
            Tab(AppTab.passport.title, systemImage: "globe.europe.africa.fill", value: AppTab.passport) { PassportView() }
        }
    }

    /// Kapalı kartı geri getirir: dokunulur ya da yukarı çekilir.
    private var reopen: some View {
        Button { nav.show() } label: {
            Label(nav.tab.title, systemImage: "chevron.up").font(.headline).padding(.horizontal, 20).frame(minHeight: 48).contentShape(.capsule)
        }
        .tint(.primary)
        .glass(Capsule())
        .simultaneousGesture(DragGesture(minimumDistance: 12).onEnded { if $0.translation.height < -20 { nav.show() } })
        .accessibilityHint("Kartı açar")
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
