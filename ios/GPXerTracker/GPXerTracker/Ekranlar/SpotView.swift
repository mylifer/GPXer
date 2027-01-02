import MapKit
import SwiftUI
import TrackerCore

/// "Buraya ne zaman geldim?": haritada basılı tutulan yerden geçilen günler.
struct SpotView: View {
    @State private var spot: Spot
    @State private var sums: Sums?
    /// Çok günlük kayıt → dosyasından bulunan günler.
    @State private var exact: [String: [String]] = [:]
    @State private var reading = false
    /// İzden ya da dosyadan bulunan saatler: gün ya da kayıt → aralıklar.
    @State private var hours: [String: [SpotTime]] = [:]
    @State private var queue = Queue()
    private var history: History { .shared }
    private var archive: Archive { .shared }

    init(spot: Spot) { _spot = State(initialValue: spot) }

    /// Dosyalar teker teker okunur: hızlı kaydırırken onlarcası birden açılmasın.
    private actor Queue {
        private var last: Task<[SpotTime], Never>?
        func run(_ work: @escaping @Sendable () async -> [SpotTime]) async -> [SpotTime] {
            let before = last
            let t = Task(priority: .utility) { _ = await before?.value; return await work() }
            last = t
            return await t.value
        }
    }

    private struct Year: Identifiable, Sendable { let id: String; var visits: [SpotVisit] }

    private struct Sums: Sendable {
        var spot: Spot
        var name = ""
        var years: [Year] = []
        var first: SpotVisit?
        var last: SpotVisit?
        var count = 0
        var seconds = 0.0
        var names: [String: String] = [:]
        var lines = Tracks()
    }

    /// Bir açılışta en çok bu kadar uzun dosya okunur.
    private static let files = 12

    var body: some View {
        List {
            Section { Segments(title: "Çevresi", selection: $spot.radius, options: Spot.sizes.map { ($0, Self.size($0)) }).bareRow() }
            if let s = sums {
                if s.count == 0 {
                    ContentUnavailableView(archive.progress != nil || history.loading ? "Okunuyor…" : "Buradan geçmemişsiniz", systemImage: "mappin.slash",
                                           description: spot.radius < Spot.sizes.last! ? Text("Çevresini genişletip yeniden bakabilirsiniz.") : nil).bareRow()
                } else { page(s) }
            } else { ProgressView().frame(maxWidth: .infinity).bareRow() }
        }
        .screenList()
        .navigationTitle(sums?.name ?? "")
        .navigationBarTitleDisplayMode(.inline)
        .stage(scene)
        .task(id: "\(spot.radius)|\(archive.edition)|\(PhotoLife.shared.edition)|\(history.past)|\(AppData.shared.districts != nil)|\(AppData.shared.places.count)|\(Regions.shared.countries != nil)") { await load() }
        .task { archive.refreshIfOld(); PhotoLife.shared.refreshIfOld() }
    }

    @ViewBuilder private func page(_ s: Sums) -> some View {
        Section {
            FactGrid(facts: facts(s)).task(id: [s.first, s.last].map { $0.map { source($0, s.spot) } ?? "" }) {
                for v in [s.last, s.first] { if let v { await find(v, s.spot) } }
            }
        } header: { Text("Buraya Ne Zaman Geldim?") } footer: {
            if reading { Text("Uzun kayıtların günlerine bakılıyor…") }
        }
        ForEach(s.years) { y in
            Section {
                ForEach(y.visits) { v in row(v, s.names, s.spot).task(id: source(v, s.spot)) { await find(v, s.spot) } }
            } header: { SectionHead(title: y.id, detail: "\(y.visits.count) gün") }
        }
    }

    private func facts(_ s: Sums) -> [Fact] {
        var f: [Fact] = []
        if let a = s.first { f.append(Fact(label: "İlk Geliş" + hour(a, s.spot, \.first), value: Self.date(a.day))) }
        if let b = s.last { f.append(Fact(label: "Son Geliş" + hour(b, s.spot, \.last), value: Self.date(b.until ?? b.day))) }
        f.append(Fact(label: "Gelinen Gün", value: s.count.formatted()))
        // Yalnızca telefon durulan süreyi bilir.
        if s.seconds >= 60 { f.append(Fact(label: "Geçirilen Süre", value: Fmt.duration(s.seconds))) }
        return f
    }

