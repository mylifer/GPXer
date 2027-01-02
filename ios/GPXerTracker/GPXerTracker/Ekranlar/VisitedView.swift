import MapKit
import SwiftUI
import TrackerCore

/// Gezdiğim Yerler: ülkeler, iller ve ilçeler. Ne kadarı gezildi, ilk ne zaman
/// gidildi, neresi kaldı; haritada boyalı ya da sisli.
struct VisitedView: View {
    enum Level: String, CaseIterable { case country = "Ülke", province = "İl", district = "İlçe" }
    enum Order: String, CaseIterable { case share = "En Çok Gezilen", days = "En Çok Kalınan", first = "İlk Gidiş", last = "Uzun Zamandır Gidilmeyen", name = "Ada Göre" }

    /// Bir yerin satırı.
    fileprivate struct Row: Identifiable, Sendable {
        let id: String
        let title: String
        /// İlk gidiş; tarihsiz bir kayıttan biliniyorsa nil.
        var first: First?
        /// Uzun zamandır gidilmeyense son gidiş.
        var last: LastVisit?
        var days = 0
        var wards = 0
        var share: Explored.Share?
    }
    private struct Group: Identifiable, Sendable { let id: String; var rows: [Row] }
    /// Kayıtlardan bir kez çıkarılan bilgi.
    private struct Sums: Sendable { var firsts: [Level: [First]] = [:]; var seen: [Level: Set<String>] = [:]; var cities: [String: City] = [:]; var lasts: [Level: [LastVisit]] = [:] }
    /// Ekrandaki liste: süzme ve sıralama arka planda yapılır.
    private struct Shown: Sendable { var level = Level.province; var order = Order.share; var groups: [Group] = [] }

    private static let orderKey = "gezdigimSira", fogKey = "gezdigimSis"

    @State private var level = Level.province
    @State private var order: Order
    @State private var fog: Bool
    @State private var sums: Sums?
    @State private var turn = 0
    @State private var shown: Shown?
    /// En çok gezilen il: sisli harita oradan açılır.
    @State private var home: (s: Double, w: Double, n: Double, e: Double)?
    private var data: Exploring { .shared }
    private var history: History { .shared }
    private var archive: Archive { .shared }
    private var regions: Regions { .shared }

    /// `order` verilmezse son seçilen sıra kalır.
    init(order: Order? = nil) {
        let d = UserDefaults.standard
        _order = State(initialValue: order ?? d.string(forKey: Self.orderKey).flatMap(Order.init) ?? .share)
        // Benzetici denemesi: `-ac kesif` sisli haritayla açar.
        _fog = State(initialValue: d.bool(forKey: Self.fogKey) || d.string(forKey: "ac") == "kesif")
    }

    /// Ülkenin payı, ilçenin gün sayısı bilinmez.
    private var orders: [Order] {
        switch level {
        case .country: [.first, .name]
        case .province: Order.allCases
        case .district: [.share, .first, .last, .name]
        }
    }
    /// Seçilen sıra bu bölgede yoksa ilki geçerlidir; seçim değişmez.
    private var current: Order { orders.contains(order) ? order : orders[0] }

