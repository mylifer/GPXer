import Charts
import SwiftUI
import TrackerCore

// Gün, kayıt ve ay ekranlarının ortak ayrıntıları: hız, süre, rakım, nabız.

/// Tek ölçü: adı, değeri ve varsa saati ya da günü.
struct Fact: Identifiable {
    let label: String
    let value: String
    var note: String?
    var id: String { label }
}

/// Ölçüler iki sütunda.
struct FactGrid: View {
    let facts: [Fact]

    var body: some View {
        VStack(spacing: 16) {
            ForEach(Array(stride(from: 0, to: facts.count, by: 2)), id: \.self) { i in
                HStack(alignment: .top, spacing: 12) {
                    cell(facts[i])
                    if i + 1 < facts.count { cell(facts[i + 1]) } else { Color.clear.frame(maxWidth: .infinity, maxHeight: 0) }
                }
            }
        }
        .padding(.vertical, 6)
    }

    private func cell(_ f: Fact) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(f.label).font(.subheadline).foregroundStyle(.secondary)
            HStack(alignment: .firstTextBaseline, spacing: 6) {
                Text(f.value).font(.title3.weight(.semibold)).monospacedDigit().layoutPriority(1)
                if let n = f.note { Text(n).font(.subheadline).foregroundStyle(.secondary).monospacedDigit() }
            }
        }
        .lineLimit(1)
        .minimumScaleFactor(0.6)
        .frame(maxWidth: .infinity, alignment: .leading)
        .accessibilityElement(children: .combine)
    }
}

extension Fmt {
    /// m/sn → "32 km/sa"
    static func speed(_ v: Double) -> String { speedNumber(v) + " km/sa" }
    static func speedNumber(_ v: Double) -> String { (v * 3.6).formatted(.number.precision(.fractionLength(v * 3.6 < 20 ? 1 : 0))) }
    static func height(_ m: Double) -> String { m.formatted(.number.precision(.fractionLength(0))) + " m" }
    /// Kilometre başına süre: "12:30 /km"
    static func pace(_ v: Double) -> String {
        let s = Int((1000 / v).rounded())
        return "\(s / 60):" + (s % 60 < 10 ? "0" : "") + "\(s % 60) /km"
    }
    static func short(_ t: Double) -> String { Date(timeIntervalSince1970: t).formatted(.dateTime.day().month(.abbreviated)) }
}

extension TrackMetrics {
    /// Ölçülemeyenler (tarihsiz ya da rakımsız dosya) hiç yazılmaz. `when`: en
    /// yüksek değerin yanında saati mi, günü mü yazılsın.
    func facts(_ when: (Double) -> String) -> [Fact] {
        var out: [Fact] = []
        if let v = averageSpeed { out.append(Fact(label: "Ortalama Hız", value: Fmt.speed(v))) }
        if let v = maxSpeed { out.append(Fact(label: "En Yüksek Hız", value: Fmt.speed(v), note: maxSpeedAt.map(when))) }
        // Tempo yalnızca yürürken ve koşarken anlamlıdır. Çiftler yan yana kalsın diye tek kalan ölçü sona yazılır.
        let time = averageSpeed.map { _ in Fact(label: "Hareket Süresi", value: Fmt.duration(moving)) }
        if let time, let v = averageSpeed, v < 4.5 { out += [time, Fact(label: "Tempo", value: Fmt.pace(v))] }
        if let lo = minEle, let hi = maxEle {
            out.append(Fact(label: "Tırmanış", value: Fmt.height(gain)))
            out.append(Fact(label: "İniş", value: Fmt.height(loss)))
            out.append(Fact(label: "En Yüksek Rakım", value: Fmt.height(hi), note: maxEleAt.map(when)))
            out.append(Fact(label: "En Alçak Rakım", value: Fmt.height(lo)))
        }
        if let a = averageHeart, let b = hrMax {
            out.append(Fact(label: "Ortalama Nabız", value: Int(a.rounded()).formatted()))
            out.append(Fact(label: "En Yüksek Nabız", value: Int(b.rounded()).formatted()))
        }
        if let time, !out.contains(where: { $0.label == time.label }) { out.append(time) }
        return out
    }
}