    @ViewBuilder private func row(_ v: SpotVisit, _ names: [String: String], _ spot: Spot) -> some View {
        let at = clock(v, spot)
        switch v.origin {
        case .record(let id):
            let r = ItemRow(icon: "point.topleft.down.to.point.bottomright.curvepath.fill", color: .indigo, title: Self.span(v.day, v.until), subtitle: at + (names[id] ?? "Kayıt"), mark: "desktopcomputer")
            NavigationLink(value: v.until == nil ? Route.on(v.day, record: id) : .record(id)) { r }
        case .photo:
            NavigationLink(value: Route.photoDay(v.day)) { ItemRow(icon: "photo.fill", color: .pink, title: Self.span(v.day, nil), subtitle: at + "Fotoğraflardan", mark: "camera") }
        case .phone:
            NavigationLink(value: Route.day(v.day)) {
                ItemRow(icon: v.seconds > 0 ? "mappin" : "arrow.left.arrow.right", color: .blue, title: Self.span(v.day, nil), subtitle: v.seconds > 0 ? (at.isEmpty ? "Burada durdunuz" : String(at.dropLast(3))) : at + "Yakınından geçtiniz", value: v.seconds > 0 ? Fmt.duration(v.seconds) : nil, mark: "iphone")
            }
        }
    }

    // MARK: Saatler

    private func source(_ v: SpotVisit, _ spot: Spot) -> String {
        if case .record(let id) = v.origin { return "\(id)|\(Int(spot.radius))" }
        return "\(v.day)|\(Int(spot.radius))"
    }

    /// O günkü aralıklar; bilinmiyorsa boş.
    private func spans(_ v: SpotVisit, _ spot: Spot) -> (all: [SpotTime], from: Double, to: Double) {
        guard v.until == nil, let d = LogStore.date(v.day) else { return ([], 0, 0) }
        let (from, to) = LogStore.dayRange(d)
        return (SpotTime.within(v.times.isEmpty ? hours[source(v, spot)] ?? [] : v.times, from: from, to: to), from, to)
    }

    /// Günün ilk ya da son gelişinin saati: ", 14:05". Gün başında zaten oradaysa yazılmaz.
    private func hour(_ v: SpotVisit, _ spot: Spot, _ which: ([SpotTime]) -> SpotTime?) -> String {
        let s = spans(v, spot)
        return which(s.all).flatMap { $0.from > s.from ? ", " + Fmt.clock($0.from) : nil } ?? ""
    }

    /// "14:05 – 15:20 · " ya da "09:10, 18:45 · "; bilinmiyorsa boş.
    private func clock(_ v: SpotVisit, _ spot: Spot) -> String {
        let (all, from, to) = spans(v, spot)
        guard !all.isEmpty else { return "" }
        let text = all.prefix(2).map { t in
            if t.from <= from, t.to >= to - 60 { return "Bütün gün" }
            return t.to - t.from < 120 ? Fmt.clock(t.from) : "\(Fmt.clock(t.from)) – \(Fmt.clock(t.to))"
        }.joined(separator: ", ")
        return text + (all.count > 2 ? " +\(all.count - 2)" : "") + " · "
    }

    /// Satır ekrana gelince saati bulunur; hızla geçilen satır için dosya açılmaz.
    private func find(_ v: SpotVisit, _ spot: Spot) async {
        let key = source(v, spot)
        guard v.until == nil, v.times.isEmpty, hours[key] == nil else { return }
        try? await Task.sleep(for: .milliseconds(200))
        guard !Task.isCancelled else { return }
        let found: [SpotTime]
        switch v.origin {
        case .photo: return
        case .record(let id):
            let archive = archive
            found = await queue.run { await archive.visits(id, at: spot)?.times ?? [] }
        case .phone:
            guard let d = LogStore.date(v.day) else { return }
            let edits = AppData.shared.edits, air = history.days.first { $0.day == v.day }?.trips.filter { $0.mode == .flight }.map { SpotTime(from: $0.from, to: $0.to) } ?? []
            found = await queue.run { autoreleasepool { spot.times(LogStore.track(localDay: d, edits: edits), air: air) } }
        }
        hours[key] = found
    }

    nonisolated static func size(_ r: Double) -> String { r < 1000 ? "\(Int(r)) m" : "\(Int(r / 1000)) km" }
    nonisolated static func date(_ day: String) -> String { LogStore.date(day)?.formatted(.dateTime.day().month(.abbreviated).year()) ?? day }

