import SwiftUI
import TrackerCore

/// Rekorlar: gidilen en uç yerler, en yüksek nokta, en uzun seri.
struct BestsView: View {
    private struct Row: Identifiable, Sendable {
        let id: String
        let icon: String
        let color: Color
        var mark: Bests.Mark
        /// "İlçe, İl" ya da ülke.
        var name = ""
        var value: String?
    }
    private struct Climb: Sendable { var past: Int; var day = ""; var top: Trace.Top? }
    private struct Sums: Sendable {
        var rows: [Row] = []
        var home: (lat: Double, lon: Double)?
        var streak: Bests.Streak?
    }

    @Environment(\.scenePhase) private var phase
    @State private var sums: Sums?
    @State private var top: Row?
    /// Telefonun günlerindeki en yüksek yer; gün değişmedikçe yeniden aranmaz.
    @State private var phone: Climb?
    private var history: History { .shared }
    private var archive: Archive { .shared }
    private var traces: Traces { .shared }

    private var rows: [Row] { (sums?.rows ?? []) + [top].compactMap { $0 } }

    var body: some View {
        List {
            if let s = sums {
                if s.rows.isEmpty { ContentUnavailableView(history.loading || archive.progress != nil ? "Okunuyor…" : "Henüz kayıt yok", systemImage: "trophy").bareRow() } else {
                    Section {
                        ForEach(rows) { r in NavigationLink(value: Self.route(r.mark)) { row(r) } }
                    } footer: { Text(traces.note ?? "Uçakla üstünden geçtiğiniz yerler sayılmaz.") }
                }
                if let k = s.streak {
                    Section {
                        NavigationLink(value: Route.month(String(k.to.prefix(7)))) { ItemRow(icon: "flame.fill", color: .pink, title: "En Uzun Seri", subtitle: SpotView.span(k.from, k.days > 1 ? k.to : nil), value: "\(k.days) gün") }
                    } footer: { Text("Arka arkaya yola çıktığınız günler.") }
                }
            } else { ProgressView().frame(maxWidth: .infinity).bareRow() }
        }
        .screenList()
        .navigationTitle("Rekorlar")
        .navigationBarTitleDisplayMode(.inline)
        .stage(scene)
        .task { Regions.shared.load(); archive.refreshIfOld(); PhotoLife.shared.refreshIfOld() }
        .task(id: "\(archive.edition)|\(phase == .active)") { if phase == .active { traces.load(all: true) } }
        .task(id: "\(archive.edition)|\(history.past)|\(PhotoLife.shared.edition)|\(names)") { await load() }
        .task(id: "\(archive.edition)|\(history.past)|\(traces.edition)|\(names)") { await climb() }
    }

    private var names: String { "\(AppData.shared.districts != nil)|\(Regions.shared.countries != nil)" }

    private func row(_ r: Row) -> some View {
        let m = r.mark
        let source = switch m.origin { case .phone: "iphone"; case .photo: "camera"; case .record: "desktopcomputer" }
        // Tek satıra sığsın: sağda değer varsa yalnızca ilçe, tarihten ay ve yıl yazar.
        let name = r.value == nil ? r.name : r.name.components(separatedBy: ", ")[0]
        let when = LogStore.date(m.day)?.formatted(.dateTime.month(.abbreviated).year()) ?? m.day
        return ItemRow(icon: r.icon, color: r.color, title: r.id, subtitle: "\(name) · \(when)", value: r.value, mark: source)
    }

    private static func route(_ m: Bests.Mark) -> Route {
        switch m.origin {
        case .phone: .day(m.day)
        case .photo: .photoDay(m.day)
        case .record(let id): m.until == nil ? Route.on(m.day, record: id) : .record(id)
        }
    }

    private var scene: MapScene {
        let rows = rows, key = "rekorlar-" + rows.map { "\($0.mark.lat),\($0.mark.lon),\($0.mark.day)" }.joined(separator: "|") + "\(sums?.home != nil)"
        var m = MapScene(key: key, fitKey: "rekorlar-\(rows.isEmpty)")
        if rows.isEmpty { m.fit = .none; return m }
        m.pins = rows.map { .init(id: $0.id, lat: $0.mark.lat, lon: $0.mark.lon, title: $0.id) }
        if let h = sums?.home, let f = rows.first(where: { $0.mark.meters > 0 }) {
            m.pins.append(.init(id: "ev", lat: h.lat, lon: h.lon, title: "Ev"))
            m.lines = [.init(id: key, parts: [[h.lat, h.lon, f.mark.lat, f.mark.lon]], paint: .own(.systemOrange), size: .exact(2.5), dashed: true, arc: true)]
        }
        // Bütün dünya telefona sığmaz: çok uzaktaki uç dışarıda kalır, listeden açılır.
        let lons = m.pins.map(\.lon).sorted(), middle = lons[lons.count / 2]
        if lons[lons.count - 1] - lons[0] > 70 {
            let near = m.pins.filter { abs($0.lon - middle) < 30 }, x = near.map(\.lon), y = near.map(\.lat)
            if let w = x.min(), let e = x.max(), let s = y.min(), let n = y.max() { m.fit = .box(MapScene.box(south: s - 2, west: w - 2, north: n + 2, east: e + 2)) }
        }
        m.onTap = { id in if let r = rows.first(where: { $0.id == id }) { Nav.shared.push(Self.route(r.mark)) } }
        return m
    }

