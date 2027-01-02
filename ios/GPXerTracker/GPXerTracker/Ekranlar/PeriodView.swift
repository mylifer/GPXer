import Charts
import SwiftUI
import TrackerCore

/// Seçilen günlerin toplamları ve izleri: telefonun günleri ve bilgisayardan gelen kayıtlar.
struct PeriodSums: Sendable {
    let group: DaySet
    private(set) var pass = Passport()
    private(set) var modes = PeriodStats([DaySummary]())
    private(set) var total = TrackMetrics()
    private(set) var sources: [String: Passport.Source] = [:]
    private(set) var lines: [[Double]] = []
    /// Ayrıntısı dosyasından okunacak kayıtlar.
    private(set) var picks: [Passport.Pick] = []
    private(set) var done = 0
    private(set) var missing = 0
    /// İzi de dosyasından gelecek kayıtlar: çok günlük, yalnızca birkaç günü seçili.
    private(set) var waiting = 0
    /// İzlerin boyu; değişmedikçe harita çizgileri yeniden kurmaz.
    private var size = 0

    /// Dosya okumadan bilinenler.
    @MainActor static func quick(_ g: DaySet) async -> PeriodSums {
        let days = History.shared.days, records = Archive.shared.records, lines = History.shared.lines, range = g.range(DayCalendar.calendar)
        return await Task.detached(priority: .userInitiated) { () -> PeriodSums in
            var s = PeriodSums(group: g)
            guard let (a, b) = range else { return s }
            var only: Set<String>?
            if case .days(let l) = g { only = Set(l) }
            let mine = days.filter { $0.day >= a && $0.day < b && only?.contains($0.day) ?? true }
            s.pass = Passport(days: mine, records: records, from: a, to: b, only: only)
            s.modes = PeriodStats(mine)
            s.sources = Passport.sources(days: mine, records: records, from: a, to: b, only: only)
            for d in mine where s.sources[d.day] == .phone { s.total += d.metrics ?? TrackMetrics(); s.lines += lines[d.day] ?? [] }
            s.picks = Passport.picks(s.sources, records)
            let whole = Set(s.picks.filter(\.days.isEmpty).map(\.id))
            s.lines += records.filter { whole.contains($0.id) }.flatMap(\.lines)
            s.waiting = s.picks.count - whole.count
            s.size = s.lines.reduce(0) { $0 + $1.count }
            return s
        }.value
    }

    /// Bir kaydın dosyası okununca.
    @MainActor func adding(_ p: Passport.Pick) async -> PeriodSums {
        var s = self, detail: TrackDetail?
        if p.days.isEmpty { detail = await Archive.shared.detail(p.id) } else {
            let part = await Archive.shared.part(p.id, days: p.days)
            detail = part?.detail
            s.lines += part?.lines ?? []
            s.size += part?.lines.reduce(0) { $0 + $1.count } ?? 0
            s.waiting -= 1
        }
        s.done += 1
        guard let detail else { s.missing += 1; return s }
        for (day, m) in detail.days { if case .records(let r) = s.sources[day], r.contains(p.id) { s.total += m } }
        return s
    }

    var scene: MapScene {
        let id = "donem-\(group.hashValue)", key = "\(id)-\(size)"
        var s = MapScene(key: key, fitKey: "\(id)-\(lines.isEmpty)-\(waiting == 0)")
        if lines.isEmpty { s.fit = .none } else { s.lines = [.tracks(key, lines)] }
        return s
    }

    /// Ekranın yeniden hesaplanacağı an. Süren gün seçimde değilse onun ilerlemesi sayılmaz.
    @MainActor static func key(_ g: DaySet?) -> String {
        guard let g else { return "" }
        let h = History.shared, now = LogStore.dayName(Date()), live = g.range(DayCalendar.calendar).map { $0.from <= now && now < $0.to } ?? false
        return "\(g.hashValue)|\(Archive.shared.edition)|\(live ? h.edition : h.past)|\(h.loading && h.days.isEmpty)"
    }
}