    /// "12 Mayıs 2019", "22 – 25 Ara 2026", "4 Haz – 2 Eyl 2019" ya da "30 Ara 2019 – 2 Oca 2020":
    /// ortak ay ve yıl bir kez yazılır, dar satıra sığar.
    nonisolated static func span(_ day: String, _ until: String?) -> String {
        guard let until else { return LogStore.date(day).map(Fmt.day) ?? day }
        guard let a = LogStore.date(day), day.prefix(4) == until.prefix(4) else { return "\(date(day)) – \(date(until))" }
        let first = day.prefix(7) == until.prefix(7) ? a.formatted(.dateTime.day()) : a.formatted(.dateTime.day().month(.abbreviated))
        return "\(first) – \(date(until))"
    }

    // MARK: Harita

    private var scene: MapScene {
        let id = "burasi-\(spot.lat)-\(spot.lon)-\(Int(spot.radius))", ready = sums.map { $0.spot == spot } ?? false, lines = ready ? sums?.lines ?? Tracks() : Tracks()
        var s = MapScene(key: "\(id)-\(lines.count)-\(archive.edition)", fitKey: id)
        if !lines.isEmpty { s.lines.append(.tracks("\(id)-\(lines.count)-\(archive.edition)", lines)) }
        s.lines.append(.init(id: id, parts: [Self.circle(spot)], paint: .own(.systemOrange), size: .exact(3), dashed: true))
        s.pins = [.init(id: id, lat: spot.lat, lon: spot.lon)]
        let c = MKMapPoint(.init(latitude: spot.lat, longitude: spot.lon)), half = spot.radius * 1.8 * MKMapPointsPerMeterAtLatitude(spot.lat)
        s.fit = .box(MKMapRect(x: c.x - half, y: c.y - half, width: 2 * half, height: 2 * half))
        return s
    }

    private static func circle(_ s: Spot) -> [Double] {
        let k = 111_195.0, c = max(0.05, cos(s.lat * .pi / 180))
        return (0...72).flatMap { i -> [Double] in
            let a = Double(i) * .pi / 36
            return [s.lat + s.radius * sin(a) / k, s.lon + s.radius * cos(a) / k / c]
        }
    }

    // MARK: Hesap

    private func load() async {
        let spot = spot, days = history.days, lines = history.ground, records = archive.records, names = RouteName.source
        let name = await title(), photos = await PhotoLife.shared.gaps()
        func work(_ exact: [String: [String]]) async -> Sums {
            await Task.detached(priority: .userInitiated) {
                let list = SpotVisit.list(spot, days: days, lines: lines, records: records, photos: photos, exact: exact)
                var s = Sums(spot: spot, name: name)
                for v in list {
                    let y = String(v.day.prefix(4))
                    if s.years.last?.id == y { s.years[s.years.count - 1].visits.append(v) } else { s.years.append(Year(id: y, visits: [v])) }
                }
                s.count = list.count
                s.first = list.last
                s.last = list.first
                s.seconds = list.reduce(0) { $0 + $1.seconds }
                var used = Set<String>()
                for v in list {
                    switch v.origin {
                    case .record(let id): used.insert(id)
                    case .photo: break
                    case .phone: if let l = lines[v.day] { s.lines += l.flatMap(spot.near) }
                    }
                }
                for r in records where used.contains(r.id) { s.names[r.id] = names.title(r); s.lines += r.ground.flatMap(spot.near) }
                return s
            }.value
        }
        let first = await work(exact)
        guard !Task.isCancelled else { return }
        sums = first
        // Aylar süren kayıtta hangi gün gelindiği yalnızca dosyasında yazar.
        let long = first.years.flatMap(\.visits).compactMap { v -> String? in if v.until != nil, case .record(let id) = v.origin { id } else { nil } }.prefix(Self.files)
        guard !long.isEmpty else { return }
        reading = true
        defer { reading = false }
        var found: [String: [String]] = [:]
        for id in long {
            if let v = await archive.visits(id, at: spot), !v.days.isEmpty {
                found[id] = v.days
                hours["\(id)|\(Int(spot.radius))"] = v.times
            }
            guard !Task.isCancelled else { return }
        }
        guard !found.isEmpty else { return }
        let all = await work(found)
        guard !Task.isCancelled else { return }
        sums = all
    }

    /// Verilen ad, ilçe, yurt dışında ülke. Çevrimdışıdır.
    private func title() async -> String {
        let data = AppData.shared, spot = spot
        if let p = data.place(at: spot.lat, spot.lon) { return p.name }
        if let n = data.districts?.nearestName(lat: spot.lat, lon: spot.lon) { return n }
        Regions.shared.load()
        guard let c = Regions.shared.countries else { return "Seçilen Yer" }
        return await Task.detached { c.name(lat: spot.lat, lon: spot.lon).map(Regions.country) }.value ?? "Seçilen Yer"
    }
}