    // MARK: Hesap

    private nonisolated static func name(_ m: Bests.Mark, _ districts: Districts?, _ countries: Districts?) -> String {
        districts?.nearestName(lat: m.lat, lon: m.lon) ?? countries?.nearestName(lat: m.lat, lon: m.lon).map(Regions.country) ?? "Deniz"
    }

    private func load() async {
        let days = history.days, lines = history.ground, records = archive.records, places = history.places, photos = await PhotoLife.shared.proven()
        let districts = AppData.shared.districts, countries = Regions.shared.countries
        var s = await Task.detached(priority: .userInitiated) { () -> Sums in
            let home = Bests.home(places).map { (lat: $0.lat, lon: $0.lon) }, b = Bests(days: days, lines: lines, records: records, photos: photos, home: home)
            var s = Sums(home: home, streak: Bests.streak(Passport(days: days, records: records).daily))
            func add(_ id: String, _ icon: String, _ color: Color, _ m: Bests.Mark?, _ value: String? = nil) {
                if let m { s.rows.append(Row(id: id, icon: icon, color: color, mark: m, name: Self.name(m, districts, countries), value: value)) }
            }
            add("En Kuzey", "arrow.up", .blue, b.north)
            add("En Güney", "arrow.down", .orange, b.south)
            add("En Doğu", "arrow.right", .purple, b.east)
            add("En Batı", "arrow.left", .teal, b.west)
            if let f = b.farthest, f.meters > 1000 { add("Evden En Uzak", "house.fill", .brown, f, Fmt.distance(f.meters)) }
            return s
        }.value
        guard !Task.isCancelled else { return }
        sums = s
        // Aylar süren kayıtta hangi gün olduğu yalnızca dosyasında yazar.
        for i in s.rows.indices {
            let m = s.rows[i].mark
            guard m.until != nil, case .record(let id) = m.origin else { continue }
            if let d = await archive.visits(id, at: Spot(lat: m.lat, lon: m.lon))?.days.first { s.rows[i].mark.day = d; s.rows[i].mark.until = nil }
            guard !Task.isCancelled else { return }
        }
        sums = s
    }

    private func climb() async {
        let past = history.past, days = history.days, edits = AppData.shared.edits, records = archive.records, tops = traces.list
        if phone?.past != past {
            let r = await Task.detached(priority: .userInitiated) { () -> Climb in
                var best = Climb(past: past)
                // Günün özetindeki en yüksek ölçüm üst sınırdır: geçemeyecek günün izi açılmaz.
                for d in days.sorted(by: { ($0.metrics?.maxEle ?? -1) > ($1.metrics?.maxEle ?? -1) }).prefix(30) {
                    guard let e = d.metrics?.maxEle, e > best.top?.ele ?? 0, let date = LogStore.date(d.day) else { break }
                    let t = autoreleasepool { LogStore.track(localDay: date, edits: edits).summit }
                    if let t, t.ele > best.top?.ele ?? 0 { best.day = d.day; best.top = t }
                }
                return best
            }.value
            guard !Task.isCancelled else { return }
            phone = r
        }
        let mine = phone, districts = AppData.shared.districts, countries = Regions.shared.countries
        let r = await Task.detached(priority: .userInitiated) { () -> Row? in
            var best: (top: Trace.Top, day: String, until: String?, origin: Origin)?
            if let m = mine, let t = m.top { best = (t, m.day, nil, .phone) }
            for r in records {
                guard let t = tops[r.id]?.top, t.ele > best?.top.ele ?? 0, let s = First.span(r, .current) else { continue }
                best = (t, t.t.map { DayIndex.name(Date(timeIntervalSince1970: $0), .current) } ?? s.day, t.t == nil ? s.until : nil, .record(r.id))
            }
            guard let b = best else { return nil }
            let m = Bests.Mark(lat: b.top.lat, lon: b.top.lon, day: b.day, until: b.until, origin: b.origin)
            return Row(id: "En Yüksek", icon: "mountain.2.fill", color: .green, mark: m, name: Self.name(m, districts, countries), value: Fmt.height(b.top.ele))
        }.value
        if !Task.isCancelled { top = r }
    }
}
