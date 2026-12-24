import Charts
import SwiftUI
import TrackerCore

/// Hafta, ay ya da yılın dökümü; önceki dönemle karşılaştırılır.
struct SummaryView: View {
    private enum Unit: String, CaseIterable { case week = "Hafta", month = "Ay", year = "Yıl" }

    @State private var unit = Unit.week
    /// 0: içinde bulunulan dönem, -1: önceki…
    @State private var offset = 0

    private struct Period { let from: Date; let to: Date }

    private var component: Calendar.Component {
        switch unit {
        case .week: .weekOfYear
        case .month: .month
        case .year: .year
        }
    }

    private func period(_ k: Int) -> Period {
        let cal = Calendar.current
        let day = cal.date(byAdding: component, value: k, to: Date()) ?? Date()
        let i = cal.dateInterval(of: component, for: day) ?? DateInterval(start: day, duration: 86_400)
        return Period(from: i.start, to: i.end)
    }

    /// Süren dönem, öncekinin yalnızca aynı uzunluktaki başıyla karşılaştırılır.
    private var previous: Period {
        let p = period(offset - 1)
        guard offset == 0 else { return p }
        let cal = Calendar.current
        let passed = (cal.dateComponents([.day], from: period(0).from, to: cal.startOfDay(for: Date())).day ?? 0) + 1
        let end = cal.date(byAdding: .day, value: passed, to: p.from) ?? p.to
        return Period(from: p.from, to: min(end, p.to))
    }

    private func days(_ p: Period) -> [DaySummary] {
        let a = LogStore.dayName(p.from), b = LogStore.dayName(p.to)
        return History.shared.days.filter { $0.day >= a && $0.day < b }
    }

    private var title: String {
        let p = period(offset), last = p.to.addingTimeInterval(-1)
        switch unit {
        case .week: return p.from.formatted(.dateTime.day().month()) + " – " + last.formatted(.dateTime.day().month())
        case .month: return p.from.formatted(.dateTime.month(.wide).year())
        case .year: return p.from.formatted(.dateTime.year())
        }
    }

    var body: some View {
        let now = period(offset), list = days(now)
        let cur = PeriodStats(list), old = PeriodStats(days(previous))
        List {
            Section {
                Picker("Dönem", selection: $unit) { ForEach(Unit.allCases, id: \.self) { Text($0.rawValue).tag($0) } }.pickerStyle(.segmented)
                HStack {
                    Button("Önceki", systemImage: "chevron.left") { offset -= 1 }.labelStyle(.iconOnly)
                    Spacer()
                    Text(title).font(.headline)
                    Spacer()
                    Button("Sonraki", systemImage: "chevron.right") { offset += 1 }.labelStyle(.iconOnly).disabled(offset >= 0)
                }
                .buttonStyle(.borderless)
            }
            .listRowSeparator(.hidden)
            if list.isEmpty {
                if History.shared.loading { ProgressView() } else { Text("Bu dönemde kayıt yok.").foregroundStyle(.secondary) }
            } else {
                Section { chart(list) }
                totals(cur, old)
                modes(cur, old)
                places(now)
            }
        }
        .navigationTitle("Özet")
        .navigationBarTitleDisplayMode(.inline)
        .onChange(of: unit) { offset = 0 }
        .task { History.shared.refresh() }
    }

    private struct Bar: Identifiable { let id: String; let date: Date; let mode: TravelMode; let km: Double }

    private func bars(_ list: [DaySummary]) -> [Bar] {
        var sums: [String: Bar] = [:]
        for d in list {
            guard let date = LogStore.date(d.day) else { continue }
            let at = unit == .year ? Calendar.current.dateInterval(of: .month, for: date)?.start ?? date : date
            // Uçuş bütün çubukları ezer; toplamlarda ayrıca yazar.
            for t in d.trips where t.mode != .flight {
                let id = "\(at.timeIntervalSince1970)-\(t.mode.rawValue)"
                sums[id] = Bar(id: id, date: at, mode: t.mode, km: (sums[id]?.km ?? 0) + t.meters / 1000)
            }
        }
        return sums.values.sorted { ($0.date, $0.mode.rawValue) < ($1.date, $1.mode.rawValue) }
    }

    private func chart(_ list: [DaySummary]) -> some View {
        let p = period(offset), step: Calendar.Component = unit == .year ? .month : .day
        return Chart(bars(list)) { b in
            BarMark(x: .value("Tarih", b.date, unit: step), y: .value("km", b.km)).foregroundStyle(b.mode.color)
        }
        .chartXScale(domain: p.from...p.to)
        .chartYAxisLabel("km")
        .frame(height: 170)
        .accessibilityLabel("Günlere göre kilometre")
    }

    private func totals(_ cur: PeriodStats, _ old: PeriodStats) -> some View {
        let walked = (cur.modes[.foot]?.meters ?? 0) + (cur.modes[.run]?.meters ?? 0)
        let walkedOld = (old.modes[.foot]?.meters ?? 0) + (old.modes[.run]?.meters ?? 0)
        return Section {
            row("Yürüme", "figure.walk", Fmt.distance(walked), walked, walkedOld, old)
            row("Toplam yol", "road.lanes", Fmt.distance(cur.ground), cur.ground, old.ground, old)
            row("Yolda geçen süre", "clock", Fmt.duration(cur.travelSeconds), cur.travelSeconds, old.travelSeconds, old)
        } footer: {
            Text(old.days == 0 ? "Önceki dönemde kayıt yok." : offset == 0 ? "Yüzdeler önceki dönemin aynı gününe kadarına göredir." : "Yüzdeler önceki döneme göredir.")
        }
    }

    private func row(_ name: String, _ icon: String, _ value: String, _ a: Double, _ b: Double, _ old: PeriodStats) -> some View {
        HStack {
            Label(name, systemImage: icon)
            Spacer()
            Text(value).monospacedDigit().bold()
            if old.days > 0, b > 0 {
                let p = Int(((a - b) / b * 100).rounded())
                Text(p == 0 ? "aynı" : "\(p > 0 ? "▲" : "▼") %\(abs(p))").font(.caption.monospacedDigit()).foregroundStyle(.secondary).frame(width: 62, alignment: .trailing)
            }
        }
    }

    private func modes(_ cur: PeriodStats, _ old: PeriodStats) -> some View {
        let list = TravelMode.allCases.filter { (cur.modes[$0]?.meters ?? 0) > 0 }
        return Section("Ulaşım") {
            ForEach(list, id: \.self) { m in
                let t = cur.modes[m]!
                HStack {
                    Label { Text(m.title) } icon: { Image(systemName: m.icon).foregroundStyle(m.color) }
                    Spacer()
                    Text("\(t.count) kez · \(Fmt.duration(t.seconds)) · \(Fmt.distance(t.meters))").monospacedDigit().foregroundStyle(.secondary)
                }
            }
        }
    }

    private struct Spent: Identifiable { let place: PlaceVisits; let seconds: Double; var id: String { place.id } }

    private func places(_ p: Period) -> some View {
        let a = p.from.timeIntervalSince1970, b = p.to.timeIntervalSince1970
        let all = History.shared.places.map { Spent(place: $0, seconds: $0.seconds(from: a, to: b)) }.filter { $0.seconds > 0 }
        let top = Array(all.sorted { $0.seconds > $1.seconds }.prefix(6))
        return Section("En çok zaman geçirilen yerler") {
            ForEach(top) { s in
                NavigationLink(value: DaysRoute.place(s.id)) { LabeledContent(s.place.name, value: Fmt.duration(s.seconds)) }
            }
        }
    }
}
