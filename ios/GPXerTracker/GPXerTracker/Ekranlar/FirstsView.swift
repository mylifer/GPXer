import SwiftUI
import TrackerCore

/// İlkler: bir ülkeye, ile ya da ilçeye ilk gidişler, yıl yıl.
struct FirstsView: View {
    private enum Level: String, CaseIterable { case country = "Ülke", province = "İl", district = "İlçe" }

    private struct Year: Identifiable, Sendable { let id: String; var list: [First] }
    private struct Sums: Sendable { var years: [String: [Year]] = [:]; var seen: [String: Set<String>] = [:] }

    @State private var level = Level.province
    @State private var sums: Sums?
    private var history: History { .shared }
    private var archive: Archive { .shared }
    private var regions: Regions { .shared }

    private var areas: Districts? {
        switch level {
        case .country: regions.countries
        case .province: regions.provinces
        case .district: AppData.shared.districts
        }
    }

    var body: some View {
        List {
            Section { Segments(title: "Bölge", selection: $level, options: Level.allCases.map { ($0, $0.rawValue) }).bareRow() }
            if let s = sums {
                let years = s.years[level.rawValue] ?? []
                if years.isEmpty { ContentUnavailableView(history.loading || archive.progress != nil ? "Okunuyor…" : "Henüz yok", systemImage: "flag.slash").bareRow() }
                ForEach(years) { y in
                    Section {
                        ForEach(y.list) { f in NavigationLink(value: route(f)) { row(f) } }
                    } header: { SectionHead(title: y.id, detail: "\(y.list.count) yeni \(level.rawValue.lowercased(with: Locale(identifier: "tr")))") }
                }
            } else { ProgressView().frame(maxWidth: .infinity).bareRow() }
        }
        .screenList()
        .navigationTitle("İlkler")
        .navigationBarTitleDisplayMode(.inline)
        .stage(scene)
        .task { regions.load(); archive.refreshIfOld(); PhotoLife.shared.refreshIfOld() }
        .task(id: "\(archive.edition)|\(PhotoLife.shared.edition)|\(LongRecords.shared.edition)|\(history.days.count)|\(regions.countries != nil)") { LongRecords.shared.load(); await load() }
    }

    private func row(_ f: First) -> some View {
        let parts = f.name.components(separatedBy: ", "), when = f.until == nil ? SpotView.date(f.day) : SpotView.span(f.day, f.until)
        // Yalnızca fotoğraftan bilinen ilkin kaydı yoktur.
        let mark = f.origin == .photo ? "camera" : nil
        return switch level {
        case .country: ItemRow(icon: "globe.europe.africa.fill", color: .orange, title: Regions.country(f.name), subtitle: when, mark: mark)
        case .province: ItemRow(icon: "map.fill", color: .green, title: f.name, subtitle: when, mark: mark)
        case .district: ItemRow(icon: "mappin", color: .blue, title: parts[0], subtitle: when, value: parts.count > 1 ? parts[1] : nil, mark: mark)
        }
    }

    private func route(_ f: First) -> Route {
        switch f.origin {
        case .phone: .day(f.day)
        case .photo: .photoDay(f.day)
        case .record(let id): f.until == nil ? Route.on(f.day, record: id) : .record(id)
        }
    }

    private var scene: MapScene {
        let seen = sums?.seen[level.rawValue] ?? [], key = "ilkler-\(level.rawValue)\(seen.count)\(areas != nil)"
        var s = MapScene(key: key, fitKey: key)
        if let a = areas, sums != nil { s.regions = .init(id: key, areas: a, seen: seen, onlySeen: level == .country) } else { s.fit = .none }
        return s
    }

    private func load() async {
        let days = history.days, records = archive.records, lines = history.lines, countries = regions.countries, long = LongRecords.shared.days, photos = await PhotoLife.shared.gaps()
        let r = await Task.detached(priority: .userInitiated) { () -> Sums in
            let districts = First.districts(days: days, records: records, photos: photos, long: long), provinces = First.provinces(districts)
            var abroad: [First] = []
            if let t = provinces.last { abroad.append(First(name: "TR", day: t.day, until: t.until, origin: t.origin)) }
            for p in photos { abroad += p.countries.map { First(name: $0, day: p.day, origin: .photo) } }
            if let countries {
                let cal = Calendar.current
                func look(_ l: [[Double]], _ stays: [DaySummary.Stay], _ f: (String) -> First) {
                    abroad += Regions.visited(countries, lines: l, stays: stays, turkey: false).map(f)
                }
                for d in days { look(lines[d.day] ?? [], d.stays) { First(name: $0, day: d.day, origin: .phone) } }
                for r in records { if let s = First.span(r, cal) { look(r.lines, []) { First(name: $0, day: s.day, until: s.until, origin: .record(r.id)) } } }
            }
            var out = Sums()
            for (k, list) in [(Level.country, First.earliest(abroad)), (.province, provinces), (.district, districts)] {
                out.seen[k.rawValue] = Set(list.map(\.name))
                var years: [Year] = []
                for f in list {
                    let y = String(f.day.prefix(4))
                    if years.last?.id == y { years[years.count - 1].list.append(f) } else { years.append(Year(id: y, list: [f])) }
                }
                out.years[k.rawValue] = years
            }
            return out
        }.value
        if !Task.isCancelled { sums = r }
    }
}