/// Yol boyunca rakım ve hız. En çok 120 nokta çizilir.
struct ProfileSections: View {
    let profile: [TrackDetail.Sample]
    /// Grafikte gezen parmağın altındaki an; kalkınca nil.
    var at: ((Double?) -> Void)?

    var body: some View {
        let heights = profile.compactMap { s in s.ele.map { ProfileChart.Point(km: s.km, value: $0, t: s.t) } }, speeds = profile.compactMap { s in s.speed.map { ProfileChart.Point(km: s.km, value: $0, t: s.t) } }
        if heights.count > 10, let lo = heights.map(\.value).min(), let hi = heights.map(\.value).max() {
            let pad = max(5, (hi - lo) * 0.1)
            Section("Rakım") { ProfileChart(points: heights, floor: lo - pad, top: hi + pad, unit: "m", color: .green, at: at) }
        }
        if speeds.count > 10, let hi = speeds.map(\.value).max() { Section("Hız") { ProfileChart(points: speeds, floor: 0, top: hi * 1.1, unit: "km/sa", color: .blue, at: at) } }
    }
}

/// Parmakla gezilen grafik: dokunulan yerin değeri ve oradan geçilen saat,
/// çizginin üstünde bunun için boş duran yerde yazar.
private struct ProfileChart: View {
    struct Point { let km: Double; let value: Double; let t: Double? }
    let points: [Point]
    let floor: Double
    let top: Double
    let unit: String
    let color: Color
    var at: ((Double?) -> Void)?
    /// Seçili nokta. Parmak oynadıkça değil, nokta değişince yenilenir.
    @State private var picked: Int?

    var body: some View {
        Chart {
            ForEach(points.indices, id: \.self) { i in
                let p = points[i]
                AreaMark(x: .value("Yol", p.km), yStart: .value("Taban", floor), yEnd: .value(unit, p.value)).foregroundStyle(color.opacity(0.18))
                LineMark(x: .value("Yol", p.km), y: .value(unit, p.value)).foregroundStyle(color).lineStyle(StrokeStyle(lineWidth: 2, lineJoin: .round))
            }
            if let i = picked, points.indices.contains(i) {
                let p = points[i]
                RuleMark(x: .value("Yol", p.km), yStart: .value("Taban", floor), yEnd: .value("Tavan", top))
                    .foregroundStyle(Color.secondary)
                    .lineStyle(StrokeStyle(lineWidth: 1))
                    .annotation(position: .top, spacing: 4, overflowResolution: .init(x: .fit(to: .chart), y: .disabled)) { tip(p) }
                PointMark(x: .value("Yol", p.km), y: .value(unit, p.value)).foregroundStyle(color).symbolSize(70)
            }
        }
        .chartXSelection(value: Binding(get: { picked.flatMap { points.indices.contains($0) ? points[$0].km : nil } }, set: { pick($0) }))
        .chartYScale(domain: floor...top, range: .plotDimension(startPadding: 0, endPadding: 36))
        .chartXScale(domain: 0...max(0.1, points.last?.km ?? 0.1))
        .chartYAxis { AxisMarks(values: .automatic(desiredCount: 3)) { v in AxisGridLine(); AxisValueLabel { if let n = v.as(Double.self) { Text("\(Int(n)) \(unit)") } } } }
        .chartXAxis { AxisMarks(values: .automatic(desiredCount: 4)) { v in AxisGridLine(); AxisValueLabel { if let n = v.as(Double.self) { Text("\(n.formatted(.number.precision(.fractionLength(0...1)))) km") } } } }
        .frame(height: 176)
        .padding(.vertical, 6)
        .accessibilityLabel("Yol boyunca \(unit == "m" ? "rakım" : "hız")")
        .id("grafik-" + unit)
        // Benzetici denemesi: `-grafikSec YES` ortadaki noktayı seçer.
        .onAppear { if UserDefaults.standard.bool(forKey: "grafikSec") { picked = points.count / 2 } }
    }

