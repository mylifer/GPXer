import SwiftUI
import TrackerCore

extension Road {
    /// Bütün yollar; telefonun günleri ve bilgisayarın kayıtları birlikte.
    @MainActor static func collect() async -> [Road] {
        let days = History.shared.days, records = Archive.shared.records, traces = Traces.shared.list
        let districts = AppData.shared.districts, countries = Regions.shared.countries
        return await Task.detached(priority: .userInitiated) {
            Road.list(days: days, records: records, traces: traces) { la, lo in
                if let n = districts?.nearestName(lat: la, lon: lo) { return n.components(separatedBy: ", ").last }
                return countries?.nearestName(lat: la, lon: lo).flatMap { $0 == "TR" ? nil : $0 }
            }
        }.value
    }

    /// Bunlardan biri değişince yeniden toplanır.
    @MainActor static var key: String { "\(Archive.shared.edition)|\(Traces.shared.edition)|\(History.shared.past)|\(AppData.shared.districts != nil)|\(Regions.shared.countries != nil)" }

    /// İl adı; yurt dışında iki harfli kodun ülkesi.
    nonisolated static func city(_ p: String) -> String { p.count == 2 ? Regions.country(p) : p }
    var title: String { "\(Self.city(a)) – \(Self.city(b))" }
}

/// Şehirler arasında gidip gelinen yollar: çok gidilenden aza.
struct RoadsView: View {
    struct Row: Identifiable, Sendable { let id: String; let title: String; let subtitle: String; let count: Int }
    struct Sums: Sendable {
        var rows: [Row] = []
        var facts: [Fact] = []
        var lines: [[Double]] = []
        var cities: [(id: String, lat: Double, lon: Double, name: String)] = []
    }

    let kept: TravelsView.Kept<Sums>
    @Environment(\.scenePhase) private var phase
    @State private var sums: Sums?

    var body: some View {
        List {
            TravelsView.Choice()
            if let s = sums {
                if s.rows.isEmpty {
                    ContentUnavailableView(History.shared.loading || Archive.shared.progress != nil || Traces.shared.left > 0 ? "Okunuyor…" : "Henüz şehirler arası yol yok", systemImage: "road.lanes").bareRow()
                } else {
                    Section { FactGrid(facts: s.facts) } footer: {
                        Text(Traces.shared.note ?? "Bir şehirde iki saatten az durduysanız mola sayılır, yol sürer. Süreye molalar dahildir.")
                    }
                    Section {
                        ForEach(s.rows) { r in
                            NavigationLink(value: Route.road(r.id)) { ItemRow(icon: "road.lanes", color: .blue, title: r.title, subtitle: r.subtitle, value: "\(r.count) kez") }
                        }
                    }
                }
            } else { ProgressView().frame(maxWidth: .infinity).bareRow() }
        }
        .screenList()
        .stage(scene)
        .task { Regions.shared.load(); Archive.shared.refreshIfOld() }
        .task(id: "\(Archive.shared.edition)|\(phase == .active)") { if phase == .active { Traces.shared.load(all: false) } }
        .task(id: Road.key) { await load() }
    }

    private var scene: MapScene {
        let s = sums ?? Sums(), key = "yollar-\(s.rows.count)-\(s.lines.count)-\(s.lines.reduce(0) { $0 + $1.count })"
        var m = MapScene(key: key, fitKey: "yollar-\(s.rows.isEmpty)")
        if s.lines.isEmpty { m.fit = .none; return m }
        m.lines = [.tracks(key, s.lines)]
        m.pins = s.cities.map { .init(id: $0.id, lat: $0.lat, lon: $0.lon, title: $0.name) }
        return m
    }

    private func load() async {
        let key = Road.key
        if kept.key == key, let v = kept.value { sums = v; return }
        let roads = await Road.collect(), lines = History.shared.lines, records = Archive.shared.records
        let r = await Task.detached(priority: .userInitiated) { () -> Sums in
            var s = Sums(), cities: [String: (lat: Double, lon: Double, n: Double)] = [:]
            let trips = roads.flatMap(\.trips)
            guard let top = roads.first else { return s }
            s.rows = roads.map { r in Row(id: r.id, title: r.title, subtitle: "En hızlı \(Fmt.duration(r.fastest.seconds)) · \(r.first.day.prefix(4))", count: r.trips.count) }
            s.facts = [Fact(label: "Yolculuk", value: trips.count.formatted()), Fact(label: "Toplam Mesafe", value: Fmt.distance(trips.reduce(0) { $0 + $1.meters })),
                       Fact(label: "Farklı Yol", value: roads.count.formatted()), Fact(label: "En Çok", value: "\(top.trips.count) kez", note: top.title)]
            for t in trips {
                for (n, la, lo) in [(t.from, t.ends[0], t.ends[1]), (t.to, t.ends[2], t.ends[3])] {
                    let c = cities[n] ?? (0, 0, 0)
                    cities[n] = (c.lat + la, c.lon + lo, c.n + 1)
                }
            }
            s.cities = cities.sorted { ($1.value.n, $0.key) < ($0.value.n, $1.key) }.prefix(40).map { (id: $0.key, lat: $0.value.lat / $0.value.n, lon: $0.value.lon / $0.value.n, name: Road.city($0.key)) }
            s.lines = Road.tracks(trips, phone: lines, records: records)
            return s
        }.value
        guard !Task.isCancelled else { return }
        sums = r
        kept.key = key
        kept.value = r
    }
}

