import Charts
import SwiftUI
import TrackerCore

/// Haftanın, ayın, yılın ve bütün zamanların pasaportu: renkli, resmi kendi
/// izlerinizden çizilen kartlar. Haritada o dönemin izleri.
struct PassportView: View {
    private typealias Unit = Nav.Unit

    /// Yerel günler; `to` hariç. nil: sınır yok.
    private struct Period: Equatable { var from: Date?; var to: Date? }

    /// Arka planda hesaplanan her şey.
    private struct Sums: Sendable {
        var now = Passport()
        var old: Passport?
        var modes = PeriodStats([DaySummary]())
        var bars: [Bar] = []
        var places: [(id: String, name: String, seconds: Double, count: Int)] = []
        var countries: Set<String> = []
        var stamps: [Stamp] = []
        var lines = Tracks()
        var world = MapArt()
        var provinces: MapArt?
        var best: MapArt?
        var heat: Heat?
        /// Yalnızca telefonun günleri mi var.
        var phoneOnly = true
        /// Kaydın ilk ve son yılı.
        var years = ""
    }

    fileprivate struct Bar: Identifiable, Sendable { let date: Date; let km: Double; var id: Date { date } }
    private struct Picture: Identifiable { let id = UUID(); let url: URL }

    @Bindable private var nav = Nav.shared
    @State private var sums: Sums?
    @State private var shownKey = ""
    /// Haritanın ortalandığı dönem: yeni izler hesaplanınca değişir.
    @State private var fitted = ""
    @State private var picture: Picture?
    private var unit: Unit { nav.unit }
    private var offset: Int { nav.offset }
    private var history: History { .shared }
    private var archive: Archive { .shared }

