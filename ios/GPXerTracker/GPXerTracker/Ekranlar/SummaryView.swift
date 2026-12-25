import Charts
import SwiftUI
import TrackerCore

/// Haftanın, ayın, yılın ve bütün zamanların özeti; haritada o dönemin izleri.
struct SummaryView: View {
    private enum Unit: String, CaseIterable {
        case week = "Hafta", month = "Ay", year = "Yıl", all = "Tümü"
        var component: Calendar.Component? {
            switch self {
            case .all: nil
            case .year: .year
            case .month: .month
            case .week: .weekOfYear
            }
        }
    }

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
        var phone: [[Double]] = []
        var archive: [[Double]] = []
    }

    fileprivate struct Bar: Identifiable, Sendable { let date: Date; let km: Double; var id: Date { date } }
    private struct Picture: Identifiable { let id = UUID(); let url: URL }

    @State private var path = Route.launch(.summary)
    @State private var unit = Unit(rawValue: UserDefaults.standard.string(forKey: "donem") ?? "") ?? .month
    /// 0: içinde bulunulan dönem, -1: önceki…
    @State private var offset = 0
    @State private var sums: Sums?
    @State private var shownKey = ""
    /// Haritanın ortalandığı dönem: yeni izler hesaplanınca değişir.
    @State private var fitted = ""
    @State private var picture: Picture?
    private var history: History { .shared }
    private var archive: Archive { .shared }

    var body: some View {
        NavigationStack(path: $path) {
            List {
                Section { Segments(title: "Dönem", selection: $unit, options: Unit.allCases.map { ($0, $0.rawValue) }).bareRow() }
                if let s = sums {
                    if s.now.days == 0 {
                        Section { head(s) }
                        ContentUnavailableView(history.loading || archive.progress != nil ? "Okunuyor…" : "Bu dönemde kayıt yok", systemImage: "chart.bar").bareRow()
                    } else { sections(s) }
                } else { ProgressView().frame(maxWidth: .infinity).bareRow() }
            }
            .screenList()
            .navigationTitle("Özet")
            .toolbarTitleDisplayMode(.inlineLarge)
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) {
                    Button("Resim Olarak Paylaş", systemImage: "square.and.arrow.up") { share() }.disabled((sums?.now.days ?? 0) == 0)
                }
            }
            .navigationDestination(for: Route.self) { $0.screen }
            .stage(scene)
            .onChange(of: unit) { offset = 0 }
            .task(id: key) { await load() }
            .task { archive.refreshIfOld(); Regions.shared.load() }
            .sheet(item: $picture) { ShareSheet(items: [$0.url]) }
        }
    }

    private var key: String { "\(unit.rawValue)|\(offset)|\(history.days.count)|\(history.days.first?.meters ?? 0)|\(archive.records.count)|\(AppData.shared.places.count)|\(Regions.shared.countries != nil)" }

    private var scene: MapScene {
        var s = MapScene(key: "ozet-" + shownKey, fitKey: "ozet-" + fitted)
        guard let x = sums, !(x.phone.isEmpty && x.archive.isEmpty) else { s.fit = .none; return s }
        s.lines = [.tracks("ozet-" + shownKey, x.archive + x.phone)]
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

    private func load() async {
        let p = period(offset), old = previous, unit = unit, key = key, place = "\(unit.rawValue)-\(offset)"
        let days = history.days, records = archive.records, lines = history.lines, named = AppData.shared.places, countries = Regions.shared.countries
        func name(_ d: Date?) -> String? { d.map(LogStore.dayName) }
        let a = name(p.from), b = name(p.to), oldRange = old.map { (name($0.from), name($0.to)) }
        let s = await Task.detached { () -> Sums in
            func inside(_ d: String) -> Bool { (a.map { d >= $0 } ?? true) && (b.map { d < $0 } ?? true) }
            var s = Sums()
            s.now = Passport(days: days, records: records, from: a, to: b)
            s.old = oldRange.map { Passport(days: days, records: records, from: $0.0, to: $0.1) }
            let mine = days.filter { inside($0.day) }
            let theirs = records.filter { r in r.start.map { inside(LogStore.dayName(Date(timeIntervalSince1970: $0))) } ?? (a == nil) }
            s.modes = PeriodStats(mine)
            s.phone = mine.flatMap { lines[$0.day] ?? [] }
            s.archive = theirs.flatMap(\.lines)
            s.bars = Self.bars(mine, theirs, unit)
            let from = p.from?.timeIntervalSince1970 ?? -.infinity, to = p.to?.timeIntervalSince1970 ?? .infinity
            s.places = PlaceVisits.collect(days, places: named).map { ($0.id, $0.name, $0.seconds(from: from, to: to), $0.count(from: from, to: to)) }
                .filter { $0.2 > 0 }.sorted { $0.2 > $1.2 }.prefix(5).map { (id: $0.0, name: $0.1, seconds: $0.2, count: $0.3) }
            if let countries { s.countries = Regions.visited(countries, lines: s.archive, stays: mine.flatMap(\.stays), turkey: !s.now.districts.isEmpty) }
            return s
        }.value
        guard !Task.isCancelled else { return }
        shownKey = key
        // Boş dönemden sonra gelen ilk izler de ortalanır.
        fitted = place + "-\(s.phone.isEmpty && s.archive.isEmpty)"
        sums = s
        // Benzetici denemesi: `-resim YES` paylaşılan resmi dosyaya yazar.
        if UserDefaults.standard.bool(forKey: "resim") { try? poster()?.write(to: LogStore.documents.appending(path: "ozet.png")) }
    }

    /// Yıl ve tüm zamanlarda ay/yıl, ötekilerde gün gün. Uçuş çubukları ezer: sayılmaz.
    private nonisolated static func bars(_ days: [DaySummary], _ records: [ArchiveRecord], _ unit: Unit) -> [Bar] {
        let cal = Calendar.current, step: Calendar.Component = unit == .all ? .year : unit == .year ? .month : .day
        var out: [Date: Double] = [:], own = Set<String>()
        func add(_ d: Date, _ meters: Double) { out[cal.dateInterval(of: step, for: d)?.start ?? d, default: 0] += meters / 1000 }
        for d in days {
            guard let date = LogStore.date(d.day) else { continue }
            own.insert(d.day)
            add(date, PeriodStats([d]).ground)
        }
        for r in records {
            guard let s = r.start else { continue }
            let d = Date(timeIntervalSince1970: s)
            if !own.contains(LogStore.dayName(d)) { add(d, r.distance) }
        }
        return out.map { Bar(date: $0.key, km: $0.value) }.sorted { $0.date < $1.date }
    }

    // MARK: Bölümler

    /// Dönemin adı ve yolu; oklarla önceki ve sonraki dönem.
    private func head(_ s: Sums) -> some View {
        HStack(alignment: .top) {
            VStack(alignment: .leading, spacing: 2) {
                Text(title).font(.subheadline).foregroundStyle(.secondary)
                Text(Fmt.distance(s.now.ground)).font(.largeTitle.bold()).monospacedDigit().contentTransition(.numericText())
                if let c = change(s) { Text(c).font(.subheadline).foregroundStyle(.secondary) }
            }
            .lineLimit(1)
            Spacer()
            if unit != .all {
                HStack(spacing: 4) {
                    step("Önceki dönem", "chevron.left", -1)
                    step("Sonraki dönem", "chevron.right", 1).disabled(offset >= 0)
                }
            }
        }
        .listRowSeparator(.hidden)
    }

    private func step(_ name: String, _ icon: String, _ by: Int) -> some View {
        Button(name, systemImage: icon) { offset += by }.labelStyle(.iconOnly).buttonStyle(.bordered).buttonBorderShape(.circle)
    }

    @ViewBuilder private func sections(_ s: Sums) -> some View {
        Section {
            head(s)
            chart(s)
        }
        Section {
            MetricRow([("Gün", s.now.days.formatted()), ("İlçe", s.now.districts.count.formatted()), ("İl", s.now.provinces.count.formatted())])
            if !s.countries.isEmpty { LabeledContent("Ülke", value: s.countries.map(Regions.country).sorted().prefix(3).joined(separator: ", ") + (s.countries.count > 3 ? " +\(s.countries.count - 3)" : "")) }
            if s.now.flights > 0 { LabeledContent("Uçuş", value: "\(s.now.flights) · \(Fmt.distance(s.now.flight))") }
            if let b = s.now.best { best(b) }
            NavigationLink("Gezilen Bölgeler", value: Route.regions)
        }
        let modes = TravelMode.allCases.filter { (s.modes.modes[$0]?.meters ?? 0) > 0 }.sorted { s.modes.modes[$0]!.meters > s.modes.modes[$1]!.meters }
        if !modes.isEmpty {
            Section {
                ForEach(modes, id: \.self) { m in
                    let t = s.modes.modes[m]!
                    ItemRow(icon: m.icon, color: m.color, title: m.title, subtitle: "\(t.count) kez · \(Fmt.duration(t.seconds))", value: Fmt.distance(t.meters))
                }
            } header: { Text("Ulaşım") } footer: { if !s.archive.isEmpty { Text("Yalnızca iPhone ile kaydedilen günler.") } }
        }
        if !s.places.isEmpty {
            Section {
                ForEach(s.places, id: \.id) { p in
                    NavigationLink(value: Route.place(p.id)) { ItemRow(icon: "mappin", color: .blue, title: p.name, subtitle: "\(p.count) ziyaret", value: Fmt.duration(p.seconds)) }
                }
            } header: { SectionHead(title: "En Çok Kalınan Yerler", all: .places) }
        }
    }

    private func change(_ s: Sums) -> String? {
        guard let o = s.old, o.ground > 0 else { return nil }
        let p = Int(((s.now.ground - o.ground) / o.ground * 100).rounded())
        // Önceki dönem çok azsa yüzde anlamsız büyür.
        return p == 0 ? "Önceki dönemle aynı" : abs(p) > 999 ? nil : "Önceki dönemden %\(abs(p)) \(p > 0 ? "fazla" : "az")"
    }

    private func chart(_ s: Sums) -> some View {
        let step: Calendar.Component = unit == .all ? .year : unit == .year ? .month : .day
        return Chart(s.bars) { b in
            BarMark(x: .value("Tarih", b.date, unit: step), y: .value("Kilometre", b.km)).foregroundStyle(.blue).cornerRadius(4)
        }
        .chartXScale(domain: domain(s))
        .chartYAxis { AxisMarks(values: .automatic(desiredCount: 3)) }
        .frame(height: 150)
        .padding(.vertical, 4)
        .accessibilityLabel("Zamana göre kilometre")
    }

    private func domain(_ s: Sums) -> ClosedRange<Date> {
        let p = period(offset), cal = Calendar.current
        if let a = p.from, let b = p.to { return a...b }
        let first = s.bars.first?.date ?? Date(), last = s.bars.last?.date ?? Date()
        return first...(cal.date(byAdding: .year, value: 1, to: last) ?? last)
    }

    @ViewBuilder private func best(_ b: Passport.Best) -> some View {
        let date = LogStore.date(b.day).map(Fmt.day) ?? b.day, row = LabeledContent("En Uzun Gün", value: "\(date) · \(Fmt.distance(b.meters))")
        if history.days.contains(where: { $0.day == b.day }) { NavigationLink(value: Route.day(b.day)) { row } }
        else if let r = archive.byDay[b.day]?.max(by: { $0.distance < $1.distance }) { NavigationLink(value: Route.record(r.id)) { row } }
        else { row }
    }

    private func share() {
        guard let d = poster() else { return }
        let u = URL.temporaryDirectory.appending(path: "GPXer-ozet.png")
        guard (try? d.write(to: u, options: .atomic)) != nil else { return }
        picture = Picture(url: u)
    }

    private func poster() -> Data? {
        guard let s = sums else { return nil }
        var facts = [("Gün", s.now.days.formatted()), ("İlçe", s.now.districts.count.formatted()), ("İl", s.now.provinces.count.formatted())]
        if s.countries.count > 1 { facts.append(("Ülke", s.countries.count.formatted())) }
        let r = ImageRenderer(content: Poster(title: title, distance: Fmt.distance(s.now.ground), facts: facts, lines: s.archive + s.phone))
        r.scale = 3
        return r.uiImage?.pngData()
    }
}