    private func pick(_ km: Double?) {
        let i = km.flatMap { k in points.indices.min { abs(points[$0].km - k) < abs(points[$1].km - k) } }
        guard i != picked else { return }
        picked = i
        at?(i.flatMap { points[$0].t })
    }

    private func tip(_ p: Point) -> some View {
        HStack(spacing: 6) {
            Text("\(p.value.formatted(.number.precision(.fractionLength(0)))) \(unit)").fontWeight(.semibold)
            Text(when(p)).foregroundStyle(.secondary)
        }
        .font(.subheadline)
        .monospacedDigit()
        .fixedSize()
        .padding(.horizontal, 10)
        .padding(.vertical, 5)
        .background(Color(.tertiarySystemFill), in: .capsule)
    }

    /// Geçilen saat; iz bir günden uzunsa günüyle. Tarihsiz izde kaçıncı kilometre olduğu.
    private func when(_ p: Point) -> String {
        guard let t = p.t else { return Fmt.distance(p.km * 1000) }
        guard let a = points.first(where: { $0.t != nil })?.t, let b = points.last(where: { $0.t != nil })?.t, LogStore.dayName(Date(timeIntervalSince1970: a)) != LogStore.dayName(Date(timeIntervalSince1970: b)) else { return Fmt.clock(t) }
        return Fmt.short(t) + " " + Fmt.clock(t)
    }
}

/// Bir günün arka planda çıkarılan ayrıntıları.
struct DayDetail: Sendable {
    struct Mode: Sendable { let mode: TravelMode; var meters = 0.0; var seconds = 0.0; var max: Double? }
    var total = TrackMetrics()
    var profile: [TrackDetail.Sample] = []
    var modes: [Mode] = []
    /// Evden (ilk duruştan) çıkış ve son varış.
    var out: Double?
    var back: Double?

    init(_ track: [Segment], items: [DayItem]) {
        let d = TrackDetail(track)
        total = d.total
        profile = d.profile
        var found: [TravelMode: Mode] = [:]
        for i in items {
            guard case .trip(let m) = i.kind else { continue }
            out = min(out ?? i.from, i.from)
            back = max(back ?? i.to, i.to)
            var x = found[m] ?? Mode(mode: m)
            x.meters += i.distance
            x.seconds += i.duration
            if m != .flight, let v = TrackDetail(GPX.clip(track, from: i.from, to: i.to)).total.maxSpeed { x.max = max(x.max ?? 0, v) }
            found[m] = x
        }
        modes = found.values.sorted { ($0.meters, $0.mode.rawValue) > ($1.meters, $1.mode.rawValue) }
    }

    var facts: [Fact] {
        var f = total.facts(Fmt.clock)
        if let out, let back { f += [Fact(label: "İlk Çıkış", value: Fmt.clock(out)), Fact(label: "Son Varış", value: Fmt.clock(back))] }
        return f
    }
}

extension ItemRow {
    /// Bir ulaşım türünün toplamı.
    init(mode m: TravelMode, meters: Double, seconds: Double, max: Double? = nil) {
        let average = seconds > 0 ? meters / seconds : 0
        self.init(icon: m.icon, color: m.color, title: m.title, subtitle: max.map { "Ort. \(Fmt.speedNumber(average)), en çok \(Fmt.speed($0))" } ?? "\(Fmt.duration(seconds)) · ort. \(Fmt.speed(average))", value: Fmt.distance(meters))
    }
}

/// Bir ayın ayrıntıları: telefonun günleri ve bilgisayardan gelen kayıtlar.
struct MonthView: View {
    @State private var month: Date
    @State private var sums: Sums?
    @Environment(\.embedded) private var embedded
    private var history: History { .shared }
    private var archive: Archive { .shared }

    /// `month`: "2026-12"
    init(month: String) { _month = State(initialValue: LogStore.date(month + "-01") ?? Date()) }

