import SwiftUI
import TrackerCore

/// Günler sekmesinden açılan ekranlar.
enum DaysRoute: Hashable {
    case day(String), summary, places, place(String), journeys, journey(String), calendar

    /// Benzetici denemesi: `-gun 2026-12-22` ya da `-ac ozet` doğrudan açar.
    static var launch: [DaysRoute] {
        let d = UserDefaults.standard
        if let g = d.string(forKey: "gun") { return [.day(g)] }
        switch d.string(forKey: "ac") {
        case "ozet": return [.summary]
        case "yerler": return [.places]
        case "takvim": return [.calendar]
        case "gezi": return [.journeys, .journey("deneme")]
        default: return []
        }
    }
}

struct DaysView: View {
    @State private var days: [String] = []
    @State private var path = DaysRoute.launch
    @State private var query = ""

    var body: some View {
        NavigationStack(path: $path) {
            List {
                if query.trimmingCharacters(in: .whitespaces).isEmpty {
                    OnThisDay()
                    Section {
                        NavigationLink(value: DaysRoute.calendar) { Label("O gün neredeydim?", systemImage: "calendar") }
                        NavigationLink(value: DaysRoute.summary) { Label("Özet", systemImage: "chart.bar.fill") }
                        NavigationLink(value: DaysRoute.places) { Label("Yerler", systemImage: "mappin.and.ellipse") }
                        NavigationLink(value: DaysRoute.journeys) { Label("Geziler", systemImage: "suitcase.fill") }
                    }
                    Section("Günler") {
                        ForEach(days, id: \.self) { d in NavigationLink(value: DaysRoute.day(d)) { DayRow(day: d) } }
                        if days.isEmpty { Text("Henüz kayıt yok. Kayıt sekmesinden başlatın.").foregroundStyle(.secondary) }
                    }
                } else {
                    SearchResults(query: query)
                }
            }
            .searchable(text: $query, prompt: "Yer, ilçe ya da not")
            .navigationTitle("Günler")
            .navigationDestination(for: DaysRoute.self) { r in
                switch r {
                case .day(let d): DayView(day: d)
                case .summary: SummaryView()
                case .places: PlacesView()
                case .place(let id): PlaceDetail(id: id)
                case .journeys: JourneysView()
                case .journey(let id): JourneyView(id: id)
                case .calendar: CalendarView()
                }
            }
            .onAppear { days = LogStore.localDays() }
        }
    }
}

struct DayRow: View {
    let day: String
    @State private var track: [Segment]?

    var body: some View {
        HStack {
            VStack(alignment: .leading, spacing: 2) {
                Text(LogStore.date(day)?.formatted(.dateTime.day().month(.wide).weekday(.wide)) ?? day).font(.headline)
                if let track { Text(summary(track)).font(.subheadline).foregroundStyle(.secondary).lineLimit(1) }
            }
            Spacer()
            if let track { Text(Fmt.distance(track.distance)).monospacedDigit().foregroundStyle(.secondary) } else { ProgressView() }
        }
        .task(id: AppData.shared.edits.count) {
            guard let d = LogStore.date(day) else { return }
            let edits = AppData.shared.edits
            track = await Task.detached { LogStore.track(localDay: d, edits: edits) }.value
        }
    }

    /// "Ev → İş → Ev"
    private func summary(_ t: [Segment]) -> String {
        var names: [String] = []
        for i in DayFlow.items(t) where i.kind == .stay {
            let n = AppData.shared.name(at: i.start.lat, i.start.lon)
            if names.last != n { names.append(n) }
        }
        return names.isEmpty ? "Duruş yok" : names.joined(separator: " → ")
    }
}

/// Geçen yıllarda bugün: telefonun kendi günleri ve arşiv.
private struct OnThisDay: View {
    private struct Found: Identifiable {
        let id: String
        let year: Int
        let title: String
        let meters: Double
        let day: String?
        let record: ArchiveRecord?
    }

    private var found: [Found] {
        let cal = Calendar.current, now = cal.dateComponents([.year, .month, .day], from: Date())
        var out: [Found] = [], own = Set<String>()
        for d in History.shared.days {
            guard let date = LogStore.date(d.day) else { continue }
            let c = cal.dateComponents([.year, .month, .day], from: date)
            guard c.month == now.month, c.day == now.day, c.year != now.year else { continue }
            own.insert(d.day)
            let names = d.districts.prefix(2).map { $0.components(separatedBy: ", ")[0] }
            out.append(Found(id: d.day, year: c.year ?? 0, title: names.isEmpty ? "Kayıtlı gün" : names.joined(separator: ", "), meters: d.meters, day: d.day, record: nil))
        }
        for r in Archive.shared.records {
            guard let s = r.start else { continue }
            let date = Date(timeIntervalSince1970: s), c = cal.dateComponents([.year, .month, .day], from: date)
            guard c.month == now.month, c.day == now.day, c.year != now.year, !own.contains(LogStore.dayName(date)) else { continue }
            out.append(Found(id: r.id, year: c.year ?? 0, title: r.name, meters: r.distance, day: nil, record: r))
        }
        return out.sorted { $0.year > $1.year }
    }

    var body: some View {
        let list = Array(found.prefix(5))
        if !list.isEmpty {
            Section("Geçen yıllarda bugün") {
                ForEach(list) { f in
                    if let d = f.day {
                        NavigationLink(value: DaysRoute.day(d)) { row(f) }
                    } else if let r = f.record {
                        NavigationLink { RecordView(record: r) } label: { row(f) }
                    }
                }
            }
        }
    }

    private func row(_ f: Found) -> some View {
        HStack {
            Text(String(f.year)).font(.headline).foregroundStyle(.tint)
            Text(f.title).lineLimit(1)
            Spacer()
            Text(Fmt.distance(f.meters)).monospacedDigit().foregroundStyle(.secondary)
        }
    }
}

/// Yer, ilçe, not ve arşiv kayıtlarında arama.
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

    var body: some View {
        let places = places, notes = notes, days = days, records = records
        if !places.isEmpty {
            Section("Yerler") { ForEach(places) { p in NavigationLink(value: DaysRoute.place(p.id)) { PlaceRow(place: p, from: nil) } } }
        }
        if !notes.isEmpty {
            Section("Notlar") {
                ForEach(notes) { n in
                    NavigationLink(value: DaysRoute.day(LogStore.dayName(Date(timeIntervalSince1970: n.t)))) {
                        VStack(alignment: .leading, spacing: 2) {
                            Text(n.title).lineLimit(2)
                            Text(data.name(at: n.lat, n.lon) + " · " + Date(timeIntervalSince1970: n.t).formatted(date: .abbreviated, time: .shortened))
                                .font(.subheadline).foregroundStyle(.secondary)
                        }
                    }
                }
            }
        }
        if !days.isEmpty { Section("Günler") { ForEach(days) { d in NavigationLink(value: DaysRoute.day(d.day)) { DayRow(day: d.day) } } } }
        if !records.isEmpty {
            Section("Arşiv") { ForEach(records) { r in NavigationLink { RecordView(record: r) } label: { RecordRow(record: r) } } }
        }
        if places.isEmpty, notes.isEmpty, days.isEmpty, records.isEmpty {
            if History.shared.loading { ProgressView() } else { Text("“\(query)” bulunamadı.").foregroundStyle(.secondary) }
        }
    }
}
