import SwiftUI
import TrackerCore

/// Bütün uçuşlar: haritada yaylar, listede yıl yıl.
struct FlightsView: View {
    struct Row: Identifiable, Sendable { let flight: Flight; let title: String; let subtitle: String; var id: String { flight.id } }
    struct Year: Identifiable, Sendable { let id: String; var rows: [Row] }
    struct Sums: Sendable {
        var years: [Year] = []
        var facts: [Fact] = []
        var arcs: [[Double]] = []
        var ports: [(id: String, lat: Double, lon: Double, name: String)] = []
        var estimated = false
    }

    let kept: TravelsView.Kept<Sums>
    @State private var sums: Sums?
    private var key: String { "\(archive.edition)|\(long.edition)|\(history.past)|\(Regions.shared.countries != nil)|\(AppData.shared.districts != nil)" }
    private var history: History { .shared }
    private var archive: Archive { .shared }
    private var long: LongRecords { .shared }

    var body: some View {
        List {
            TravelsView.Choice()
            if let s = sums {
                if s.years.isEmpty {
                    ContentUnavailableView(history.loading || archive.progress != nil || long.busy ? "Okunuyor…" : "Henüz uçuş yok", systemImage: "airplane").bareRow()
                } else {
                    Section { FactGrid(facts: s.facts) } footer: {
                        Text(long.busy ? "Uzun kayıtların günlerine bakılıyor…" : s.estimated ? "Uçakta GPS çoğu zaman kesilir; bilgisayardaki kayıtlarda uçuş, hızdan ve iki havalimanı arasındaki boşluktan anlaşılır. Eksik olabilir." : "")
                    }
                    ForEach(s.years) { y in
                        Section {
                            ForEach(y.rows) { r in NavigationLink(value: route(r.flight)) { row(r) } }
                        } header: { SectionHead(title: y.id, detail: "\(y.rows.count) uçuş") }
                    }
                }
            } else { ProgressView().frame(maxWidth: .infinity).bareRow() }
        }
        .screenList()
        .stage(scene)
        .task { archive.refreshIfOld(); Regions.shared.load() }
        .task(id: key) { long.load(); await load() }
    }

    private func row(_ r: Row) -> some View {
        ItemRow(icon: "airplane", color: .pink, title: r.title, subtitle: r.subtitle, value: Fmt.distance(r.flight.meters), mark: r.flight.origin == .phone ? "iphone" : "desktopcomputer")
    }

    private func route(_ f: Flight) -> Route {
        guard case .record(let id) = f.origin else { return .day(f.day) }
        return f.until == nil ? Route.on(f.day, record: id) : .record(id)
    }

    private var scene: MapScene {
        let s = sums ?? Sums(), key = "ucuslar-\(s.arcs.count)-\(s.ports.count)"
        var m = MapScene(key: key, fitKey: key)
        if s.arcs.isEmpty { m.fit = .none; return m }
        m.lines = [.init(id: key, parts: Tracks(s.arcs), paint: .own(.systemPink), size: .exact(2.5), arc: true, alpha: 0.85)]
        m.pins = s.ports.map { .init(id: $0.id, lat: $0.lat, lon: $0.lon, title: $0.name) }
        return m
    }

    private func load() async {
        let key = key
        if kept.key == key, let v = kept.value { sums = v; return }
        let days = history.days, lines = history.lines, records = archive.records, long = long.days, airports = AppData.shared.airports
        let districts = AppData.shared.districts, countries = Regions.shared.countries
        let r = await Task.detached(priority: .userInitiated) { () -> Sums in
            let list = Flight.list(days: days, lines: lines, records: records, long: long, airports: airports)
            var s = Sums(), ports: [String: (end: Flight.End, count: Int)] = [:], pairs = Set<String>()
            func name(_ e: Flight.End) -> String {
                if let a = e.airport { return Fmt.city(a) }
                if let d = districts?.nearestName(lat: e.lat, lon: e.lon) { return d.components(separatedBy: ", ").last ?? d }
                return countries?.name(lat: e.lat, lon: e.lon).map(Regions.country) ?? "?"
            }
            // Havalimanı bilinmeyen uçlar şehirde tek noktadır.
            func key(_ e: Flight.End) -> String { e.airport?.iata ?? "~\(name(e))" }
            for f in list {
                let codes = [f.from, f.to].compactMap { $0.airport?.iata }
                let sub = [SpotView.span(f.day, f.until), codes.count == 2 ? codes.joined(separator: "–") : nil].compactMap { $0 }.joined(separator: " · ")
                let row = Row(flight: f, title: "\(name(f.from)) → \(name(f.to))", subtitle: sub), y = String(f.day.prefix(4))
                if s.years.last?.id == y { s.years[s.years.count - 1].rows.append(row) } else { s.years.append(Year(id: y, rows: [row])) }
                let a = key(f.from), b = key(f.to)
                for (k, e) in [(a, f.from), (b, f.to)] { ports[k] = (ports[k]?.end ?? e, (ports[k]?.count ?? 0) + 1) }
                // Gidiş ve dönüş haritada tek yaydır.
                if pairs.insert([a, b].sorted().joined(separator: ">")).inserted, let x = ports[a]?.end, let y = ports[b]?.end { s.arcs.append([x.lat, x.lon, y.lat, y.lon]) }
                if f.origin != .phone { s.estimated = true }
            }
            guard let far = list.max(by: { $0.meters < $1.meters }) else { return s }
            let top = ports.values.filter { $0.end.airport != nil }.max { ($0.count, key($1.end)) < ($1.count, key($0.end)) }
            s.facts = [Fact(label: "Uçuş", value: list.count.formatted()), Fact(label: "Toplam Mesafe", value: Fmt.distance(list.reduce(0) { $0 + $1.meters })),
                       Fact(label: "En Uzun Uçuş", value: Fmt.distance(far.meters), note: "\(name(far.from)) → \(name(far.to))"), Fact(label: "Havalimanı", value: ports.values.count { $0.end.airport != nil }.formatted())]
            if let top, top.count > 1 { s.facts.append(Fact(label: "En Çok Kullanılan", value: top.end.airport?.iata ?? "", note: "\(name(top.end)), \(top.count) kez")) }
            s.ports = ports.sorted { ($1.value.count, $0.key) < ($0.value.count, $1.key) }.prefix(60).map { (id: $0.key, lat: $0.value.end.lat, lon: $0.value.end.lon, name: name($0.value.end)) }
            return s
        }.value
        guard !Task.isCancelled else { return }
        sums = r
        kept.key = key
        kept.value = r
    }
}
