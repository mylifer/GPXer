import SwiftUI
import TrackerCore

/// İlk sekme: şu anki durum ve bütün günler; haritada bugünün izi.
struct DaysView: View {
    @Environment(Recorder.self) private var recorder
    @State private var days: [String] = []
    @State private var path = Route.launch(.days)
    @State private var settings = UserDefaults.standard.string(forKey: "ac") == "ayarlar"
    private var history: History { .shared }

    var body: some View {
        let known = Dictionary(history.days.map { ($0.day, $0) } + [today].compactMap { $0 }.map { ($0.day, $0) }, uniquingKeysWith: { $1 })
        NavigationStack(path: $path) {
            List {
                NowCard().panelRow(4)
                links.listRowBackground(Color.clear).listRowSeparator(.hidden).listRowInsets(.init(top: 8, leading: 0, bottom: 8, trailing: 0))
                OnThisDay()
                ForEach(months, id: \.name) { m in
                    HStack(alignment: .firstTextBaseline) {
                        Text(m.name).font(.title3.bold())
                        Spacer()
                        Text("\(m.days.count) gün").font(.subheadline).foregroundStyle(.secondary)
                    }
                    .panelRow(8)
                    ForEach(m.days, id: \.self) { d in
                        NavigationLink(value: Route.day(d)) { DayRow(day: d, summary: known[d]) }.panelRow(9)
                    }
                }
                if days.isEmpty { Text("Henüz kayıt yok. “Kaydı başlat”a dokunun.").foregroundStyle(.secondary).panelRow() }
            }
            .panelList()
            .navigationTitle("Günlerim")
            .toolbarTitleDisplayMode(.inlineLarge)
            .toolbar {
                ToolbarItemGroup(placement: .topBarTrailing) {
                    Button("O gün neredeydim?", systemImage: "calendar") { path.append(.calendar) }.tint(.primary)
                    Button("Ayarlar", systemImage: "gearshape") { settings = true }.tint(.primary)
                }
            }
            .stage(scene)
            .navigationDestination(for: Route.self) { $0.screen }
            .onAppear { days = LogStore.localDays() }
            .onChange(of: history.days.count) { days = LogStore.localDays() }
            .sheet(isPresented: $settings) { SettingsView() }
        }
    }

    /// Bugünün özeti ekrandaki izden: `History` yarım saatte bir yenilenir.
    private var today: DaySummary? {
        guard recorder.drawn > 0, !recorder.today.isEmpty else { return nil }
        let data = AppData.shared
        return DaySummary(day: LogStore.dayName(Date()), items: DayFlow.items(recorder.today, fixes: data.fixes, airports: data.airports), track: recorder.today, districts: data.districts)
    }

    private struct Month { let name: String; var days: [String] }

    private var months: [Month] {
        var out: [Month] = []
        for d in days {
            guard let date = LogStore.date(d) else { continue }
            let n = date.formatted(.dateTime.month(.wide).year())
            if out.last?.name == n { out[out.count - 1].days.append(d) } else { out.append(Month(name: n, days: [d])) }
        }
        return out
    }

    private var links: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 8) {
                chip("Yerler", "mappin.and.ellipse", .places)
                chip("Geziler", "suitcase.fill", .journeys)
                chip("Takvim", "calendar", .calendar)
                chip("Bölgeler", "map.fill", .regions)
            }
            .padding(.horizontal, 20)
        }
    }

    private func chip(_ title: String, _ icon: String, _ r: Route) -> some View {
        Button { path.append(r) } label: {
            Label(title, systemImage: icon).font(.subheadline.weight(.semibold)).padding(.horizontal, 14).padding(.vertical, 10).outlined(18)
        }
        .buttonStyle(.plain)
    }

    /// Bugün: canlı iz ve bulunulan yer.
    private var scene: MapScene {
        var s = MapScene(key: "canli-\(recorder.drawn)-\(recorder.showsRaw)-\(recorder.guide?.id.uuidString ?? "")", user: true, fit: .user, fitKey: "canli")
        if let g = recorder.guide {
            s.lines.append(.init(id: "rota-\(g.id)", parts: [g.follower.line.flatMap { [$0.lat, $0.lon] }], color: .systemOrange, width: 9, alpha: 0.75))
        }
        s.lines.append(.init(id: "bugun-\(recorder.drawn)", parts: recorder.today.flat, color: UIColor(Design.accent), width: 6))
        if recorder.showsRaw {
            // Her ölçüm kısa bir çizgidir: binlerce ayrı daireden hafiftir.
            let raw = recorder.rawToday.suffix(1500).map { [$0.lat, $0.lon, $0.lat + 0.000004, $0.lon] }
            s.lines.append(.init(id: "ham-\(recorder.drawn)", parts: raw, color: .systemRed, width: 5, alpha: 0.6, edge: false))
        }
        return s
    }
}

