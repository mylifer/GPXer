import SwiftUI
import TrackerCore

/// İlk sekme: şu anki durum, bugünün yolu ve akışı; haritada bugünün izi.
struct TodayView: View {
    @Environment(Recorder.self) private var recorder
    @Bindable private var nav = Nav.shared
    @State private var settings = UserDefaults.standard.string(forKey: "ac") == "ayarlar"
    @State private var note: UserNote?
    @State private var confirmStop = false
    private var data: AppData { .shared }
    private var name: String { LogStore.dayName(Date()) }

    var body: some View {
        // Bugünün akışı ekrandaki izden: `History` yarım saatte bir yenilenir.
        let items = recorder.drawn > 0 ? DayFlow.items(recorder.today, fixes: data.fixes, learned: data.learned, airports: data.airports) : []
        NavigationStack(path: $nav.today) {
            List {
                if !recorder.warnings.isEmpty {
                    Section {
                        ForEach(recorder.warnings, id: \.self) { w in
                            Label { Text(w).font(.subheadline) } icon: { Image(systemName: "exclamationmark.triangle.fill").foregroundStyle(.orange) }
                        }
                    }
                }
                Section {
                    ItemRow(icon: icon, color: recorder.recording ? (recorder.resting ? .blue : .green) : .gray, title: recorder.statusText, subtitle: detail)
                    Toggle("Konum Kaydı", isOn: .init(get: { recorder.recording }, set: { $0 ? recorder.start() : (confirmStop = true) }))
                } footer: {
                    if !recorder.recording { Text("Açtığınızda ekran kapalıyken de kaydeder.") }
                }
                if let g = recorder.guide { guide(g) }
                if !items.isEmpty {
                    // Henüz yola çıkılmadıysa sıfırlar gösterilmez.
                    if DayTotals(items).seconds > 0 { Section { DayCard(title: Date().formatted(.dateTime.day().month(.wide).weekday(.wide)), distance: Fmt.distance(DayTotals(items).meters), facts: Array(metrics(items).dropFirst()), strip: DayStrip(items, day: Date())).bareRow() } }
                    Section {
                        ForEach(items.suffix(4)) { i in
                            Button { nav.today.append(.day(name)) } label: { FlowRow(item: i, day: name, last: i.id == items.last?.id) }.buttonStyle(.plain)
                        }
                    } header: { SectionHead(title: "Günün Akışı", all: .day(name)) }
                }
                OnThisDay()
            }
            .screenList()
            .navigationTitle("Bugün")
            .toolbarTitleDisplayMode(.inlineLarge)
            .toolbar {
                ToolbarItemGroup(placement: .topBarTrailing) {
                    Button("Not Ekle", systemImage: "square.and.pencil") {
                        guard let h = recorder.here else { return }
                        note = UserNote(t: Date().timeIntervalSince1970, lat: h.lat, lon: h.lon, text: "")
                    }
                    .disabled(!recorder.recording)
                    Button("Ayarlar", systemImage: "gearshape") { settings = true }
                }
            }
            .stage(Self.scene(recorder))
            .navigationDestination(for: Route.self) { $0.screen }
            .sheet(isPresented: $settings) { SettingsView() }
            .sheet(item: $note) { NoteSheet(note: $0) }
            .confirmationDialog("Konum kaydı kapatılsın mı?", isPresented: $confirmStop, titleVisibility: .visible) {
                Button("Kaydı Kapat", role: .destructive) { recorder.stop() }
            } message: { Text("Yeniden açana kadar gittiğiniz yerler kaydedilmez.") }
        }
    }

    private var icon: String {
        guard recorder.recording else { return "location.slash.fill" }
        if recorder.resting { return "mappin" }
        if recorder.mode == .flight { return TravelMode.flight.icon }
        return switch recorder.motion {
        case .running: TravelMode.run.icon
        case .cycling: TravelMode.bike.icon
        case .automotive: TravelMode.vehicle.icon
        case .walking: TravelMode.foot.icon
        case .stationary, .unknown: "location.fill"
        }
    }