    private struct Sums: Sendable {
        var pass = Passport()
        var modes = PeriodStats([DaySummary]())
        var total = TrackMetrics()
        var sources: [String: Passport.Source] = [:]
        var lines: [[Double]] = []
        /// Okunacak ve okunan kayıt sayısı.
        var files = 0
        var done = 0
        var missing = 0
    }

    private struct Bar: Identifiable { let date: Date; let km: Double; var id: Date { date } }

    private var name: String { String(LogStore.dayName(month).prefix(7)) }
    private var next: Date { Calendar.current.date(byAdding: .month, value: 1, to: month) ?? month }
    private var title: String { month.formatted(.dateTime.month(.wide).year()) }
    private var key: String { "\(name)|\(archive.edition)|\(history.edition)" }

    var body: some View {
        List {
            if let s = sums {
                if s.pass.days == 0 { ContentUnavailableView(history.loading ? "Okunuyor…" : "Bu ayda kayıt yok", systemImage: "calendar").bareRow() } else { page(s) }
            } else { ProgressView().frame(maxWidth: .infinity).bareRow() }
        }
        .screenList()
        .screenTitle(title)
        .toolbar {
            if !embedded {
                ToolbarItemGroup(placement: .topBarTrailing) {
                    Button("Önceki Ay", systemImage: "chevron.left") { step(-1) }
                    Button("Sonraki Ay", systemImage: "chevron.right") { step(1) }.disabled(next > Date())
                }
            }
        }
        .stage(scene)
        .task(id: key) { await load() }
    }

    private func step(_ n: Int) { month = Calendar.current.date(byAdding: .month, value: n, to: month) ?? month }

    @ViewBuilder private func page(_ s: Sums) -> some View {
        Section { DayCard(title: title, distance: Fmt.distance(s.pass.ground), facts: cardFacts(s)).bareRow() }
        Section {
            FactGrid(facts: facts(s))
        } header: { Text("Ayrıntılar") } footer: {
            if s.done < s.files { Text("Bilgisayardaki kayıtlar okunuyor: \(s.done) / \(s.files)").monospacedDigit() }
            else if s.missing > 0 { Text("\(s.missing) kaydın dosyasına ulaşılamadı; hız ve rakımı burada yok.") }
        }
        if s.pass.daily.count > 1 { Section("Gün Gün") { chart(s) } }
        let best = highlights(s)
        if !best.isEmpty { Section("Öne Çıkanlar") { ForEach(best, id: \.title) { b in if let r = b.route { NavigationLink(value: r) { row(b) } } else { row(b) } } } }
        let modes = s.modes.modes.sorted { ($0.value.meters, $0.key.rawValue) > ($1.value.meters, $1.key.rawValue) }.filter { $0.value.meters > 0 }
        if !modes.isEmpty {
            Section {
                ForEach(modes, id: \.key) { m, t in ItemRow(mode: m, meters: t.meters, seconds: t.seconds) }
            } header: { Text("Ulaşım") } footer: { if s.sources.values.contains(where: { $0 != .phone }) { Text("iPhone ile kaydedilen günler.") } }
        }
        Section("Günler") {
            ForEach(s.pass.daily.sorted { $0.key > $1.key }, id: \.key) { d, m in
                let row = ItemRow(title: LogStore.date(d).map(Fmt.day) ?? d, value: Fmt.distance(m))
                if embedded { Button { Nav.shared.look(at: d) } label: { row }.buttonStyle(.plain) } else { NavigationLink(value: Route.opening(d) ?? .day(d)) { row } }
            }
        }
    }

    private func cardFacts(_ s: Sums) -> [(label: String, value: String)] {
        var f = [(label: "Gün", value: s.pass.days.formatted()), (label: "Günde", value: Fmt.distance(s.pass.ground / Double(max(1, s.pass.days))))]
        if s.pass.flights > 0 { f.append((label: "Uçuş", value: s.pass.flights.formatted())) } else if !s.pass.districts.isEmpty { f.append((label: "İlçe", value: s.pass.districts.count.formatted())) }
        return f
    }

    private func facts(_ s: Sums) -> [Fact] { s.total.facts(Fmt.short) }