/// İki şehir arasındaki bütün yolculuklar, yıl yıl.
struct RoadView: View {
    let id: String
    private struct Year: Identifiable, Sendable { let id: String; var trips: [RoadTrip] }
    private struct Sums: Sendable { var road: Road?; var years: [Year] = []; var lines: [[Double]] = [] }

    @Environment(\.scenePhase) private var phase
    @State private var sums: Sums?

    private var title: String { id.components(separatedBy: "|").map(Road.city).joined(separator: " – ") }

    var body: some View {
        List {
            if let s = sums {
                if let r = s.road {
                    Section { FactGrid(facts: facts(r)) } footer: { if let n = Traces.shared.note { Text(n) } }
                    ForEach(s.years) { y in
                        Section {
                            ForEach(y.trips) { t in NavigationLink(value: route(t)) { row(t) } }
                        } header: { SectionHead(title: y.id, detail: "\(y.trips.count) kez") }
                    }
                } else { ContentUnavailableView(History.shared.loading || Archive.shared.progress != nil ? "Okunuyor…" : "Bu yolda yolculuk yok", systemImage: "road.lanes").bareRow() }
            } else { ProgressView().frame(maxWidth: .infinity).bareRow() }
        }
        .screenList()
        .navigationTitle(sums?.road?.title ?? title)
        .navigationBarTitleDisplayMode(.inline)
        .stage(scene)
        .task { Regions.shared.load() }
        .task(id: "\(Archive.shared.edition)|\(phase == .active)") { if phase == .active { Traces.shared.load(all: false) } }
        .task(id: Road.key) { await load() }
    }

    private func facts(_ r: Road) -> [Fact] {
        let back = r.trips.count - r.there
        return [Fact(label: "Yolculuk", value: r.trips.count.formatted(), note: back > 0 ? "\(r.there) gidiş, \(back) dönüş" : nil), Fact(label: "En Hızlı", value: Fmt.duration(r.fastest.seconds)),
                Fact(label: "İlk", value: SpotView.date(r.first.day)), Fact(label: "Son", value: SpotView.date(r.trips[0].day)),
                Fact(label: "Ortalama Süre", value: Fmt.duration(r.trips.reduce(0) { $0 + $1.seconds } / Double(r.trips.count))), Fact(label: "Toplam Mesafe", value: Fmt.distance(r.trips.reduce(0) { $0 + $1.meters }))]
    }

    private func row(_ t: RoadTrip) -> some View {
        let phone = t.origins.first == .phone
        return ItemRow(icon: "arrow.right", color: phone ? .blue : .indigo, title: "\(Road.city(t.from)) → \(Road.city(t.to))", subtitle: "\(SpotView.date(t.day)) · \(Fmt.distance(t.meters))", value: Fmt.duration(t.seconds), mark: phone ? "iphone" : "desktopcomputer")
    }

    private func route(_ t: RoadTrip) -> Route {
        if case .record(let id)? = t.origins.first { Route.on(t.day, record: id) } else { .day(t.day) }
    }

    private var scene: MapScene {
        let s = sums ?? Sums(), key = "yol-\(id)-\(s.road?.trips.count ?? 0)-\(s.lines.count)"
        var m = MapScene(key: key, fitKey: "yol-\(id)-\(s.road != nil)")
        guard let r = s.road else { m.fit = .none; return m }
        m.lines = [.tracks(key, s.lines)]
        let f = r.first, e = f.ends
        m.pins = [.init(id: "a", lat: e[0], lon: e[1], title: Road.city(f.from)), .init(id: "b", lat: e[2], lon: e[3], title: Road.city(f.to))]
        let pad = 0.15 + 0.1 * max(abs(e[0] - e[2]), abs(e[1] - e[3]))
        m.fit = .box(MapScene.box(south: min(e[0], e[2]) - pad, west: min(e[1], e[3]) - pad, north: max(e[0], e[2]) + pad, east: max(e[1], e[3]) + pad))
        return m
    }

    private func load() async {
        let id = id, roads = await Road.collect(), lines = History.shared.lines, records = Archive.shared.records
        let r = await Task.detached(priority: .userInitiated) { () -> Sums in
            guard let road = roads.first(where: { $0.id == id }) else { return Sums() }
            var s = Sums(road: road)
            for t in road.trips {
                let y = String(t.day.prefix(4))
                if s.years.last?.id == y { s.years[s.years.count - 1].trips.append(t) } else { s.years.append(Year(id: y, trips: [t])) }
            }
            s.lines = Road.tracks(road.trips, phone: lines, records: records)
            return s
        }.value
        if !Task.isCancelled { sums = r }
    }
}