    /// Durulan yerin adı; yoldayken GPS'in durumu.
    private var detail: String? {
        guard recorder.recording else { return nil }
        if recorder.resting, recorder.drawn > 0, let h = recorder.here { return data.name(at: h.lat, h.lon) }
        guard let f = recorder.lastFix else { return "GPS aranıyor…" }
        return "Konum doğruluğu ±\(Int(f.acc.rounded())) m"
    }

    private func metrics(_ items: [DayItem]) -> [(label: String, value: String)] {
        var out = DayTotals(items).metrics
        if let h = recorder.heart, Date().timeIntervalSince1970 - h.t < 120 { out[2] = ("Nabız", "\(Int(h.bpm))") }
        return out
    }

    private func guide(_ g: Guide) -> some View {
        let off = g.state?.isOff == true
        return Section("Rota") {
            ItemRow(icon: off ? "exclamationmark" : "arrow.triangle.turn.up.right.diamond.fill", color: off ? .red : .orange, title: g.name, subtitle: guideText(g))
            Button("Rotayı Bitir", role: .destructive) { recorder.stopGuide() }
        }
    }

    private func guideText(_ g: Guide) -> String {
        guard let s = g.state else { return "Konum bekleniyor · \(Fmt.distance(g.follower.total))" }
        return s.isOff ? "Rotadan \(Fmt.distance(s.off)) uzaktasınız" : "Kalan \(Fmt.distance(s.remaining))"
    }

    /// Bugün: canlı iz ve bulunulan yer.
    static func scene(_ recorder: Recorder) -> MapScene {
        var s = MapScene(key: "canli-\(recorder.drawn)-\(recorder.showsRaw)-\(recorder.guide?.id.uuidString ?? "")", user: true, fit: .user, fitKey: "canli")
        if let g = recorder.guide {
            s.lines.append(.init(id: "rota-\(g.id)", parts: [g.follower.line.flatMap { [$0.lat, $0.lon] }], color: .systemOrange, width: 9, alpha: 0.75))
        }
        s.lines.append(.init(id: "bugun-\(recorder.drawn)", parts: recorder.today.flat, color: .systemBlue, width: 6))
        if recorder.showsRaw {
            // Her ölçüm kısa bir çizgidir: binlerce ayrı daireden hafiftir.
            let raw = recorder.rawToday.suffix(1500).map { [$0.lat, $0.lon, $0.lat + 0.000004, $0.lon] }
            s.lines.append(.init(id: "ham-\(recorder.drawn)", parts: raw, color: .systemRed, width: 5, alpha: 0.6, edge: false))
        }
        return s
    }
}

/// Bir günün toplamları.
struct DayTotals {
    private(set) var meters = 0.0
    private(set) var seconds = 0.0
    private(set) var walked = 0.0

    init(_ items: [DayItem]) {
        for i in items {
            guard case .trip(let m) = i.kind else { continue }
            // Uçuş yola sayılmaz: tek uçuş bütün günü ezmesin.
            if m != .flight { meters += i.distance }
            if m == .foot || m == .run { walked += i.distance }
            seconds += i.duration
        }
    }

    var metrics: [(label: String, value: String)] { [("Yol", Fmt.distance(meters)), ("Yolda", Fmt.duration(seconds)), ("Yürüyüş", Fmt.distance(walked))] }
}

/// Bir duruş ya da yolculuk.
struct FlowRow: View {
    let item: DayItem
    let day: String
    /// Günün son satırı: bugünse duruş hâlâ sürüyordur.
    let last: Bool