extension DaySet {
    @MainActor var words: Words { words(DayCalendar.calendar) }
    /// Henüz başlamadı.
    @MainActor var isAhead: Bool { range(DayCalendar.calendar).map { $0.from > LogStore.dayName(Date()) } ?? false }
}

/// Bir haftanın, bir ayın ya da seçilen günlerin izleri ve ayrıntıları.
struct PeriodView: View {
    private let start: DaySet
    /// Okla geçilen hafta ya da ay; Bugün sekmesinde seçimi başlık tutar.
    @State private var moved: DaySet?
    @State private var sums: PeriodSums?
    @Environment(\.embedded) private var embedded
    private var group: DaySet { moved ?? start }

    init(_ g: DaySet) { start = g }

    private struct Bar: Identifiable { let date: Date; let km: Double; var id: Date { date } }

    var body: some View {
        List {
            if let s = sums {
                if s.pass.days == 0 { ContentUnavailableView(History.shared.loading ? "Okunuyor…" : empty, systemImage: "calendar").bareRow() } else { page(s) }
            } else { ProgressView().frame(maxWidth: .infinity).bareRow() }
        }
        .screenList()
        .screenTitle(group.words.full)
        .toolbar {
            if !embedded, let back = group.moved(-1, DayCalendar.calendar), let on = group.moved(1, DayCalendar.calendar) {
                ToolbarItemGroup(placement: .topBarTrailing) {
                    Button(isWeek ? "Önceki Hafta" : "Önceki Ay", systemImage: "chevron.left") { moved = back }
                    Button(isWeek ? "Sonraki Hafta" : "Sonraki Ay", systemImage: "chevron.right") { moved = on }.disabled(on.isAhead)
                }
            }
        }
        .stage(sums?.scene ?? MapScene(key: "donem-bos", fit: .none, fitKey: "donem-bos"))
        .task(id: PeriodSums.key(group)) { await load() }
    }

    private var isWeek: Bool { if case .week = group { true } else { false } }

    private var empty: String {
        switch group {
        case .week: "Bu haftada kayıt yok"
        case .month: "Bu ayda kayıt yok"
        case .days: "Bu günlerde kayıt yok"
        }
    }

    @ViewBuilder private func page(_ s: PeriodSums) -> some View {
        Section { DayCard(title: s.group.words.full, distance: Fmt.distance(s.pass.ground), facts: cardFacts(s)).bareRow() }
        details(s)
        if s.pass.daily.count > 1 { Section("Gün Gün") { chart(s) } }
        let best = highlights(s)
        if !best.isEmpty { Section("Öne Çıkanlar") { ForEach(best, id: \.title) { b in if let r = b.route { NavigationLink(value: r) { row(b) } } else { row(b) } } } }
        let modes = s.modes.modes.sorted { ($0.value.meters, $0.key.rawValue) > ($1.value.meters, $1.key.rawValue) }.filter { $0.value.meters > 0 }
        if !modes.isEmpty {
            Section {
                ForEach(modes, id: \.key) { m, t in ItemRow(mode: m, meters: t.meters, seconds: t.seconds) }
            } header: { Text("Ulaşım") } footer: { if s.sources.values.contains(where: { $0 != .phone }) { Text("iPhone ile kaydedilen günler.") } }
        }
        Section("Günler") { PeriodDays(daily: s.pass.daily) }
    }

    @ViewBuilder private func details(_ s: PeriodSums) -> some View {
        let facts = s.total.facts(Fmt.short), reading = s.done < s.picks.count
        if !facts.isEmpty || reading || s.missing > 0 {
            Section {
                if !facts.isEmpty { FactGrid(facts: facts) } else if reading { ProgressView().frame(maxWidth: .infinity) } else {
                    Text("Hız ve rakım için kayıtların dosyası gerekir; GPXer klasörüne şu an ulaşılamıyor.").font(.subheadline).foregroundStyle(.secondary)
                }
            } header: { Text("Ayrıntılar") } footer: {
                if reading { Text("Bilgisayardaki kayıtlar okunuyor: \(s.done) / \(s.picks.count)").monospacedDigit() }
                else if s.missing > 0, !facts.isEmpty { Text("\(s.missing) kaydın dosyasına ulaşılamadı; hız ve rakımı burada yok.") }
            }
        }
    }

