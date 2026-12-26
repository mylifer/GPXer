import SwiftUI
import TrackerCore

extension City {
    /// Bütün iller; telefon, bilgisayar ve fotoğraflar birlikte.
    @MainActor static func collect() async -> [City] {
        let days = History.shared.days, records = Archive.shared.records, long = LongRecords.shared.days, photos = await PhotoLife.shared.gaps()
        return await Task.detached(priority: .userInitiated) { City.all(days: days, records: records, photos: photos, long: long) }.value
    }

    /// Bunlardan biri değişince yeniden toplanır.
    @MainActor static var key: String { "\(Archive.shared.edition)|\(LongRecords.shared.edition)|\(PhotoLife.shared.edition)|\(History.shared.past)|\(AppData.shared.districts != nil)" }
}

/// Gidilen iller: çok gün geçirilenden aza.
struct CitiesView: View {
    @State private var cities: [City]?

    var body: some View {
        List {
            if let cities {
                if cities.isEmpty { ContentUnavailableView(History.shared.loading || Archive.shared.progress != nil ? "Okunuyor…" : "Henüz şehir yok", systemImage: "building.2").bareRow() }
                if let s = Exploring.shared.shares, !cities.isEmpty {
                    Section {
                        FactGrid(facts: [Fact(label: "Gidilen İl", value: "\(cities.count) / \(max(cities.count, s.wards.count))"), Fact(label: "Gezilen Alan", value: Explored.Share.km2(s.provinces.reduce(0) { $0 + $1.area }))])
                    } footer: { Text("Yüzde, ilin ne kadarını gezdiğinizdir. Harita yaklaşık 460 metrelik karelere bölünür; içinden geçtiğiniz kare gezilmiş sayılır.") }
                }
                Section {
                    ForEach(cities) { c in
                        NavigationLink(value: Route.city(c.name)) {
                            ShareRow(icon: "building.2.fill", title: c.name, subtitle: "\(c.districts.count)\((Exploring.shared.shares?.wards[c.name]).map { " / \($0)" } ?? "") ilçe · \(c.days) gün", share: Exploring.shared.province(c.name))
                        }
                    }
                }
            } else { ProgressView().frame(maxWidth: .infinity).bareRow() }
        }
        .screenList()
        .navigationTitle("Şehirlerim")
        .navigationBarTitleDisplayMode(.inline)
        .stage(scene)
        .task { Regions.shared.load(); Archive.shared.refreshIfOld(); PhotoLife.shared.refreshIfOld() }
        .task(id: City.key) {
            LongRecords.shared.load()
            let c = await City.collect()
            if !Task.isCancelled { cities = c }
        }
        .task(id: Exploring.key) { await Exploring.shared.load() }
    }

    private var scene: MapScene {
        let areas = Regions.shared.provinces, key = "sehirler-\(cities?.count ?? 0)-\(areas != nil)"
        var s = MapScene(key: key, fitKey: key)
        if let areas, let cities { s.regions = .init(id: key, areas: areas, seen: Set(cities.map(\.name)), onlySeen: false) } else { s.fit = .none }
        return s
    }
}

/// Bir ildeki bütün geçmiş: gidişler, ilçeler, durulan yerler, fotoğraflar.
struct CityView: View {
    let name: String
    @State private var sums: Sums?
    @State private var photos: [DayPhoto] = []
    @State private var open: DayPhoto?

    private struct Sums: Sendable {
        var city: City?
        var area: Districts?
        var lines: [[Double]] = []
        var places: [(id: String, name: String, seconds: Double, count: Int)] = []
        var missing: [String] = []
    }

    var body: some View {
        List {
            if let s = sums {
                if let c = s.city { page(c, s) } else { ContentUnavailableView(History.shared.loading ? "Okunuyor…" : "Buraya henüz gitmemişsiniz", systemImage: "building.2").bareRow() }
            } else { ProgressView().frame(maxWidth: .infinity).bareRow() }
        }
        .screenList()
        .navigationTitle(name)
        .navigationBarTitleDisplayMode(.inline)
        .stage(scene)
        .sheet(item: $open) { PhotoSheet(photo: $0) }
        .task { Archive.shared.refreshIfOld(); PhotoLife.shared.refreshIfOld() }
        .task(id: City.key) { LongRecords.shared.load(); await load() }
        .task(id: Exploring.key) { await Exploring.shared.load() }
        .task(id: "\(PhotoLife.shared.edition)|\(sums?.area != nil)") { await loadPhotos() }
    }