    private static let missed = "En az \(LastVisit.often) gün gidilen, bir yıldan uzun süredir gidilmeyen yerler; son gidilen yıla göre."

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
            if let s = shown {
                if s.groups.isEmpty { ContentUnavailableView(history.loading || archive.progress != nil ? "Okunuyor…" : s.order == .last ? "Böyle bir yer yok" : "Henüz gezilen yer yok", systemImage: "map", description: s.order == .last ? Text(Self.missed) : nil).bareRow() } else {
                    Section { FactGrid(facts: facts(s.level)) }
                    ForEach(s.groups) { g in
                        Section {
                            ForEach(g.rows) { VisitedRow(row: $0, level: s.level, first: s.order == .first) }
                        } header: {
                            if !g.id.isEmpty { SectionHead(title: g.id, detail: "\(g.rows.count) \(s.order == .last ? "" : "yeni ")\(s.level.rawValue.lowercased(with: Locale(identifier: "tr")))") }
                        } footer: { if s.order == .last, g.id == s.groups.last?.id { Text(Self.missed) } }
                    }
                    if s.level != .country {
                        Section { rest(s.level) } footer: { Text("Yüzde, yerin ne kadarını gezdiğinizdir. Harita yaklaşık 460 metrelik karelere bölünür; içinden geçtiğiniz kare gezilmiş sayılır. Uçuşlar ve saati olmayan dosyalar sayılmaz.") }
                    }
                }
            } else { ProgressView().frame(maxWidth: .infinity).bareRow() }
        }
        .screenList()
        .navigationTitle("Gezdiğim Yerler")
        .navigationBarTitleDisplayMode(.inline)
        .toolbar { ToolbarItem(placement: .topBarTrailing) { menu } }
        .stage(scene)
        .task { regions.load(); archive.refreshIfOld(); PhotoLife.shared.refreshIfOld() }
        // Arşiv ve günler ekran açıldıktan sonra da yüklenebilir.
        .task(id: "\(archive.edition)|\(PhotoLife.shared.edition)|\(LongRecords.shared.edition)|\(history.past)|\(regions.countries != nil)|\(AppData.shared.districts != nil)|\(AppData.shared.seen.count)") { LongRecords.shared.load(); await load() }
        .task(id: "\(turn)|\(level)|\(order)|\(data.map?.key ?? "")|\(data.shares?.districts.count ?? -1)") { await arrange() }
        .task(id: Exploring.key) { await data.load() }
        .task(id: "\(fog)|\(most ?? "")|\(AppData.shared.districts != nil)") { await find() }
    }

    private var menu: some View {
        Menu("Sırala", systemImage: "line.3.horizontal.decrease") {
            Picker("Sırala", selection: .init(get: { current }, set: { order = $0; UserDefaults.standard.set($0.rawValue, forKey: Self.orderKey) })) {
                ForEach(orders, id: \.self) { Text($0.rawValue).tag($0) }
            }
            .pickerStyle(.inline)
            Picker("Harita", selection: .init(get: { fog }, set: { fog = $0; UserDefaults.standard.set($0, forKey: Self.fogKey) })) {
                Label("Boyalı Harita", systemImage: "map").tag(false)
                Label("Sisli Harita", systemImage: "cloud.fog").tag(true)
            }
            .pickerStyle(.inline)
        }
    }

    private func facts(_ l: Level) -> [Fact] {
        let seen = sums?.seen[l] ?? [], name = "Gidilen \(l.rawValue)"
        // Bir ülke birkaç parça olabilir (ör. Avustralya'nın adaları).
        let all = Set((l == .country ? regions.countries : l == .province ? regions.provinces : AppData.shared.districts)?.all.map(\.key) ?? [])
        guard !all.isEmpty else { return [Fact(label: name, value: seen.count.formatted())] }
        let n = all.intersection(seen).count, part = Double(n) / Double(all.count)
        var f = [Fact(label: name, value: "\(n) / \(all.count)", note: part.formatted(.percent.precision(.fractionLength(1)).locale(Locale(identifier: "tr"))))]
        if l != .country, let s = data.shares { f.append(Fact(label: "Gezilen Alan", value: Explored.Share.km2(s.provinces.reduce(0) { $0 + $1.area }))) }
        return f
    }

    /// Gidilmeyenlerin listesi.
    @ViewBuilder private func rest(_ l: Level) -> some View {
        let seen = sums?.seen[l] ?? []
        if l == .district { NavigationLink("İl İl Bütün İlçeler") { DistrictsView(seen: seen) } } else if let p = regions.provinces {
            let missing = p.all.map(\.key).filter { !seen.contains($0) }
            if !missing.isEmpty { NavigationLink { MissingList(names: missing) } label: { LabeledContent("Gidilmeyen İller", value: missing.count.formatted()) } }
        }
    }

    // MARK: Harita

    private var most: String? { data.shares?.provinces.max { $0.seen < $1.seen }?.name }

    private var scene: MapScene {
        if fog {
            var m = MapScene(key: "kesif-\(data.map?.key ?? "")", fitKey: "kesif-\(home != nil)")
            m.fit = .none
            if let s = data.map { m.fog = .init(id: s.key, map: s.cells) }
            if let h = home { m.fit = .box(MapScene.box(south: h.s, west: h.w, north: h.n, east: h.e)) }
            return m
        }
        let seen = sums?.seen[level] ?? [], key = "gezdigim-\(level.rawValue)\(seen.count)\(areas != nil)"
        var s = MapScene(key: key, fitKey: key)
        // Ülkelerde gezilenler, ötekilerde bütün Türkiye görünür.
        if let a = areas, sums != nil { s.regions = .init(id: key, areas: a, seen: seen, onlySeen: level == .country) } else { s.fit = .none }
        return s
    }

    private func find() async {
        guard fog, home == nil, let most, let districts = AppData.shared.districts else { return }
        let b = await Task.detached(priority: .userInitiated) { districts.only { $0.components(separatedBy: ", ").last == most }.bounds }.value
        if !Task.isCancelled { home = b }
    }

    // MARK: Hesap

    private func load() async {
        let days = history.days, records = archive.records, lines = history.ground, countries = regions.countries, long = LongRecords.shared.days, known = AppData.shared.seen, wards = AppData.shared.districts
        let photos = await PhotoLife.shared.proven()
        let r = await Task.detached(priority: .userInitiated) { () -> Sums in
            let districts = First.districts(days: days, records: records, photos: photos, long: long), provinces = First.provinces(districts)
            var abroad: [First] = []
            if let t = provinces.last { abroad.append(First(name: "TR", day: t.day, until: t.until, origin: t.origin)) }
            for p in photos { abroad += p.countries.map { First(name: $0, day: p.day, origin: .photo) } }
            if let countries, let wards {
                let cal = Calendar.current
                func look(_ l: some Sequence<[Double]>, _ stays: [DaySummary.Stay]) -> Set<String> { Visited.countries(countries, turkey: wards, lines: l, stays: stays).subtracting(["TR"]) }
                for d in days { abroad += look(lines[d.day] ?? PackedLines([]), d.stays).map { First(name: $0, day: d.day, origin: .phone) } }
                for r in records {
                    guard let s = First.span(r, cal) else { continue }
                    abroad += look(r.ground, []).map { First(name: $0, day: s.day, until: s.until, origin: .record(r.id)) }
                }
            }
            let home: Set<String> = known.isEmpty ? [] : ["TR"]
            var out = Sums()
            func put(_ l: Level, _ list: [First], _ more: Set<String>) { out.firsts[l] = list; out.seen[l] = Set(list.map(\.name)).union(more) }
            put(.country, First.earliest(abroad), home)
            put(.province, provinces, Set(known.compactMap { $0.components(separatedBy: ", ").last }))
            put(.district, districts, known)
            for c in City.all(days: days, records: records, photos: photos, long: long) { out.cities[c.name] = c }
            let lasts = LastVisit.all(days: days, records: records, photos: photos, long: long)
            out.lasts = [.province: lasts.provinces, .district: lasts.districts]
            return out
        }.value
        guard !Task.isCancelled else { return }
        sums = r
        turn += 1
    }

    private func arrange() async {
        guard let sums else { return }
        let level = level, order = current, shares = data.shares
        let s = await Task.detached(priority: .userInitiated) { () -> Shown in
            let firsts = sums.firsts[level] ?? [], dated = Dictionary(firsts.map { ($0.name, $0) }, uniquingKeysWith: { a, _ in a })
            let parts = Dictionary(((level == .province ? shares?.provinces : level == .district ? shares?.districts : nil) ?? []).map { ($0.name, $0) }, uniquingKeysWith: { a, _ in a })
            func row(_ n: String) -> Row {
                let c = level == .province ? sums.cities[n] : nil
                return Row(id: n, title: level == .country ? Regions.country(n) : n.components(separatedBy: ", ")[0], first: dated[n], days: c?.days ?? 0, wards: c?.districts.count ?? 0, share: parts[n])
            }
            func byName(_ a: Row, _ b: Row) -> Bool { a.title.localizedStandardCompare(b.title) == .orderedAscending }
            var out = Shown(level: level, order: order)
            let seen = sums.seen[level] ?? []
            guard !seen.isEmpty else { return out }
            if order == .first {
                for f in firsts {
                    let y = String(f.day.prefix(4))
                    if out.groups.last?.id == y { out.groups[out.groups.count - 1].rows.append(row(f.name)) } else { out.groups.append(Group(id: y, rows: [row(f.name)])) }
                }
                let loose = seen.filter { dated[$0] == nil }.map(row).sorted(by: byName)
                if !loose.isEmpty { out.groups.append(Group(id: "Tarihsiz", rows: loose)) }
                return out
            }
            if order == .last {
                let limit = LogStore.dayName(Calendar.current.date(byAdding: .year, value: -1, to: Date()) ?? Date())
                for v in LastVisit.missed(sums.lasts[level] ?? [], before: limit) {
                    let y = String((v.until ?? v.day).prefix(4))
                    var r = row(v.name)
                    r.last = v
                    if out.groups.last?.id == y { out.groups[out.groups.count - 1].rows.append(r) } else { out.groups.append(Group(id: y, rows: [r])) }
                }
                return out
            }
            var rows = seen.map(row).sorted(by: byName)
            if order == .days { rows.sort { $0.days > $1.days } } else if order == .share { rows.sort { ($0.share?.part ?? 0) > ($1.share?.part ?? 0) } }
            out.groups = [Group(id: "", rows: rows)]
            return out
        }.value
        if !Task.isCancelled { shown = s }
    }
}