/// "Şu an": kaydın durumu, bugünün yolu, izlenen rota ve başlat/durdur.
private struct NowCard: View {
    @Environment(Recorder.self) private var recorder
    @State private var confirmStop = false

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            ForEach(recorder.warnings, id: \.self) { w in
                Label(w, systemImage: "exclamationmark.triangle.fill").font(.footnote).foregroundStyle(.orange)
            }
            HStack(alignment: .top, spacing: 12) {
                RoundIcon(name: icon, color: recorder.recording ? (recorder.resting ? Design.accent : Design.good) : .gray, side: 42)
                VStack(alignment: .leading, spacing: 2) {
                    Text(recorder.recording ? gps : "Başlatınca ekran kapalıyken de sürer").font(.subheadline).foregroundStyle(.secondary).lineLimit(2)
                    Text(recorder.statusText).font(.title3.bold())
                    if let p = place { Text(p).font(.subheadline.weight(.medium)).foregroundStyle(Design.good).lineLimit(1) }
                }
                Spacer(minLength: 6)
                VStack(alignment: .trailing, spacing: 2) {
                    Text("Bugün").font(.subheadline).foregroundStyle(.secondary)
                    Text(Fmt.distance(recorder.today.distance)).font(.title3.bold()).monospacedDigit()
                    if let h = recorder.heart, Date().timeIntervalSince1970 - h.t < 120 {
                        Label("\(Int(h.bpm))", systemImage: "heart.fill").font(.subheadline).foregroundStyle(.red).monospacedDigit()
                    }
                }
            }
            if let g = recorder.guide { guideRow(g) }
            Button {
                if recorder.recording { confirmStop = true } else { recorder.start() }
            } label: {
                Label(recorder.recording ? "Kaydı durdur" : "Kaydı başlat", systemImage: recorder.recording ? "stop.fill" : "record.circle")
                    .font(.body.weight(.semibold)).frame(maxWidth: .infinity).padding(.vertical, 12)
                    .foregroundStyle(recorder.recording ? Color.red : .white)
                    .background(recorder.recording ? Color.red.opacity(0.13) : Design.accent, in: .rect(cornerRadius: 15))
            }
            .buttonStyle(.plain)
        }
        .padding(16)
        .outlined(24)
        .confirmationDialog("Kayıt durdurulsun mu?", isPresented: $confirmStop, titleVisibility: .visible) {
            Button("Durdur", role: .destructive) { recorder.stop() }
        } message: { Text("Yeniden başlatana kadar gittiğiniz yerler kaydedilmez.") }
    }

    private var icon: String {
        guard recorder.recording else { return "pause.fill" }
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

    /// Durulan yerin adı.
    private var place: String? {
        guard recorder.recording, recorder.resting, recorder.drawn > 0, let h = recorder.here else { return nil }
        return AppData.shared.name(at: h.lat, h.lon)
    }

    private func guideRow(_ g: Guide) -> some View {
        let off = g.state?.isOff == true
        return HStack(spacing: 10) {
            Image(systemName: off ? "exclamationmark.triangle.fill" : "arrow.triangle.turn.up.right.diamond.fill").foregroundStyle(off ? .red : .orange)
            VStack(alignment: .leading, spacing: 2) {
                Text(g.name).font(.subheadline.bold()).lineLimit(1)
                Text(guideText(g)).font(.footnote).foregroundStyle(.secondary)
            }
            Spacer()
            Button("Bitir") { recorder.stopGuide() }.buttonStyle(.bordered)
        }
        .padding(12)
        .background(.orange.opacity(0.13), in: .rect(cornerRadius: 15))
    }

    private func guideText(_ g: Guide) -> String {
        guard let s = g.state else { return "Konum bekleniyor · \(Fmt.distance(g.follower.total))" }
        return s.isOff ? "Rotanın dışındasınız · \(Fmt.distance(s.off)) uzakta" : "Kalan \(Fmt.distance(s.remaining)) · GPS izleme bitene kadar açık"
    }

    private var gps: String {
        if recorder.mode == .sleep { return "Kayıtta · GPS uyuyor" }
        guard let f = recorder.lastFix else { return "Kayıtta · GPS aranıyor…" }
        return "Kayıtta · ±\(Int(f.acc.rounded())) m"
    }
}