    @ViewBuilder private func page(_ c: City, _ s: Sums) -> some View {
        if let p = Exploring.shared.province(name) {
            Section {
                VStack(alignment: .leading, spacing: 8) {
                    HStack(alignment: .firstTextBaseline) {
                        Text("\(p.percent) gezildi").font(.title3.weight(.semibold))
                        Spacer()
                        Text("\(Explored.Share.km2(p.area)) / \(Explored.Share.km2(p.whole))").font(.subheadline).foregroundStyle(.secondary)
                    }
                    .monospacedDigit()
                    ProgressView(value: p.part).tint(.teal).accessibilityHidden(true)
                }
                .padding(.vertical, 4)
                .accessibilityElement(children: .combine)
            }
        }
        Section { FactGrid(facts: facts(c, s)) } footer: { if LongRecords.shared.busy { Text("Uzun kayıtların günlerine bakılıyor…") } }
        if !photos.isEmpty {
            Section("Fotoğraflar") { PhotoStrip(photos: photos) { open = $0 }.bareRow() }
        }
        if !s.places.isEmpty {
            Section("En Çok Durduğunuz Yerler") {
                ForEach(s.places, id: \.id) { p in
                    NavigationLink(value: Route.place(p.id)) { ItemRow(icon: "mappin", color: .blue, title: p.name, subtitle: "\(p.count) ziyaret", value: Fmt.duration(p.seconds)) }
                }
            }
        }
        Section {
            ForEach(c.visits) { VisitRow(visit: $0) }
        } header: { SectionHead(title: "Gidişler", detail: "\(c.visits.count)") }
        Section {
            ForEach(wards(c)) { w in ShareRow(title: Self.short(w.id), share: w.share) }
            ForEach(s.missing, id: \.self) { Text(Self.short($0)).foregroundStyle(.secondary) }
        } header: { SectionHead(title: "İlçeler", detail: "\(c.districts.count) / \(c.districts.count + s.missing.count)") }
    }

    private struct Ward: Identifiable { let id: String; let share: Explored.Share? }

    /// Gidilen ilçeler, çok gezilenden aza.
    private func wards(_ c: City) -> [Ward] {
        let all = Dictionary((Exploring.shared.shares?.districts ?? []).filter { c.districts.contains($0.name) }.map { ($0.name, $0) }, uniquingKeysWith: { a, _ in a })
        return c.districts.map { Ward(id: $0, share: all[$0]) }.sorted {
            let a = $0.share?.part ?? 0, b = $1.share?.part ?? 0
            return a == b ? Self.order($0.id, $1.id) : a > b
        }
    }

    private func facts(_ c: City, _ s: Sums) -> [Fact] {
        var f: [Fact] = []
        if let a = c.first { f.append(Fact(label: "İlk Gidiş", value: SpotView.date(a.day))) }
        if let b = c.last { f.append(Fact(label: "Son Gidiş", value: SpotView.date(b.until ?? b.day))) }
        f.append(Fact(label: "Gidiş", value: c.visits.count.formatted()))
        f.append(Fact(label: "Geçirilen Gün", value: c.days.formatted()))
        return f
    }

    private nonisolated static func order(_ a: String, _ b: String) -> Bool { a.localizedStandardCompare(b) == .orderedAscending }
    private static func short(_ k: String) -> String { k.components(separatedBy: ", ")[0] }

    private var scene: MapScene {
        let s = sums ?? Sums(), key = "sehir-\(name)-\(s.city?.districts.count ?? 0)-\(s.lines.count)-\(s.area != nil)"
        var m = MapScene(key: key, fitKey: "sehir-\(name)-\(s.area != nil)")
        guard let a = s.area else { m.fit = .none; return m }
        m.regions = .init(id: "\(name)-\(s.city?.districts.count ?? 0)", areas: a, seen: s.city?.districts ?? [], onlySeen: false)
        if !s.lines.isEmpty { m.lines = [.tracks(key, s.lines)] }
        // Şehirler arası yollar da çizilir ama harita ile ortalanır.
        let b = a.bounds
        m.fit = .box(MapScene.box(south: b.s, west: b.w, north: b.n, east: b.e))
        return m
    }