    private struct Highlight { let icon: String; let color: Color; let title: String; let day: String; let value: String; let route: Route? }

    private func row(_ b: Highlight) -> some View { ItemRow(icon: b.icon, color: b.color, title: b.title, subtitle: LogStore.date(b.day).map(Fmt.day) ?? b.day, value: b.value) }

    private func highlights(_ s: Sums) -> [Highlight] {
        func day(_ t: Double) -> String { LogStore.dayName(Date(timeIntervalSince1970: t)) }
        var out: [Highlight] = []
        if let b = s.pass.best { out.append(.init(icon: "point.topleft.down.to.point.bottomright.curvepath.fill", color: .orange, title: "En Uzun Gün", day: b.day, value: Fmt.distance(b.meters), route: Route.opening(b.day))) }
        if let v = s.total.maxSpeed, let t = s.total.maxSpeedAt { out.append(.init(icon: "gauge.with.needle.fill", color: .blue, title: "En Hızlı An", day: day(t), value: Fmt.speed(v), route: Route.opening(day(t)))) }
        if let e = s.total.maxEle, let t = s.total.maxEleAt { out.append(.init(icon: "mountain.2.fill", color: .green, title: "En Yüksek Nokta", day: day(t), value: Fmt.height(e), route: Route.opening(day(t)))) }
        return out
    }

    private func chart(_ s: Sums) -> some View {
        let bars = s.pass.daily.compactMap { d, m in LogStore.date(d).map { Bar(date: $0, km: m / 1000) } }
        return Chart(bars) { b in BarMark(x: .value("Gün", b.date, unit: .day), y: .value("Kilometre", b.km)).foregroundStyle(.blue).cornerRadius(3) }
            .chartXScale(domain: month...next)
            .chartYAxis { AxisMarks(values: .automatic(desiredCount: 3)) { v in AxisGridLine(); AxisValueLabel { if let n = v.as(Double.self) { Text("\(n.formatted(.number.precision(.fractionLength(0...1)))) km") } } } }
            .frame(height: 140)
            .padding(.vertical, 6)
            .accessibilityLabel("Gün gün kilometre")
    }

    private var scene: MapScene {
        let k = "ay-\(name)-\(sums?.lines.count ?? -1)"
        var s = MapScene(key: k, fitKey: k)
        guard let l = sums?.lines, !l.isEmpty else { s.fit = .none; return s }
        s.lines = [.tracks(k, l)]
        return s
    }

    private func load() async {
        let days = history.days, records = archive.records, lines = history.lines, a = LogStore.dayName(month), b = LogStore.dayName(next)
        var (s, ids) = await Task.detached(priority: .userInitiated) { () -> (Sums, [String]) in
            var s = Sums()
            let mine = days.filter { $0.day >= a && $0.day < b }
            s.pass = Passport(days: mine, records: records, from: a, to: b)
            s.modes = PeriodStats(mine)
            s.sources = Passport.sources(days: mine, records: records, from: a, to: b)
            for d in mine where s.sources[d.day] == .phone { s.total += d.metrics ?? TrackMetrics(); s.lines += lines[d.day] ?? [] }
            var ids: [String] = [], seen = Set<String>()
            for (_, x) in s.sources.sorted(by: { $0.key < $1.key }) { if case .records(let r) = x { ids += r.filter { seen.insert($0).inserted } } }
            s.lines += records.filter { seen.contains($0.id) }.flatMap(\.lines)
            s.files = ids.count
            return (s, ids)
        }.value
        guard !Task.isCancelled else { return }
        sums = s
        // Kayıtlar tek tek okunur; ekran saniyede en çok iki kez yenilenir.
        var shown = Date()
        for id in ids {
            let d = await archive.detail(id)
            guard !Task.isCancelled else { return }
            s.done += 1
            if let d { for (day, m) in d.days { if case .records(let r) = s.sources[day], r.contains(id) { s.total += m } } } else { s.missing += 1 }
            if Date().timeIntervalSince(shown) > 0.5 { sums = s; shown = Date() }
        }
        sums = s
    }
}