/// Bir günün satırı: tarih, "Ev → İş → Ev", yol.
struct DayRow: View {
    let day: String
    /// Özeti henüz çıkarılmamış gün `nil`.
    let summary: DaySummary?

    var body: some View {
        let main = summary?.trips.max { $0.to - $0.from < $1.to - $1.from }?.mode
        HStack(spacing: 13) {
            RoundIcon(name: main?.icon ?? "mappin", color: main?.color ?? .gray)
            VStack(alignment: .leading, spacing: 2) {
                Overline(title)
                Text(route).font(.body.weight(.semibold)).lineLimit(1)
                if let s = summary, !s.trips.isEmpty {
                    Text("\(s.trips.count) yolculuk · \(Fmt.duration(s.trips.reduce(0) { $0 + $1.to - $1.from }))").font(.subheadline).foregroundStyle(.secondary)
                }
            }
            Spacer(minLength: 4)
            if let s = summary { Text(Fmt.distance(PeriodStats([s]).ground)).font(.body.weight(.semibold)).monospacedDigit() }
        }
        .contentShape(.rect)
    }

    private var title: String {
        guard let d = LogStore.date(day) else { return day }
        if Calendar.current.isDateInToday(d) { return "Bugün" }
        if Calendar.current.isDateInYesterday(d) { return "Dün" }
        return d.formatted(.dateTime.weekday(.abbreviated).day().month(.abbreviated).year())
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
    }

    private var found: [Found] {
        let cal = Calendar.current, now = cal.dateComponents([.year, .month, .day], from: Date())
        let tail = String(DayIndex.name(now).dropFirst(4))
        var out: [Found] = [], own = Set<String>()
        for d in History.shared.days where d.day.hasSuffix(tail) {
            guard let y = Int(d.day.prefix(4)), y != now.year else { continue }
            own.insert(d.day)
            let names = d.districts.prefix(2).map { $0.components(separatedBy: ", ")[0] }
            out.append(Found(id: d.day, year: y, title: names.isEmpty ? "Kayıtlı gün" : names.joined(separator: ", "), meters: PeriodStats([d]).ground, route: .day(d.day)))
        }
        for (day, list) in Archive.shared.byDay where day.hasSuffix(tail) && !own.contains(day) {
            guard let y = Int(day.prefix(4)), y != now.year else { continue }
            out += list.map { Found(id: $0.id, year: y, title: $0.name, meters: $0.distance, route: .record($0.id)) }
        }
        return out.sorted { ($0.year, $1.id) > ($1.year, $0.id) }
    }

    var body: some View {
        let list = Array(found.prefix(5))
        if !list.isEmpty {
            Text("Geçen yıllarda bugün").font(.title3.bold()).panelRow(8)
            ForEach(list) { f in
                NavigationLink(value: f.route) {
                    HStack(spacing: 12) {
                        Text(String(f.year)).font(.subheadline.bold()).monospacedDigit().foregroundStyle(.white).padding(.horizontal, 10).padding(.vertical, 6).background(Design.accent, in: .capsule)
                        Text(f.title).lineLimit(1)
                        Spacer()
                        Text(Fmt.distance(f.meters)).monospacedDigit().foregroundStyle(.secondary)
                    }
                }
                .panelRow(7)
            }
        }
    }
}