    private func cardFacts(_ s: PeriodSums) -> [(label: String, value: String)] {
        var f = [(label: "Gün", value: s.pass.days.formatted()), (label: "Günde", value: Fmt.distance(s.pass.ground / Double(max(1, s.pass.days))))]
        if s.pass.flights > 0 { f.append((label: "Uçuş", value: s.pass.flights.formatted())) } else if !s.pass.districts.isEmpty { f.append((label: "İlçe", value: s.pass.districts.count.formatted())) }
        return f
    }

    private struct Highlight { let icon: String; let color: Color; let title: String; let day: String; let value: String; let route: Route? }

    private func row(_ b: Highlight) -> some View { ItemRow(icon: b.icon, color: b.color, title: b.title, subtitle: LogStore.date(b.day).map(Fmt.day) ?? b.day, value: b.value) }

    private func highlights(_ s: PeriodSums) -> [Highlight] {
        func day(_ t: Double) -> String { LogStore.dayName(Date(timeIntervalSince1970: t)) }
        var out: [Highlight] = []
        if let b = s.pass.best { out.append(.init(icon: "point.topleft.down.to.point.bottomright.curvepath.fill", color: .orange, title: "En Uzun Gün", day: b.day, value: Fmt.distance(b.meters), route: Route.opening(b.day))) }
        if let v = s.total.maxSpeed, let t = s.total.maxSpeedAt { out.append(.init(icon: "gauge.with.needle.fill", color: .blue, title: "En Hızlı An", day: day(t), value: Fmt.speed(v), route: Route.opening(day(t)))) }
        if let e = s.total.maxEle, let t = s.total.maxEleAt { out.append(.init(icon: "mountain.2.fill", color: .green, title: "En Yüksek Nokta", day: day(t), value: Fmt.height(e), route: Route.opening(day(t)))) }
        return out
    }

    private func chart(_ s: PeriodSums) -> some View {
        let bars = s.pass.daily.compactMap { d, m in LogStore.date(d).map { Bar(date: $0, km: m / 1000) } }
        let range = s.group.range(DayCalendar.calendar), from = range.flatMap { LogStore.date($0.from) } ?? Date(), to = range.flatMap { LogStore.date($0.to) } ?? Date()
        return Chart(bars) { b in BarMark(x: .value("Gün", b.date, unit: .day), y: .value("Kilometre", b.km)).foregroundStyle(.blue).cornerRadius(3) }
            .chartXScale(domain: from...max(from, to))
            .chartXAxis {
                if isWeek {
                    AxisMarks(values: .stride(by: .day)) { _ in AxisValueLabel(format: .dateTime.weekday(.abbreviated), centered: true) }
                } else { AxisMarks() }
            }
            .chartYAxis { AxisMarks(values: .automatic(desiredCount: 3)) { v in AxisGridLine(); AxisValueLabel { if let n = v.as(Double.self) { Text("\(n.formatted(.number.precision(.fractionLength(0...1)))) km") } } } }
            .frame(height: 140)
            .padding(.vertical, 6)
            .accessibilityLabel("Gün gün kilometre")
    }

    private func load() async {
        var s = await PeriodSums.quick(group)
        guard !Task.isCancelled else { return }
        sums = s
        // Kayıtlar tek tek okunur; ekran saniyede en çok iki kez yenilenir.
        var shown = Date()
        for p in s.picks {
            s = await s.adding(p)
            guard !Task.isCancelled else { return }
            if Date().timeIntervalSince(shown) > 0.5 { sums = s; shown = Date() }
        }
        sums = s
    }
}

/// Seçimdeki kayıtlı günler; dokununca gün açılır, geri dönünce seçim yerindedir.
struct PeriodDays: View {
    let daily: [String: Double]

    var body: some View {
        ForEach(daily.sorted { $0.key > $1.key }, id: \.key) { d, m in
            NavigationLink(value: Route.opening(d) ?? .day(d)) { ItemRow(title: LogStore.date(d).map(Fmt.day) ?? d, value: Fmt.distance(m)) }
        }
    }
}
