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