/// Yer, ilçe, not ve arşiv kayıtlarında arama.
struct SearchView: View {
    @State private var path: [Route] = []
    @State private var query = UserDefaults.standard.string(forKey: "ara") ?? ""

    var body: some View {
        NavigationStack(path: $path) {
            List {
                if query.trimmingCharacters(in: .whitespaces).isEmpty {
                    ContentUnavailableView("Yer, ilçe ya da not arayın", systemImage: "magnifyingglass", description: Text("Günleriniz, notlarınız ve arşivdeki kayıtlar birlikte aranır."))
                        .listRowBackground(Color.clear).listRowSeparator(.hidden)
                } else { SearchResults(query: query) }
            }
            .panelList()
            .navigationTitle("Ara")
            .toolbarTitleDisplayMode(.inlineLarge)
            .searchable(text: $query, prompt: "Yer, ilçe ya da not")
            .navigationDestination(for: Route.self) { $0.screen }
        }
    }
}

private struct SearchResults: View {
    let query: String
    private var data: AppData { .shared }

    private var places: [PlaceVisits] {
        let all = History.shared.places.filter { p in
            let district = data.districts?.nearestName(lat: p.lat, lon: p.lon) ?? ""
            return Finder.matches(query, p.name + " " + district)
        }
        return Array(all.sorted { $0.last > $1.last }.prefix(12))
    }

    private var notes: [UserNote] {
        Array(data.notes.filter { Finder.matches(query, $0.text + " " + data.name(at: $0.lat, $0.lon)) }.sorted { $0.t > $1.t }.prefix(20))
    }

    private var days: [DaySummary] { Array(History.shared.days.filter { d in d.districts.contains { Finder.matches(query, $0) } }.prefix(20)) }

    private var records: [ArchiveRecord] {
        Array(Archive.shared.records.filter { r in Finder.matches(query, r.name) || r.districts.contains { Finder.matches(query, $0) } }.prefix(30))
    }

    private func head(_ t: String) -> some View { Text(t).font(.title3.bold()).panelRow(8) }

    var body: some View {
        let places = places, notes = notes, days = days, records = records
        if !places.isEmpty {
            head("Yerler")
            ForEach(places) { p in NavigationLink(value: Route.place(p.id)) { PlaceRow(place: p, from: nil) }.panelRow(8) }
        }
        if !notes.isEmpty {
            head("Notlar")
            ForEach(notes) { n in
                NavigationLink(value: Route.day(LogStore.dayName(Date(timeIntervalSince1970: n.t)))) {
                    HStack(spacing: 13) {
                        RoundIcon(name: n.audio == nil ? "note.text" : "waveform", color: .orange)
                        VStack(alignment: .leading, spacing: 2) {
                            Text(n.title).lineLimit(2)
                            Text(data.name(at: n.lat, n.lon) + " · " + Date(timeIntervalSince1970: n.t).formatted(date: .abbreviated, time: .shortened))
                                .font(.subheadline).foregroundStyle(.secondary)
                        }
                    }
                }
                .panelRow(8)
            }
        }
        if !days.isEmpty {
            head("Günler")
            ForEach(days) { d in NavigationLink(value: Route.day(d.day)) { DayRow(day: d.day, summary: d) }.panelRow(9) }
        }
        if !records.isEmpty {
            head("Arşiv")
            ForEach(records) { r in NavigationLink(value: Route.record(r.id)) { RecordRow(record: r) }.panelRow(8) }
        }
        if places.isEmpty, notes.isEmpty, days.isEmpty, records.isEmpty {
            Group { if History.shared.loading { ProgressView() } else { Text("“\(query)” bulunamadı.").foregroundStyle(.secondary) } }.panelRow()
        }
    }
}