/// İlk gidişe göre sıralıyken o günü, değilse ilin sayfasını açar.
private struct VisitedRow: View {
    let row: VisitedView.Row
    let level: VisitedView.Level
    let first: Bool

    var body: some View { if let r = route { NavigationLink(value: r) { content } } else { content } }

    private var route: Route? {
        if !first, level != .country { return .city(row.id.components(separatedBy: ", ").last ?? row.id) }
        guard let f = row.first else { return nil }
        return switch f.origin {
        case .phone: .day(f.day)
        case .photo: .photoDay(f.day)
        case .record(let id): f.until == nil ? Route.on(f.day, record: id) : .record(id)
        }
    }

    private var when: String? { row.first.map { $0.until == nil ? SpotView.date($0.day) : SpotView.span($0.day, $0.until) } }
    /// Yalnızca fotoğraftan bilinen ilkin kaydı yoktur.
    private var mark: String? { row.first?.origin == .photo ? "camera" : nil }
    /// "Son gidiş: 12 Ağu 2021 · 14 gün"
    private var gone: String? { row.last.map { "\($0.until == nil ? SpotView.date($0.day) : SpotView.span($0.day, $0.until)) · \($0.days) gün" } }
    private var il: String? { row.id.components(separatedBy: ", ").dropFirst().first }