    var body: some View {
        switch item.kind {
        case .stay: ItemRow(icon: "mappin", color: .blue, title: AppData.shared.name(at: item.start.lat, item.start.lon), subtitle: times, value: Fmt.duration(item.duration))
        case .trip(let m):
            ItemRow(icon: m.icon, color: m.color, title: item.airports.isEmpty ? m.title : item.airports.map(Fmt.city).joined(separator: " → "),
                    subtitle: "\(times) · \(Fmt.duration(item.duration))", value: Fmt.distance(item.distance))
        case .gap(let g): ItemRow(icon: "questionmark", color: .gray, title: g.title, subtitle: times, value: Fmt.duration(item.duration))
        }
    }

    private var times: String {
        let now = last && day == LogStore.dayName(Date())
        return "\(Fmt.clock(item.from)) – \(now ? "şimdi" : Fmt.clock(item.to))"
    }
}

/// Bir günün satırı: tarih, "Ev → İş → Ev", yol.
struct DayRow: View {
    let day: String
    /// Özeti henüz çıkarılmamış gün `nil`.
    let summary: DaySummary?
    var thumb: Path?
    var slot = false

    var body: some View {
        let main = summary?.trips.max { $0.to - $0.from < $1.to - $1.from }?.mode
        ItemRow(icon: main?.icon ?? "mappin", color: main?.color ?? .gray, title: LogStore.date(day).map(Fmt.day) ?? day, subtitle: route, value: summary.map { Fmt.distance(PeriodStats([$0]).ground) },
                thumb: main == nil ? nil : thumb, slot: slot, mark: slot ? "iphone" : nil)
    }

    /// "Ev → İş → Ev"
    private var route: String {
        guard let s = summary else { return History.shared.loading ? "Okunuyor…" : "Kayıt sürüyor" }
        var names: [String] = []
        for x in s.stays {
            let n = AppData.shared.place(at: x.lat, x.lon)?.name ?? x.district?.components(separatedBy: ", ").first ?? "Duruş"
            if names.last != n { names.append(n) }
        }
        return names.isEmpty ? (s.trips.isEmpty ? "Kayıt yok" : "Yolda") : names.joined(separator: " → ")
    }
}

/// Geçen yıllarda bugün: telefonun kendi günleri ve arşiv.
private struct OnThisDay: View {
    private struct Found: Identifiable {
        let id: String
        let year: Int
        let title: String
        let meters: Double
        let route: Route
        let thumb: Path?
    }

    private var found: [Found] {
        let cal = Calendar.current, now = cal.dateComponents([.year, .month, .day], from: Date())
        let tail = String(DayIndex.name(now).dropFirst(4))
        var out: [Found] = [], own = Set<String>()
        for d in History.shared.days where d.day.hasSuffix(tail) {
            guard let y = Int(d.day.prefix(4)), y != now.year else { continue }
            own.insert(d.day)
            let names = d.districts.prefix(2).map { $0.components(separatedBy: ", ")[0] }
            out.append(Found(id: d.day, year: y, title: names.isEmpty ? "Kayıtlı gün" : names.joined(separator: ", "), meters: PeriodStats([d]).ground, route: .day(d.day), thumb: MapArt.thumb(History.shared.lines[d.day] ?? [])))
        }
        for (day, list) in Archive.shared.byDay where day.hasSuffix(tail) && !own.contains(day) {
            guard let y = Int(day.prefix(4)), y != now.year else { continue }
            out += list.prefix(5).map { Found(id: $0.id, year: y, title: $0.name, meters: $0.daily(day)[day] ?? 0, route: .record($0.id), thumb: MapArt.thumb($0.lines)) }
        }
        return out.sorted { ($0.year, $1.id) > ($1.year, $0.id) }
    }

    var body: some View {
        let list = Array(found.prefix(5))
        if !list.isEmpty {
            Section("Geçen Yıllarda Bugün") {
                ForEach(list) { f in
                    NavigationLink(value: f.route) { ItemRow(icon: "mappin", color: .indigo, title: String(f.year), subtitle: f.title, value: Fmt.distance(f.meters), thumb: f.thumb, slot: true) }
                }
            }
        }
    }
}
