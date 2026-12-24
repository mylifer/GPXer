import Charts
import SwiftUI
import TrackerCore

/// Haftalık, aylık, yıllık ve bütün zamanların özeti: renkli, resim olarak
/// paylaşılabilen kartlar. Haritada o dönemin bütün izleri.
struct PassportView: View {
    private enum Unit: String, CaseIterable {
        case all = "Tüm zamanlar", year = "Yıl", month = "Ay", week = "Hafta"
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

    fileprivate struct Bar: Identifiable, Sendable { let id: String; let date: Date; let mode: TravelMode?; let km: Double }

    @State private var path = Route.launch(.passport)
    @State private var unit = Unit(rawValue: UserDefaults.standard.string(forKey: "donem") ?? "") ?? .all
    /// 0: içinde bulunulan dönem, -1: önceki…
    @State private var offset = 0
    @State private var sums: Sums?
    @State private var shownKey = ""
    /// Haritanın ortalandığı dönem: yeni izler hesaplanınca değişir.
    @State private var fitted = ""
    private var history: History { .shared }
    private var archive: Archive { .shared }

    var body: some View {
        NavigationStack(path: $path) {
            ScrollView {
                VStack(spacing: 14) {
                    pills
                    if let s = sums {
                        if s.now.days == 0 { empty } else { cards(s) }
                    } else { ProgressView().padding(40) }
                }
                .padding(.bottom, 30)
            }
            .background(Design.panel)
            .navigationTitle("Pasaport")
            .toolbarTitleDisplayMode(.inlineLarge)
            .navigationDestination(for: Route.self) { $0.screen }
            .stage(scene)
            .onChange(of: unit) { offset = 0 }
            .task(id: key) { await load() }
            .task { archive.refreshIfOld(); Regions.shared.load() }
        }
    }

    private var key: String { "\(unit.rawValue)|\(offset)|\(history.days.count)|\(history.days.first?.meters ?? 0)|\(archive.records.count)|\(AppData.shared.places.count)|\(Regions.shared.countries != nil)" }

    private var scene: MapScene {
        var s = MapScene(key: "pasaport-" + shownKey, fitKey: "pasaport-" + fitted, wide: true)
        guard let x = sums, !(x.phone.isEmpty && x.archive.isEmpty) else { s.fit = .none; return s }
        let many = x.phone.count + x.archive.count > 60
        s.lines = [
            .init(id: "arsiv-" + shownKey, parts: x.archive, color: UIColor(red: 0.35, green: 0.62, blue: 1, alpha: 1), width: many ? 3 : 5, alpha: many ? 0.8 : 1, edge: !many),
            .init(id: "telefon-" + shownKey, parts: x.phone, color: .systemOrange, width: many ? 3.5 : 5, alpha: 0.95, edge: !many),
        ]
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
        guard let from = period(offset).from, let to = period(offset).to else { return "Tüm zamanlar" }
        switch unit {
        case .all: return "Tüm zamanlar"
        case .year: return from.formatted(.dateTime.year())
        case .month: return from.formatted(.dateTime.month(.wide).year())
        case .week: return from.formatted(.dateTime.day().month()) + " – " + to.addingTimeInterval(-1).formatted(.dateTime.day().month())
        }
    }