    @ViewBuilder private var content: some View {
        switch level {
        case .country: ItemRow(icon: "globe.europe.africa.fill", color: .orange, title: row.title, subtitle: when.map { first ? $0 : "İlk gidiş: \($0)" }, mark: mark)
        case .province:
            if let gone { ItemRow(icon: "building.2.fill", color: .teal, title: row.title, subtitle: gone) } else if first { ItemRow(icon: "building.2.fill", color: .teal, title: row.title, subtitle: when, mark: mark) } else {
                ShareRow(icon: "building.2.fill", title: row.title, subtitle: "\(row.wards)\((Exploring.shared.shares?.wards[row.id]).map { " / \($0)" } ?? "") ilçe · \(row.days) gün", share: row.share)
            }
        case .district:
            if let gone { ItemRow(icon: "mappin", color: .blue, title: row.title, subtitle: gone, value: il) } else if first { ItemRow(icon: "mappin", color: .blue, title: row.title, subtitle: when, value: il, mark: mark) } else {
                ShareRow(icon: "mappin", color: .blue, title: row.title, subtitle: [il, row.share.map { Explored.Share.km2($0.area) }].compactMap { $0 }.joined(separator: " · "), share: row.share)
            }
        }
    }
}

private struct MissingList: View {
    let names: [String]

    var body: some View {
        List { ForEach(names.sorted { $0.localizedStandardCompare($1) == .orderedAscending }, id: \.self) { Text($0) } }
            .screenList()
            .navigationTitle("Gidilmeyen İller")
            .navigationBarTitleDisplayMode(.inline)
    }
}