    // MARK: Hesap

    private func load() async {
        let name = name, all = await City.collect(), days = History.shared.days, lines = History.shared.lines, records = Archive.shared.records
        let places = History.shared.places, districts = AppData.shared.districts
        let r = await Task.detached(priority: .userInitiated) { () -> Sums in
            var s = Sums(city: all.first { $0.name == name })
            guard let area = districts?.only({ $0.components(separatedBy: ", ").last == name }) else { return s }
            s.area = area
            func mine(_ l: [String]) -> Bool { l.contains { $0.components(separatedBy: ", ").last == name } }
            for d in days where mine(d.districts) { s.lines += lines[d.day] ?? [] }
            for r in records where mine(r.districts) { s.lines += r.ground.filter(area.near) }
            s.places = places.filter { area.name(lat: $0.lat, lon: $0.lon) != nil }.map { (id: $0.id, name: $0.name, seconds: $0.seconds(), count: $0.count()) }.sorted { $0.seconds > $1.seconds }.prefix(5).map { $0 }
            let seen = s.city?.districts ?? []
            s.missing = Set(area.all.map(\.key)).subtracting(seen).sorted(by: Self.order)
            return s
        }.value
        if !Task.isCancelled { sums = r }
    }

    /// Son gidilen günlerin birkaç fotoğrafı; bütün arşiv açılmaz.
    private func loadPhotos() async {
        guard PhotoLife.shared.enabled, DayPhotos.allowed, let area = sums?.area else { return }
        let name = name, all = PhotoLife.shared.days
        let days = await Task.detached { all.filter { $0.districts.contains { $0.components(separatedBy: ", ").last == name } }.prefix(8).map(\.day) }.value
        var out: [DayPhoto] = []
        for d in days {
            guard let date = LogStore.date(d), out.count < 40, !Task.isCancelled else { break }
            let r = LogStore.dayRange(date)
            out += (await DayPhotos.load(from: r.from, to: r.to, track: []) ?? []).filter { area.name(lat: $0.lat, lon: $0.lon) != nil }.prefix(10)
        }
        if !Task.isCancelled { photos = out }
    }
}

/// Yan yana küçük fotoğraflar.
struct PhotoStrip: View {
    let photos: [DayPhoto]
    let tap: (DayPhoto) -> Void

    var body: some View {
        ScrollView(.horizontal) {
            LazyHStack(spacing: 8) {
                ForEach(photos) { p in
                    Button { tap(p) } label: { PhotoThumb(photo: p, side: 240).frame(width: 90, height: 90).clipShape(.rect(cornerRadius: 12)) }.buttonStyle(.plain)
                }
            }
            .frame(height: 90)
        }
        .scrollIndicators(.hidden)
    }
}

/// Bir gidiş: tek günse günü açar, uzunsa günlerini gösterir.
private struct VisitRow: View {
    let visit: City.Visit

    var body: some View {
        if visit.days.count == 1 { DayLink(day: visit.days[0]) } else {
            DisclosureGroup {
                ForEach(visit.days) { DayLink(day: $0) }
            } label: { ItemRow(icon: "calendar", color: .teal, title: SpotView.span(visit.from, visit.to), value: "\(visit.days.count) gün") }
        }
    }

    private struct DayLink: View {
        let day: City.Day

        var body: some View { NavigationLink(value: route) { ItemRow(icon: "calendar", color: color, title: SpotView.span(day.day, day.until), subtitle: source, mark: mark) } }

        private var route: Route {
            switch day.origin {
            case .phone: .day(day.day)
            case .photo: .photoDay(day.day)
            case .record(let id): day.until == nil ? Route.on(day.day, record: id) : .record(id)
            }
        }
        private var color: Color { switch day.origin { case .phone: .blue; case .photo: .pink; case .record: .indigo } }
        private var source: String { switch day.origin { case .phone: "iPhone"; case .photo: "Fotoğraflardan"; case .record: "Bilgisayar" } }
        private var mark: String { switch day.origin { case .phone: "iphone"; case .photo: "camera"; case .record: "desktopcomputer" } }
    }
}