/// Paylaşılan resim: dönemin izleri ve sayıları. Harita ve yer adı içermez.
private struct Poster: View {
    let title: String
    let distance: String
    let facts: [(String, String)]
    let lines: [[Double]]

    var body: some View {
        VStack(alignment: .leading, spacing: 20) {
            HStack {
                Text(title).font(.headline)
                Spacer()
                Text("GPXer").font(.headline).foregroundStyle(.secondary)
            }
            Canvas { c, size in draw(c, size) }.frame(height: 340)
            Text(distance).font(.largeTitle.bold()).monospacedDigit()
            HStack(alignment: .top) {
                ForEach(facts, id: \.0) { f in
                    VStack(alignment: .leading, spacing: 2) {
                        Text(f.0).font(.subheadline).foregroundStyle(.secondary)
                        Text(f.1).font(.title3.weight(.semibold)).monospacedDigit()
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                }
            }
        }
        .padding(28)
        .frame(width: 390)
        .background(.black)
        .environment(\.colorScheme, .dark)
        .environment(\.dynamicTypeSize, .large)
    }

    /// Mercator'a yakın, oranı koruyan yerleşim.
    private func draw(_ c: GraphicsContext, _ size: CGSize) {
        var a = (la: 90.0, lo: 180.0), b = (la: -90.0, lo: -180.0)
        for l in lines { for i in stride(from: 0, to: l.count - 1, by: 2) { a = (min(a.la, l[i]), min(a.lo, l[i + 1])); b = (max(b.la, l[i]), max(b.lo, l[i + 1])) } }
        guard b.la >= a.la else { return }
        let k = cos((a.la + b.la) / 2 * .pi / 180), w = max((b.lo - a.lo) * k, 0.002), h = max(b.la - a.la, 0.002)
        let s = min((size.width - 8) / w, (size.height - 8) / h)
        func at(_ la: Double, _ lo: Double) -> CGPoint { CGPoint(x: size.width / 2 + (lo - (a.lo + b.lo) / 2) * k * s, y: size.height / 2 - (la - (a.la + b.la) / 2) * s) }
        var path = Path()
        for l in lines where l.count >= 4 {
            path.move(to: at(l[0], l[1]))
            for i in stride(from: 2, to: l.count - 1, by: 2) { path.addLine(to: at(l[i], l[i + 1])) }
        }
        let many = lines.count > 60
        c.stroke(path, with: .color(.blue.opacity(many ? 0.75 : 1)), style: StrokeStyle(lineWidth: many ? 1.2 : 2.5, lineCap: .round, lineJoin: .round))
    }
}