    var body: some View {
        NavigationStack(path: $nav.passport) {
            ScrollView {
                VStack(spacing: 16) {
                    Segments(title: "Dönem", selection: $nav.unit, options: Unit.allCases.map { ($0, $0.rawValue) })
                    if let s = sums { if s.now.days == 0 { empty } else { cards(s) } } else { ProgressView().padding(40) }
                }
                .padding(.horizontal, 16)
                .padding(.vertical, 8)
            }
            // Benzetici denemesi: `-kaydir 0.5` sayfanın ortasıyla açar.
            .defaultScrollAnchor(UnitPoint(x: 0.5, y: UserDefaults.standard.double(forKey: "kaydir")))
            .background(Color(.systemGroupedBackground))
            .navigationTitle("Pasaport")
            .toolbarTitleDisplayMode(.inlineLarge)
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) {
                    Button("Resim Olarak Paylaş", systemImage: "square.and.arrow.up") { share() }.disabled((sums?.now.days ?? 0) == 0)
                }
            }
            .navigationDestination(for: Route.self) { $0.screen }
            .stage(scene)
            .onChange(of: nav.unit) { nav.offset = 0 }
            .task(id: key) { await load() }
            .task { archive.refreshIfOld(); Regions.shared.load() }
            .sheet(item: $picture) { ShareSheet(items: [$0.url]) }
        }
    }

    private var key: String { "\(unit.rawValue)|\(offset)|\(history.edition)|\(archive.edition)|\(archive.inPassport)|\(AppData.shared.places.count)|\(AppData.shared.districts != nil)|\(Regions.shared.countries != nil)" }

    private var scene: MapScene {
        var s = MapScene(key: "pasaport-" + shownKey, fitKey: "pasaport-" + fitted, satellite: true)
        guard let x = sums, !x.lines.isEmpty else { s.fit = .none; return s }
        s.lines = [.tracks("pasaport-" + shownKey, x.lines, paint: .passport)]
        return s
    }

    // MARK: Dönem

    private func period(_ k: Int) -> Period {
        guard let c = unit.component else { return Period() }
        let cal = Calendar.current, day = cal.date(byAdding: c, value: k, to: Date()) ?? Date()
        let i = cal.dateInterval(of: c, for: day) ?? DateInterval(start: day, duration: 86_400)
        return Period(from: i.start, to: i.end)
    }

    /// Süren dönem, öncekinin yalnızca aynı uzunluktaki başıyla karşılaştırılır.
    private var previous: Period? {
        guard unit != .all else { return nil }
        let p = period(offset - 1)
        guard offset == 0, let start = period(0).from, let from = p.from, let to = p.to else { return p }
        let cal = Calendar.current
        let passed = (cal.dateComponents([.day], from: start, to: cal.startOfDay(for: Date())).day ?? 0) + 1
        return Period(from: from, to: min(cal.date(byAdding: .day, value: passed, to: from) ?? to, to))
    }

    private var title: String {
        guard let from = period(offset).from, let to = period(offset).to else { return "Tüm Zamanlar" }
        switch unit {
        case .all: return "Tüm Zamanlar"
        case .year: return from.formatted(.dateTime.year())
        case .month: return from.formatted(.dateTime.month(.wide).year())
        case .week: return from.formatted(.dateTime.day().month()) + " – " + to.addingTimeInterval(-1).formatted(.dateTime.day().month())
        }
    }

    // MARK: Hesap

    private static let wide = CGSize(width: 361, height: 220), short = CGSize(width: 361, height: 150), turkey = CGSize(width: 321, height: 142)

    private func load() async {
        let p = period(offset), old = previous, unit = unit, key = key, place = "\(unit.rawValue)-\(offset)"
        let days = history.days, all = archive.records, computer = archive.inPassport, lines = history.lines, ground = history.ground, named = AppData.shared.places
        let countries = Regions.shared.countries, provinces = Regions.shared.provinces, districts = AppData.shared.districts
        let wide = Self.wide, short = Self.short, turkey = Self.turkey
        func name(_ d: Date?) -> String? { d.map(LogStore.dayName) }
        let a = name(p.from), b = name(p.to), oldRange = old.map { (name($0.from), name($0.to)) }
        let s = await Task.detached { () -> Sums in
            func inside(_ d: String) -> Bool { (a.map { d >= $0 } ?? true) && (b.map { d < $0 } ?? true) }
            func day(_ r: ArchiveRecord) -> String? { r.start.map { LogStore.dayName(Date(timeIntervalSince1970: $0)) } }
            var s = Sums()
            // Kapalıyken yalnızca bu telefonun günlüğü ve Sağlık sayılır.
            let records = HealthRoute.counted(all, computer: computer)
            s.now = Passport(days: days, records: records, from: a, to: b)
            s.old = oldRange.map { Passport(days: days, records: records, from: $0.0, to: $0.1) }
            let mine = days.filter { inside($0.day) }, theirs = records.filter { r in day(r).map { r.daily($0).keys.contains(where: inside) } ?? (a == nil) }
            s.phoneOnly = theirs.isEmpty
            s.modes = PeriodStats(mine)
            s.lines = Tracks(theirs)
            for d in mine { if let l = lines[d.day] { s.lines += l } }
            s.bars = Self.bars(s.now.daily, unit)
            let cal = Calendar.current
            if unit == .year, let x = p.from, let y = p.to { s.heat = Heat(s.now.daily, from: x, to: y) }
            if unit == .all, let y = cal.date(byAdding: .day, value: 1, to: cal.startOfDay(for: Date())), let x = cal.date(byAdding: .year, value: -1, to: y) { s.heat = Heat(s.now.daily, from: x, to: y) }
            let from = p.from?.timeIntervalSince1970 ?? -.infinity, to = p.to?.timeIntervalSince1970 ?? .infinity
            s.places = PlaceVisits.collect(days, places: named).map { ($0.id, $0.name, $0.seconds(from: from, to: to), $0.count(from: from, to: to)) }
                .filter { $0.2 > 0 }.sorted { $0.2 > $1.2 }.prefix(5).map { (id: $0.0, name: $0.1, seconds: $0.2, count: $0.3) }

            // Damgalar: her il ve yabancı ülke, dönemdeki ilk günüyle.
            var first: [String: Stamp] = [:]
            func stamp(_ n: String, _ d: String?, _ r: Route, abroad: Bool) {
                if let o = first[n], (o.day ?? "9") <= (d ?? "9") { return }
                first[n] = Stamp(name: n, day: d, route: r, abroad: abroad)
            }
            func visit(_ d: String?, _ route: Route, _ seen: some Sequence<String>, _ l: some Sequence<[Double]>, _ stays: [DaySummary.Stay]) {
                for il in Set(seen.compactMap { $0.components(separatedBy: ", ").last }) { stamp(il, d, route, abroad: false) }
                guard let countries, let districts else { return }
                for c in Visited.countries(countries, turkey: districts, lines: l, stays: stays) {
                    s.countries.insert(c)
                    if c != "TR" { stamp(Regions.country(c), d, route, abroad: true) }
                }
            }
            for r in theirs { visit(day(r), .record(r.id), r.districts, r.ground, []) }
            for d in mine { visit(d.day, .day(d.day), d.districts, ground[d.day] ?? PackedLines([]), d.stays) }
            if !s.now.districts.isEmpty { s.countries.insert("TR") }
            s.stamps = first.values.sorted { ($0.day ?? "", $0.name) > ($1.day ?? "", $1.name) }

            let dates = (mine.map(\.day) + theirs.compactMap(day)).map { $0.prefix(4) }
            if let x = dates.min(), let y = dates.max() { s.years = x == y ? String(x) : "\(x)<\(y)" }

            // Uçuşta aradaki nokta yoktur: iki yanındaki duruşlar birleştirilir.
            var legs: [MapArt.Leg] = []
            for d in mine {
                for t in d.trips where t.mode == .flight {
                    if let x = d.stays.last(where: { $0.from < t.from }), let y = d.stays.first(where: { $0.to > t.to }) { legs.append(((x.lat, x.lon), (y.lat, y.lon))) }
                }
            }
            s.world = MapArt.world(s.lines, flights: legs, areas: [countries, provinces, districts].compactMap { $0 }, size: wide)
            if let provinces, !s.now.provinces.isEmpty { s.provinces = MapArt.provinces(provinces, seen: s.now.provinces, size: turkey) }
            if let x = s.now.best {
                let phone = lines[x.day]?.parts ?? [], other = theirs.filter { day($0) == x.day && ($0.days?.count ?? 1) == 1 }.flatMap(\.lines)
                let l = other.isEmpty ? phone : phone.isEmpty ? other : (days.first { $0.day == x.day }.map { PeriodStats([$0]).ground } ?? 0) >= x.meters ? phone : other
                if !l.isEmpty { s.best = MapArt.route(l, size: short) }
            }
            return s
        }.value
        guard !Task.isCancelled else { return }
        shownKey = key
        // Boş dönemden sonra gelen ilk izler de ortalanır.
        fitted = place + "-\(s.lines.isEmpty)"
        sums = s
        // Benzetici denemesi: `-resim YES` paylaşılan resmi dosyaya yazar.
        if UserDefaults.standard.bool(forKey: "resim") { try? poster()?.write(to: LogStore.documents.appending(path: "ozet.png")) }
    }

    /// Yıl ve tüm zamanlarda ay/yıl, ötekilerde gün gün. Uçuş çubukları ezer: sayılmaz.
    private nonisolated static func bars(_ daily: [String: Double], _ unit: Unit) -> [Bar] {
        let cal = Calendar.current, step: Calendar.Component = unit == .all ? .year : unit == .year ? .month : .day
        var out: [Date: Double] = [:]
        for (day, meters) in daily {
            guard let d = LogStore.date(day) else { continue }
            out[cal.dateInterval(of: step, for: d)?.start ?? d, default: 0] += meters / 1000
        }
        return out.map { Bar(date: $0.key, km: $0.value) }.sorted { $0.date < $1.date }
    }

    // MARK: Kartlar

    private var empty: some View {
        VStack(spacing: 16) {
            if unit != .all { HStack { Text(title).font(.headline); Spacer(); steps.tint(.primary) } }
            ContentUnavailableView(history.loading || archive.progress != nil ? "Okunuyor…" : "Bu dönemde kayıt yok", systemImage: "globe.europe.africa", description: archive.inPassport || archive.hidden || archive.folderName == nil ? nil : Text("Bilgisayardaki kayıtlar Ayarlar'da Pasaport'tan çıkarılmış."))
        }
        .padding(.top, 8)
    }

    @ViewBuilder private func cards(_ s: Sums) -> some View {
        passport(s) { if unit != .all { steps.tint(.white) } }.arrives()
        if !s.stamps.isEmpty { stamps(s).arrives(1) }
        if let a = s.provinces { regions(s, a).arrives(2) }
        if let b = s.now.best { best(b, s.best).arrives(3) }
        if let h = s.heat, h.active > 0 { heat(h) }
        if s.bars.count > 1 { chart(s) }
        modes(s)
        if !s.places.isEmpty { places(s) }
    }

    /// Önceki ve sonraki dönem.
    private var steps: some View {
        HStack(spacing: 4) {
            step("Önceki dönem", "chevron.left", -1)
            step("Sonraki dönem", "chevron.right", 1).disabled(offset >= 0)
        }
    }

    private func step(_ name: String, _ icon: String, _ by: Int) -> some View {
        Button(name, systemImage: icon) { nav.offset += by }.labelStyle(.iconOnly).buttonStyle(.bordered).buttonBorderShape(.circle)
    }

    private func passport(_ s: Sums, @ViewBuilder trailing: () -> some View) -> some View {
        var facts = [(label: "Gün", value: s.now.days.formatted()), (label: "İlçe", value: s.now.districts.count.formatted()), (label: "İl", value: s.now.provinces.count.formatted())]
        if s.now.flights > 0, s.countries.count < 2 { facts.append((label: "Uçuş", value: s.now.flights.formatted())) } else if !s.countries.isEmpty { facts.append((label: "Ülke", value: s.countries.count.formatted())) }
        let code = "GPXER<<\(s.years)<<\(s.now.days)GUN<\(s.now.districts.count)ILCE<\(s.now.provinces.count)IL<<"
        return PassportCard(title: title, distance: Fmt.distance(s.now.ground), note: change(s) ?? fun(s.now.earth), facts: facts, code: code, art: s.world, trailing: trailing)
    }

    /// "Dünya'nın çevresinin 1,2 katı"
    private func fun(_ earth: Double) -> String {
        if earth >= 0.1 { return "Dünya'nın çevresinin \(earth.formatted(.number.precision(.fractionLength(1)))) katı" }
        let ankara = earth * 40_075 / 450
        return ankara >= 1 ? "\(Int(ankara.rounded())) kez İstanbul–Ankara" : "İstanbul–Ankara yolunun %\(max(1, Int((ankara * 100).rounded())))'i"
    }

    private func change(_ s: Sums) -> String? {
        guard let o = s.old, o.ground > 0 else { return nil }
        let p = Int(((s.now.ground - o.ground) / o.ground * 100).rounded())
        // Önceki dönem çok azsa yüzde anlamsız büyür.
        return p == 0 ? "Önceki dönemle aynı" : abs(p) > 999 ? nil : "Önceki dönemden %\(abs(p)) \(p > 0 ? "fazla" : "az")"
    }

    private func stamps(_ s: Sums) -> some View {
        ArtCard(color: .paper, title: "Damgalar", subtitle: "İlk gidilen iller ve ülkeler") {
            NavigationLink(value: Route.firsts) {
                HStack(spacing: 6) {
                    Rolling(s.stamps.count.formatted()).font(.title3.weight(.semibold)).opacity(0.6)
                    CardArrow()
                }
            }
            .buttonStyle(.plain)
            .accessibilityLabel("İlkler")
        } content: {
            LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 4), count: 3), spacing: 14) {
                ForEach(s.stamps.prefix(9)) { x in
                    if let r = x.route { NavigationLink(value: r) { StampView(stamp: x) }.buttonStyle(.plain) } else { StampView(stamp: x) }
                }
            }
            .padding(.horizontal, 10).padding(.top, 14).padding(.bottom, 24)
        }
        .overlay { PaperPattern().clipShape(.rect(cornerRadius: 24)).allowsHitTesting(false) }
    }

    private func regions(_ s: Sums, _ art: MapArt) -> some View {
        let all = Set(AppData.shared.districts?.all.map(\.key) ?? [])
        let flags = s.countries.sorted().prefix(4).map(Self.flag).joined(separator: " ") + (s.countries.count > 4 ? " +\(s.countries.count - 4)" : "")
        return NavigationLink(value: Route.regions) {
            ArtCard(color: .forest, title: "Gezilen Bölgeler", trailing: { CardArrow() }) {
                VStack(alignment: .leading, spacing: 16) {
                    ProvinceDrawing(art: art)
                    CardFacts(items: [("İl", "\(s.now.provinces.count) / 81"), ("İlçe", all.isEmpty ? s.now.districts.count.formatted() : "\(s.now.districts.intersection(all).count) / \(all.count)"), ("Ülke", flags)])
                }
                .padding(20)
            }
        }
        .buttonStyle(.plain)
    }

    /// "TR" → 🇹🇷
    private static func flag(_ code: String) -> String { String(String.UnicodeScalarView(code.unicodeScalars.compactMap { UnicodeScalar(127_397 + $0.value) })) }

    @ViewBuilder private func best(_ b: Passport.Best, _ art: MapArt?) -> some View {
        let route = Route.opening(b.day, computer: archive.inPassport)
        let card = ArtCard(color: .sunset, title: "En Uzun Gün", subtitle: LogStore.date(b.day)?.formatted(.dateTime.day().month(.wide).year()) ?? b.day, trailing: { if route != nil { CardArrow() } }) {
            VStack(alignment: .leading, spacing: 0) {
                if let art { Drawn { RouteDrawing(art: art, progress: $0) } }
                Rolling(Fmt.distance(b.meters)).font(.largeTitle.bold()).padding(.horizontal, 20).padding(.top, art == nil ? 12 : 0).padding(.bottom, 20)
            }
        }
        if let route { NavigationLink(value: route) { card }.buttonStyle(.plain) } else { card }
    }

    private func heat(_ h: Heat) -> some View {
        NavigationLink(value: Route.calendar) {
            ArtCard(color: .ocean, title: unit == .all ? "Son Bir Yıl" : "Yılın Günleri", subtitle: "\(h.active) gün yola çıktınız", trailing: { CardArrow() }) {
                Drawn(delay: 0.3) { HeatDrawing(heat: h, progress: $0) }.padding(20)
            }
        }
        .buttonStyle(.plain)
    }

    private func chart(_ s: Sums) -> some View {
        let step: Calendar.Component = unit == .all ? .year : unit == .year ? .month : .day
        let month = unit == .month ? period(offset).from.map { Route.month(String(LogStore.dayName($0).prefix(7))) } : nil
        let card = ArtCard(color: .slate, title: unit == .all ? "Yıl Yıl" : unit == .year ? "Ay Ay" : "Gün Gün", subtitle: month == nil ? "Kilometre" : "Kilometre; hız ve rakım ayrıntıda", trailing: { if month != nil { CardArrow() } }) {
            Chart(s.bars) { b in
                BarMark(x: .value("Tarih", b.date, unit: step), y: .value("Kilometre", b.km)).foregroundStyle(Color(red: 0.39, green: 0.71, blue: 1)).cornerRadius(4)
            }
            .chartXScale(domain: domain(s))
            .chartYAxis { AxisMarks(values: .automatic(desiredCount: 3)) }
            .frame(height: 160)
            .padding(20)
            .environment(\.colorScheme, .dark)
            .accessibilityLabel("Zamana göre kilometre")
        }
        return Group { if let month { NavigationLink(value: month) { card }.buttonStyle(.plain) } else { card } }
    }

    private func domain(_ s: Sums) -> ClosedRange<Date> {
        let p = period(offset), cal = Calendar.current
        if let a = p.from, let b = p.to { return a...b }
        let first = s.bars.first?.date ?? Date(), last = s.bars.last?.date ?? Date()
        return first...(cal.date(byAdding: .year, value: 1, to: last) ?? last)
    }

    @ViewBuilder private func modes(_ s: Sums) -> some View {
        let way: [TravelMode: Double] = s.modes.modes.mapValues(\.meters).filter { $0.value > 0 }
        let list: [TravelMode] = TravelMode.allCases.filter { way[$0] != nil }.sorted { way[$0]! > way[$1]! }
        let total: Double = way.values.reduce(0, +)
        if !list.isEmpty {
            ArtCard(color: .slate, title: "Ulaşım", subtitle: s.phoneOnly ? nil : "iPhone ile kaydedilen günler", trailing: { EmptyView() }) {
                VStack(spacing: 16) {
                    Drawn { p in GeometryReader { g in
                        HStack(spacing: 3) {
                            let room: Double = Double(g.size.width) - 3 * Double(list.count - 1)
                            ForEach(list, id: \.self) { m in
                                let share: Double = way[m]! / total
                                Capsule().fill(m.color).frame(width: max(6, room * share))
                            }
                        }
                        .frame(width: g.size.width, alignment: .leading).clipped()
                        .scaleEffect(x: p, anchor: .leading)
                    } }
                    .frame(height: 12)
                    .accessibilityHidden(true)
                    ForEach(list, id: \.self) { m in
                        let t = s.modes.modes[m]!
                        ItemRow(icon: m.icon, color: m.color, title: m.title, subtitle: "\(t.count) kez · \(Fmt.duration(t.seconds))", value: Fmt.distance(t.meters))
                    }
                }
                .padding(20)
                .environment(\.colorScheme, .dark)
            }
        }
    }

    private func places(_ s: Sums) -> some View {
        let most = max(1, s.places[0].seconds)
        return ArtCard(color: .violet, title: "En Çok Kalınan Yerler") {
            NavigationLink("Tümünü Gör", value: Route.places).font(.subheadline)
        } content: {
            VStack(spacing: 14) {
                ForEach(s.places, id: \.id) { p in
                    NavigationLink(value: Route.place(p.id)) {
                        VStack(spacing: 6) {
                            HStack { Text(p.name).font(.headline).lineLimit(1); Spacer(minLength: 8); Text(Fmt.duration(p.seconds)).font(.subheadline).monospacedDigit().opacity(0.8) }
                            GeometryReader { g in
                                Capsule().fill(.white.opacity(0.16)).overlay(alignment: .leading) { Drawn { x in Capsule().fill(.white.opacity(0.9)).frame(width: max(6, g.size.width * p.seconds / most * x)) } }
                            }
                            .frame(height: 6)
                        }
                        .contentShape(.rect)
                    }
                    .buttonStyle(.plain)
                    .accessibilityElement(children: .combine)
                }
            }
            .padding(20)
        }
    }

    // MARK: Paylaşma

    private func share() {
        guard let d = poster() else { return }
        let u = URL.temporaryDirectory.appending(path: "GPXer-pasaport.png")
        guard (try? d.write(to: u, options: .atomic)) != nil else { return }
        picture = Picture(url: u)
    }

    /// Yer adı içermez; harita yalnızca sınırlar ve izlerdir.
    private func poster() -> Data? {
        guard let s = sums else { return nil }
        let r = ImageRenderer(content: passport(s) { Text("GPXer").font(.headline).opacity(0.8) }.frame(width: 361).environment(\.dynamicTypeSize, .large).environment(\.still, true))
        r.scale = 3
        return r.uiImage?.pngData()
    }
}