    private var pills: some View {
        VStack(spacing: 10) {
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 8) { ForEach(Unit.allCases, id: \.self) { u in Pill(title: u.rawValue, on: unit == u) { unit = u } } }.padding(.horizontal, 20)
            }
            if unit != .all {
                HStack {
                    step("Önceki", "chevron.left", -1)
                    Spacer()
                    Text(title).font(.headline)
                    Spacer()
                    step("Sonraki", "chevron.right", 1).disabled(offset >= 0)
                }
                .padding(.horizontal, 20)
            }
        }
        .padding(.top, 6)
    }

    private func step(_ name: String, _ icon: String, _ by: Int) -> some View {
        Button(name, systemImage: icon) { offset += by }.labelStyle(.iconOnly).font(.body.bold()).frame(width: 40, height: 36).background(Color.primary.opacity(0.08), in: .capsule).buttonStyle(.plain)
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
    }

    /// Yıl ve tüm zamanlarda ay/yıl, ötekilerde gün gün. Uçuş çubukları ezer: toplamda ayrıca yazar.
    private nonisolated static func bars(_ days: [DaySummary], _ records: [ArchiveRecord], _ unit: Unit) -> [Bar] {
        let cal = Calendar.current, step: Calendar.Component = unit == .all ? .year : unit == .year ? .month : .day
        var out: [String: Bar] = [:]
        func add(_ d: Date, _ m: TravelMode?, _ meters: Double) {
            let at = cal.dateInterval(of: step, for: d)?.start ?? d, id = "\(at.timeIntervalSince1970)-\(m?.rawValue ?? "")"
            out[id] = Bar(id: id, date: at, mode: m, km: (out[id]?.km ?? 0) + meters / 1000)
        }
        var own = Set<String>()
        for d in days {
            guard let date = LogStore.date(d.day) else { continue }
            own.insert(d.day)
            for t in d.trips where t.mode != .flight { add(date, t.mode, t.meters) }
        }
        for r in records {
            guard let s = r.start else { continue }
            let d = Date(timeIntervalSince1970: s)
            if !own.contains(LogStore.dayName(d)) { add(d, nil, r.distance) }
        }
        return out.values.sorted { ($0.date, $0.mode?.rawValue ?? "") < ($1.date, $1.mode?.rawValue ?? "") }
    }

    // MARK: Kartlar

    private var empty: some View {
        ContentUnavailableView(history.loading || archive.progress != nil ? "Okunuyor…" : "Bu dönemde kayıt yok", systemImage: "person.text.rectangle").padding(.top, 30)
    }

    private func num(_ n: Int) -> String { n.formatted() }

    private func cards(_ s: Sums) -> some View {
        VStack(spacing: 14) {
            passport(s)
            if !s.places.isEmpty { places(s) }
            chart(s)
            if s.modes.modes.values.contains(where: { $0.meters > 0 }) { modes(s) }
            if let b = s.now.best { best(b) }
            regions(s)
        }
        .padding(.horizontal, 16)
    }

    private func passport(_ s: Sums) -> some View {
        ColorCard(fill: Design.passport, title: "\(title) GPXer pasaportu", sub: "Pasaport • Passport • Pasaporte") {
            VStack(alignment: .leading, spacing: 14) {
                VStack(alignment: .leading, spacing: 2) {
                    BigStat(label: "Toplam yol", value: Fmt.distance(s.now.ground), big: true)
                    Text([fun(s.now.earth), change(s)].compactMap { $0 }.joined(separator: " · ")).font(.subheadline.weight(.medium)).opacity(0.85)
                }
                HStack(alignment: .top) {
                    BigStat(label: "Gün", value: num(s.now.days))
                    BigStat(label: "İlçe", value: num(s.now.districts.count))
                    BigStat(label: "İl", value: num(s.now.provinces.count))
                    if !s.countries.isEmpty { BigStat(label: "Ülke", value: num(s.countries.count)) }
                }
                // Bilgisayarın kayıtlarında yol süresi ve uçuş bilgisi yok.
                if s.now.seconds > 0 || s.now.flights > 0 {
                    HStack(alignment: .top) {
                        if s.now.seconds > 0 { BigStat(label: s.archive.isEmpty ? "Yolda geçen süre" : "Yolda (iPhone)", value: Fmt.duration(s.now.seconds)) }
                        if s.now.flights > 0 { BigStat(label: s.archive.isEmpty ? "Uçuş" : "Uçuş (iPhone)", value: "\(num(s.now.flights)) · \(Fmt.distance(s.now.flight))") }
                    }
                }
            }
        }
    }

    /// "Dünya'nın çevresinin 0,3 katı"
    private func fun(_ earth: Double) -> String {
        if earth >= 0.1 { return "Dünya'nın çevresinin \(earth.formatted(.number.precision(.fractionLength(1)))) katı" }
        let ist = earth * 40_075 / 450
        return ist >= 1 ? "\(Int(ist.rounded())) kez İstanbul–Ankara" : "İstanbul–Ankara yolunun %\(Int((ist * 100).rounded()))’i"
    }

    private func change(_ s: Sums) -> String? {
        guard let o = s.old, o.ground > 0 else { return nil }
        let p = Int(((s.now.ground - o.ground) / o.ground * 100).rounded())
        return p == 0 ? "önceki dönemle aynı" : "önceki döneme göre \(p > 0 ? "▲" : "▼") %\(abs(p))"
    }

    private func places(_ s: Sums) -> some View {
        let first = s.places[0]
        return ColorCard(fill: Design.ember, title: "En çok bulunduğunuz yer", sub: title) {
            VStack(alignment: .leading, spacing: 14) {
                VStack(alignment: .leading, spacing: 2) {
                    Text(first.name).font(.system(size: 40, weight: .semibold)).lineLimit(1).minimumScaleFactor(0.5)
                    Text("\(num(first.count)) kez gittiniz, toplam \(Fmt.duration(first.seconds)) kaldınız.").font(.subheadline.weight(.medium)).opacity(0.85)
                }
                ForEach(s.places.dropFirst(), id: \.id) { p in
                    NavigationLink(value: Route.place(p.id)) {
                        HStack { Text(p.name).fontWeight(.medium).lineLimit(1); Spacer(); Text(Fmt.duration(p.seconds)).monospacedDigit().opacity(0.8) }.contentShape(.rect)
                    }
                }
                NavigationLink(value: Route.places) { CardButton(title: "Bütün yerler") }
            }
        }
    }

    private func chart(_ s: Sums) -> some View {
        let step: Calendar.Component = unit == .all ? .year : unit == .year ? .month : .day
        return VStack(alignment: .leading, spacing: 12) {
            Text(unit == .all ? "Yıl yıl" : unit == .year ? "Ay ay" : "Gün gün").font(.headline)
            Chart(s.bars) { b in
                BarMark(x: .value("Tarih", b.date, unit: step), y: .value("km", b.km)).foregroundStyle(b.mode?.color ?? Color.gray).cornerRadius(3)
            }
            .chartXScale(domain: domain(s))
            .chartYAxisLabel("km")
            .frame(height: 170)
            .accessibilityLabel("Zamana göre kilometre")
            HStack(spacing: 12) {
                ForEach(TravelMode.allCases.filter { m in s.bars.contains { $0.mode == m } }, id: \.self) { m in legend(m.color, m.title) }
                if s.bars.contains(where: { $0.mode == nil }) { legend(.gray, "Arşiv") }
            }
            .font(.caption).foregroundStyle(.secondary).lineLimit(1)
        }
        .padding(18)
        .outlined(28)
    }

    private func legend(_ c: Color, _ n: String) -> some View { HStack(spacing: 4) { Circle().fill(c).frame(width: 7, height: 7); Text(n) } }

    private func domain(_ s: Sums) -> ClosedRange<Date> {
        let p = period(offset), cal = Calendar.current
        if let a = p.from, let b = p.to { return a...b }
        let first = s.bars.first?.date ?? Date(), last = s.bars.last?.date ?? Date()
        return first...(cal.date(byAdding: .year, value: 1, to: last) ?? last)
    }

    private func modes(_ s: Sums) -> some View {
        let list = TravelMode.allCases.filter { (s.modes.modes[$0]?.meters ?? 0) > 0 }.sorted { s.modes.modes[$0]!.meters > s.modes.modes[$1]!.meters }
        return ColorCard(fill: Design.sea, title: "Nasıl gittiniz", sub: title) {
            VStack(spacing: 13) {
                ForEach(list, id: \.self) { m in
                    let t = s.modes.modes[m]!
                    HStack(spacing: 12) {
                        Image(systemName: m.icon).font(.body.bold()).frame(width: 36, height: 36).background(.white.opacity(0.18), in: .circle)
                        VStack(alignment: .leading, spacing: 1) {
                            Text(m.title).fontWeight(.semibold)
                            Text("\(t.count) kez · \(Fmt.duration(t.seconds))").font(.subheadline).opacity(0.75)
                        }
                        Spacer()
                        Text(Fmt.distance(t.meters)).font(.title3.weight(.semibold)).monospacedDigit()
                    }
                }
            }
        }
    }

    private func best(_ b: Passport.Best) -> some View {
        let mine = history.days.contains { $0.day == b.day }, record = archive.byDay[b.day]?.max { $0.distance < $1.distance }
        return ColorCard(fill: Design.dusk, title: "En uzun gününüz", sub: LogStore.date(b.day)?.formatted(.dateTime.day().month(.wide).year().weekday(.wide)) ?? b.day) {
            VStack(alignment: .leading, spacing: 14) {
                Text(Fmt.distance(b.meters)).font(.system(size: 46, weight: .semibold)).monospacedDigit()
                if mine { NavigationLink(value: Route.day(b.day)) { CardButton(title: "O günü aç") } } else if let r = record { NavigationLink(value: Route.record(r.id)) { CardButton(title: r.name) } }
            }
        }
    }

    private func regions(_ s: Sums) -> some View {
        let all = Set(AppData.shared.districts?.all.map(\.key) ?? [])
        return ColorCard(fill: Design.forest, title: "Gezdiğiniz bölgeler", sub: title) {
            VStack(alignment: .leading, spacing: 14) {
                HStack(alignment: .top) {
                    BigStat(label: "İl", value: "\(s.now.provinces.count) / 81", big: true)
                    BigStat(label: "İlçe", value: all.isEmpty ? num(s.now.districts.count) : "\(s.now.districts.intersection(all).count) / \(all.count)", big: true)
                }
                if !s.countries.isEmpty { Text(s.countries.map(Regions.country).sorted().prefix(12).joined(separator: " · ")).font(.subheadline.weight(.medium)).opacity(0.85) }
                NavigationLink(value: Route.regions) { CardButton(title: "Haritada göster") }
            }
        }
    }
}
