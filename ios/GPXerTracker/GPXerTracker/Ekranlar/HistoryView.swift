import SwiftUI
import TrackerCore

/// Telefonun günleri ve bilgisayardan gelen kayıtlar: hepsi tek haritada ve
/// aylara göre listede. Arama da burada.
struct HistoryView: View {
    /// Haritadaki bir gün ya da kayıt.
    fileprivate struct Item: Identifiable, Sendable {
        let id: String
        let year: Int?
        /// "2026-12"
        let month: String?
        let start: Double
        let phone: Bool
        let meters: Double
        let lines: [[Double]]
        let day: DaySummary?
        let record: ArchiveRecord?
    }

    @Bindable private var nav = Nav.shared
    private var query: String { nav.query }
    private var source: Nav.Source { nav.source }
    private var year: Int { nav.year }
    @State private var list = Listed()
    @State private var shown = Shown()
    @State private var picking = false
    @State private var pickingMain = false
    @Environment(\.scenePhase) private var phase
    private var history: History { .shared }
    private var archive: Archive { .shared }
    private var transfer: Transfer { .shared }

    private func pick(main: Bool) { pickingMain = main; picking = true }

    /// Telefonun günleri ve bilgisayarın kayıtları, ne zamanki oldukları.
    private struct Listed: Sendable {
        var key = ""
        var items: [Item] = []
        /// Bilgisayar kayıtları telefonda yürüdükçe yeniden hazırlanmaz.
        var records: [Item] = []
        var archive = -1
        /// Bugünden öncesi değişmedikçe aynı kalır: haritanın izleri buna göre yenilenir.
        var past = ""
        var today = ""
    }

    /// Liste her çizimde yeniden kurulmaz: binlerce kayıt olabilir.
    private var itemsKey: String { "\(archive.edition)|\(history.edition)" }

    /// Binlerce kayıt olabilir: arka planda hazırlanır. Sekmeye her gelişte
    /// çağrılır; değişen bir şey yoksa eldeki kalır.
    private func collect() async {
        let key = itemsKey, old = list
        guard key != old.key else { return }
        let days = history.days, lines = history.lines, records = archive.records, edition = archive.edition, today = LogStore.dayName(Date())
        let past = "\(edition)|\(history.past)|\(today)"
        let new = await Task.detached(priority: .userInitiated) { () -> Listed in
            let cal = Calendar.current
            let kept: [Item] = old.archive == edition ? old.records : records.map { r in
                Item(id: r.id, year: r.start.map { cal.component(.year, from: Date(timeIntervalSince1970: $0)) }, month: r.start.map { String(LogStore.dayName(Date(timeIntervalSince1970: $0)).prefix(7)) }, start: r.start ?? 0,
                     // Eski telefonun ya da silinip kurulan uygulamanın günleri de telefonundur.
                     phone: ArchiveRecord.phoneDay(r.id) != nil, meters: r.distance, lines: r.lines, day: nil, record: r)
            }
            // Uçuş sayılmaz: Bugün'deki mesafeyle aynı olsun.
            let all: [Item] = days.map { d in
                Item(id: d.day, year: Int(d.day.prefix(4)), month: String(d.day.prefix(7)), start: LogStore.date(d.day)?.timeIntervalSince1970 ?? 0, phone: true, meters: PeriodStats([d]).ground, lines: lines[d.day] ?? [], day: d, record: nil)
            } + kept
            return Listed(key: key, items: all.sorted { ($0.start, $0.id) > ($1.start, $1.id) }, records: kept, archive: edition, past: past, today: today)
        }.value
        if !Task.isCancelled { list = new }
    }

    private struct Month: Sendable { let id: String; let title: String; var items: [Item] = []; var meters = 0.0 }

    /// Süzülmüş liste ve haritanın çizgileri. Arka planda hazırlanır: binlerce
    /// kaydı her çizimde süzüp aylara bölmek listeyi ve haritayı kasardı.
    private struct Shown: Sendable {
        var key = ""
        /// Bugün dışındaki izler değişince değişir.
        var past = ""
        /// Yıl ve kaynak: değişince harita yeniden ortalanır.
        var choice = ""
        var months: [Month] = []
        var count = 0
        var phone: [[Double]] = []
        var computer: [[Double]] = []
        /// Bugünün izi ayrıdır: yürüdükçe yalnızca o yenilenir.
        var today: [[Double]] = []
        var years: [Int] = []
        var hasComputer = false
    }

    private var shownKey: String { "\(list.key)|\(year)|\(source.rawValue)" }

    private func arrange() async {
        let list = list, year = year, source = source, key = shownKey
        guard !list.key.isEmpty, key != shown.key else { return }
        let s = await Task.detached(priority: .userInitiated) { () -> Shown in
            let choice = "\(year)-\(source.rawValue)"
            var s = Shown(key: key, past: "\(list.past)|\(choice)", choice: choice)
            for i in list.items {
                if !i.phone { s.hasComputer = true }
                guard year == 0 || i.year == year, source == .all || i.phone == (source == .phone) else { continue }
                let id = i.month ?? ""
                if s.months.last?.id != id { s.months.append(Month(id: id, title: LogStore.date(id + "-01")?.formatted(.dateTime.month(.wide).year()) ?? "Tarihsiz")) }
                s.months[s.months.count - 1].items.append(i)
                s.months[s.months.count - 1].meters += i.meters
                s.count += 1
                if i.day?.day == list.today { s.today = i.lines } else if i.phone { s.phone += i.lines } else { s.computer += i.lines }
            }
            s.years = Set(list.items.compactMap(\.year)).sorted(by: >)
            return s
        }.value
        if !Task.isCancelled { shown = s }
    }

    private var searching: Bool { !query.trimmingCharacters(in: .whitespaces).isEmpty }
    private var filtered: Bool { year != 0 || source != .all }
    /// Hem telefonun hem bilgisayarın kaydı var.
    private var mixed: Bool { source != .all || shown.hasComputer }

    var body: some View {
        NavigationStack(path: $nav.history) {
            List {
                if searching { SearchResults(query: query) } else {
                    Section { NavigationLink(value: Route.journeys) { ItemRow(icon: "suitcase.fill", color: .orange, title: "Geziler", value: AppData.shared.journeys.isEmpty ? nil : "\(AppData.shared.journeys.count)") } } footer: { ArchiveStatus() }
                    // Bağlanmış ama iz gelmiyorsa üstte; hiç bağlanmamışsa öneri olarak sonda.
                    if source != .phone, !archive.hidden, archive.folderName != nil { computer }
                    ForEach(shown.months, id: \.id) { m in
                        Section {
                            // Öğe başına tek görünüm: `if` burada olsaydı SwiftUI binlerce satırı birden kurardı.
                            ForEach(m.items) { HistoryRow(item: $0) }
                        } header: { SectionHead(title: m.title, detail: Fmt.distance(m.meters), all: m.id.isEmpty ? nil : .month(m.id), allTitle: "Ayrıntılar") }
                    }
                    if shown.count == 0, shown.key == shownKey, archive.progress == nil, !history.loading {
                        ContentUnavailableView(filtered ? "Bu seçimde kayıt yok" : "Henüz kayıt yok", systemImage: "clock", description: Text(filtered ? "Süzgeci değiştirin." : "Bugün sekmesinden konum kaydını açın.")).bareRow()
                    }
                    if archive.hidden {
                        Section { Button("Bilgisayardaki Kayıtları Göster") { archive.hidden = false } } footer: { Text("Bilgisayardan gelen kayıtlar bütün ekranlarda gizli.") }
                    } else if source != .phone, archive.folderName == nil { computer }
                }
            }
            .screenList()
            .navigationTitle("Geçmiş")
            .toolbarTitleDisplayMode(.inlineLarge)
            .searchable(text: $nav.query, prompt: "Yer, ilçe ya da not")
            .navigationDestination(for: Route.self) { $0.screen }
            .stage(scene)
            .toolbar {
                ToolbarItemGroup(placement: .topBarTrailing) {
                    Button("Takvim", systemImage: "calendar") { calendar(nav.pickMode) }
                    filter
                }
            }
            .fileImporter(isPresented: $picking, allowedContentTypes: [.folder]) {
                if case .success(let u) = $0 { if pickingMain { transfer.choose(u) } else { archive.choose(u) } }
            }
            .refreshable { await archive.reload() }
            .task(id: itemsKey) { await collect() }
            .task(id: shownKey) { await arrange() }
            // Sekmeye her gelişte ve uygulamaya dönüşte bakılır.
            .task(id: phase) { if phase == .active { archive.refreshIfOld() } }
        }
    }

    private func calendar(_ mode: PickMode) {
        nav.pickMode = mode
        nav.calendarDay = LogStore.dayName(Date())
        nav.history.append(.calendar)
    }

    private var filter: some View {
        Menu("Süz", systemImage: filtered ? "line.3.horizontal.decrease.circle.fill" : "line.3.horizontal.decrease") {
            if mixed {
                Picker("Kaynak", selection: $nav.source) { ForEach(Nav.Source.allCases, id: \.self) { Text($0.rawValue).tag($0) } }.pickerStyle(.inline)
            }
            Section {
                Button("Hafta ya da Ay Seç", systemImage: "calendar") { calendar(nav.pickMode == .month ? .month : .week) }
                Button("Birkaç Gün Seç", systemImage: "checkmark.circle") { calendar(.many) }
                Button("Fotoğraflardan", systemImage: "photo") { nav.history.append(.photos) }
            }
            Picker("Yıl", selection: $nav.year) {
                Text("Bütün Yıllar").tag(0)
                ForEach(shown.years, id: \.self) { Text(String($0)).tag($0) }
            }
            .pickerStyle(.menu)
            if archive.folderName != nil || archive.showing {
                Section("Bilgisayardaki Kayıtlar") {
                    Toggle("Göster", systemImage: "desktopcomputer", isOn: .init(get: { !archive.hidden }, set: { archive.hidden = !$0; if !$0 { nav.source = .all } }))
                    if !archive.hidden { Button("Yenile", systemImage: "arrow.clockwise") { archive.refresh() } }
                    if !archive.usesMain, transfer.folderName != nil { Button("GPXer Klasörünü Kullan", systemImage: "folder") { archive.useMain() } }
                    Button("Başka Klasör Seç…", systemImage: "folder.badge.gearshape") { pick(main: false) }
                }
            }
        }
    }

    private var scene: MapScene {
        let key = "gecmis-\(shown.choice)-\(shown.count)"
        var s = MapScene(key: "gecmis-\(shown.key)", fitKey: key)
        // Telefonun ve bilgisayarın izi iki ayrı renktir (`LineLook`).
        let thin = shown.computer.count + shown.phone.count + shown.today.count > 60
        if !shown.computer.isEmpty || !shown.phone.isEmpty {
            var l = MapScene.Line.tracks("gecmis-\(shown.past)", shown.phone, thin: thin)
            if !shown.computer.isEmpty { l.under = shown.computer }
            s.lines.append(l)
        }
        if !shown.today.isEmpty { s.lines.append(.tracks(s.key + "-bugun", shown.today, thin: thin)) }
        if shown.count == 0 { s.fit = .none }
        return s
    }

    /// Bilgisayarın izleri henüz gelmiyorsa ne yapılacağı.
    @ViewBuilder private var computer: some View {
        if archive.folderName == nil {
            Section {
                Text("Bilgisayardaki GPXer izlerinizi de burada görebilirsiniz.").font(.subheadline)
                if transfer.folderName == nil { Button("GPXer Klasörünü Seç…") { pick(main: true) } } else { Button("İzleri Göster") { archive.useMain() } }
                Button("Başka Klasör Seç…") { pick(main: false) }
            } header: { Text("Bilgisayardaki İzler") } footer: {
                Text("Bilgisayarda Ayarlar → GPXer klasörü'nde aynı klasörü seçin ve “İzlerimi telefonda ve diğer bilgisayarlarda göster”i açın.")
            }
        } else if archive.empty, archive.progress == nil, let m = archive.missing {
            Section {
                switch m {
                case .desktop:
                    Text("Bilgisayardaki GPXer bu klasörü henüz kullanmıyor.").font(.subheadline)
                    Text("1. Ayarlar → GPXer klasörü'nü açın.\n2. “\(archive.folderName ?? "GPXer")” klasörünü seçin.\n3. “İzlerimi telefonda ve diğer bilgisayarlarda göster”i açın.").font(.subheadline)
                case .tracks:
                    Text("Bilgisayar bu klasöre bağlı ama izlerini kopyalamıyor. Orada Ayarlar → GPXer klasörü'nde “İzlerimi telefonda ve diğer bilgisayarlarda göster”i açın.").font(.subheadline)
                }
            } header: { Text("Bilgisayardaki İzler") } footer: { Text("Sonra listeyi aşağı çekin. iCloud'un dosyaları taşıması birkaç dakika sürebilir.") }
        }
    }
}

/// Okuma ilerlemesi ayrı görünümdedir: saniyede iki kez değişince yalnızca bu yazı yenilenir.
private struct ArchiveStatus: View {
    private var archive: Archive { .shared }

    var body: some View {
        if let p = archive.progress {
            Text(p.total > 0 ? "Bilgisayardaki kayıtlar okunuyor: \(p.done) / \(p.total)" : "Bilgisayardaki kayıtlara bakılıyor…").monospacedDigit()
        } else if let e = archive.error {
            Text(e)
        } else if archive.skipped > 0 {
            Text("Bilgisayardan gelen \(archive.skipped) dosya okunamadı.")
        }
    }
}

/// Satırların küçük iz resimleri: yalnızca ekrana gelen satır için hazırlanır,
/// son görülenler saklanır.
@MainActor enum Thumbs {
    private final class Box { let path: Path?; init(_ p: Path?) { path = p } }
    private static let kept: NSCache<NSString, Box> = { let c = NSCache<NSString, Box>(); c.countLimit = 200; return c }()

    static func of(_ id: String, _ lines: [[Double]]) -> Path? {
        let last = lines.last?.suffix(2).map { "\($0)" }.joined(separator: ",") ?? ""
        let key = NSString(string: "\(id)|\(lines.reduce(0) { $0 + $1.count })|\(last)")
        if let b = kept.object(forKey: key) { return b.path }
        let p = MapArt.thumb(lines)
        kept.setObject(Box(p), forKey: key)
        return p
    }
}

private struct HistoryRow: View {
    let item: HistoryView.Item

    var body: some View {
        NavigationLink(value: item.record.map { Route.record($0.id) } ?? .day(item.id)) {
            let thumb = Thumbs.of(item.id, item.lines)
            if let r = item.record { RecordRow(record: r, thumb: thumb, slot: true) } else { DayRow(day: item.id, summary: item.day, thumb: thumb, slot: true) }
        }
    }
}

struct RecordRow: View {
    let record: ArchiveRecord
    /// Çok günlük kaydın yalnızca bu günü.
    var day: String?
    var thumb: Path?
    var slot = false

    var body: some View {
        let date = record.start.map { Fmt.day(Date(timeIntervalSince1970: $0)) }, n = record.days?.count ?? 1
        let phone = ArchiveRecord.phoneDay(record.id) != nil, one = n > 1 ? day.flatMap { record.days?[$0] } : nil
        ItemRow(icon: "point.topleft.down.to.point.bottomright.curvepath.fill", color: phone ? .blue : .indigo, title: one != nil ? day.flatMap(LogStore.date).map(Fmt.day) ?? record.name : date ?? record.name,
                subtitle: (n > 1 ? "\(n) gün · " : "") + (date == nil ? "Tarihsiz" : RouteName.title(record)), value: Fmt.distance(one ?? record.total), thumb: thumb, slot: slot, mark: HealthRoute.isHealth(record.id) ? "heart.fill" : phone ? "iphone" : "desktopcomputer")
    }
}

struct RecordView: View {
    @Environment(Recorder.self) private var recorder
    let id: String
    @State private var detail: TrackDetail?
    @State private var loaded = false

    /// Parçalar arasındaki boşluk düz geçilir.
    private func line(_ record: ArchiveRecord) -> [(lat: Double, lon: Double)] {
        var out: [(lat: Double, lon: Double)] = []
        for l in record.lines { for i in stride(from: 0, to: l.count - 1, by: 2) { out.append((l[i], l[i + 1])) } }
        return out
    }

    var body: some View {
        if let r = Archive.shared.records.first(where: { $0.id == id }) { page(r) } else {
            ContentUnavailableView("Kayıt bulunamadı", systemImage: "mappin.slash", description: Text("Silinmiş ya da taşınmış olabilir."))
        }
    }

    private func page(_ record: ArchiveRecord) -> some View {
        let name = RouteName.title(record)
        return List {
            Section {
                DayCard(title: record.start.map { Date(timeIntervalSince1970: $0).formatted(.dateTime.day().month(.wide).year()) } ?? "Tarihsiz", distance: Fmt.distance(record.total), facts: facts(record)).bareRow()
            }
            details(record)
            Section {
                LabeledContent("Kaynak", value: HealthRoute.isHealth(record.id) ? "Sağlık" : ArchiveRecord.phoneDay(record.id) == nil ? "Bilgisayar" : "iPhone")
                // Bilgisayarda aynı kaydı bulmak için.
                if name != record.name { LabeledContent("Dosya", value: record.name).lineLimit(1).truncationMode(.middle) }
            }
            Section {
                Button("Bu Rotayı İzle") { recorder.startGuide(name: name, line: line(record)) }
            } footer: { Text("Haritada rotayı gösterir, uzaklaşınca uyarır.") }
            if !record.districts.isEmpty {
                Section("Geçtiği İlçeler") { ForEach(record.districts, id: \.self) { Text($0) } }
            }
        }
        .screenList()
        .screenTitle(name)
        .task(id: "\(id)|\(record.distance)|\(record.end ?? 0)") {
            detail = await Archive.shared.detail(id)
            loaded = true
        }
        .stage(MapScene(key: "kayit-\(detail?.lines != nil)-" + id, lines: [.init(id: "kayit-\(detail?.lines != nil)-" + id, parts: detail?.lines ?? record.lines)], pins: ends(record), fitKey: "kayit-" + id))
    }

    @ViewBuilder private func details(_ r: ArchiveRecord) -> some View {
        if let d = detail {
            Section("Ayrıntılar") { FactGrid(facts: facts(r, d.total)) }
            if d.days.count > 1 {
                Section("Gün Gün") {
                    ForEach(d.days.keys.sorted().filter { !$0.isEmpty }, id: \.self) { k in
                        let m = d.days[k]!
                        NavigationLink(value: Route.part([r.id], k)) { ItemRow(icon: "calendar", color: .indigo, title: LogStore.date(k).map(Fmt.day) ?? k, subtitle: m.averageSpeed.map { "Ort. \(Fmt.speedNumber($0)), en çok \(Fmt.speed(m.maxSpeed ?? $0))" }, value: Fmt.distance(r.days?[k] ?? m.meters)) }
                    }
                }
            }
            ProfileSections(profile: d.profile)
        } else {
            Section("Ayrıntılar") {
                if loaded { Text("Hız ve rakım için kaydın dosyası gerekir; GPXer klasörüne şu an ulaşılamıyor.").font(.subheadline).foregroundStyle(.secondary) } else { ProgressView().frame(maxWidth: .infinity) }
            }
        }
    }

    private func facts(_ r: ArchiveRecord, _ m: TrackMetrics) -> [Fact] {
        let long = (r.days?.count ?? 1) > 1
        var f = m.facts(long ? Fmt.short : Fmt.clock)
        if let p = m.paused, p >= 60, !long { f.append(Fact(label: "Duraklama", value: Fmt.duration(p))) }
        if let a = r.start { f.append(Fact(label: "Başlangıç", value: Fmt.clock(a), note: long ? Fmt.short(a) : nil)) }
        if let b = r.end { f.append(Fact(label: "Bitiş", value: Fmt.clock(b), note: long ? Fmt.short(b) : nil)) }
        f.append(Fact(label: "Nokta Sayısı", value: m.points.formatted()))
        return f
    }

    private func facts(_ r: ArchiveRecord) -> [(label: String, value: String)] {
        var out: [(label: String, value: String)] = []
        if let a = r.start, let b = r.end { out.append(r.days.map { $0.count > 1 } == true ? ("Gün", r.days!.count.formatted()) : ("Süre", Fmt.duration(b - a))) }
        if let a = r.air { out.append(("Uçuş", Fmt.distance(a))) }
        if !r.districts.isEmpty { out.append(("İlçe", r.districts.count.formatted())) }
        return out
    }

    private func ends(_ r: ArchiveRecord) -> [MapScene.Pin] {
        guard let a = r.lines.first, let b = r.lines.last, a.count >= 2, b.count >= 2 else { return [] }
        return [.init(id: "bas", lat: a[0], lon: a[1]), .init(id: "son", lat: b[b.count - 2], lon: b[b.count - 1])]
    }
}

/// Bilgisayar kayıtlarının tek günü. Çoğu zaman bir kayıttır; sabahı ve akşamı
/// ayrı dosyalarda olan günde birkaç.
struct RecordDayView: View {
    let ids: [String]
    let day: String
    @State private var parts: [DayPart] = []
    @State private var loaded = false

    private var records: [ArchiveRecord] { (Archive.shared.byDay[day] ?? []).filter { ids.contains($0.id) } }

    var body: some View {
        let records = records, whole = parts.isEmpty && loaded, key = "kayit-gun-\(whole)-" + day + "-" + ids.joined(separator: "|")
        // Dosyaya ulaşılamıyorsa harita boş kalmasın: kaydın tamamı çizilir.
        let lines = whole ? records.flatMap(\.lines) : parts.flatMap(\.lines)
        List {
            Section {
                DayCard(title: LogStore.date(day)?.formatted(.dateTime.day().month(.wide).year()) ?? day, distance: Fmt.distance(records.reduce(0) { $0 + ($1.daily(day)[day] ?? 0) }), facts: []).bareRow()
            }
            if !parts.isEmpty {
                Section("Ayrıntılar") { FactGrid(facts: parts.reduce(into: TrackMetrics()) { $0 += $1.detail.total }.facts(Fmt.clock)) }
                ForEach(parts.indices, id: \.self) { ProfileSections(profile: parts[$0].detail.profile) }
            } else {
                Section("Ayrıntılar") {
                    if loaded { Text("Bu günün izi için kaydın dosyası gerekir; GPXer klasörüne şu an ulaşılamıyor.").font(.subheadline).foregroundStyle(.secondary) } else { ProgressView().frame(maxWidth: .infinity) }
                }
            }
            Section("Kaydın Tamamı") { ForEach(records) { r in NavigationLink(value: Route.record(r.id)) { RecordRow(record: r) } } }
        }
        .screenList()
        .screenTitle(LogStore.date(day).map(Fmt.day) ?? day)
        .task(id: day + ids.joined(separator: "|")) {
            var out: [DayPart] = []
            for id in ids { if let p = await Archive.shared.part(id, days: [day]) { out.append(p) } }
            guard !Task.isCancelled else { return }
            parts = out
            loaded = true
        }
        .stage(scene(key, lines))
    }

    private func scene(_ key: String, _ lines: [[Double]]) -> MapScene {
        guard let a = lines.first, let b = lines.last, a.count >= 2, b.count >= 2 else {
            var s = MapScene(key: key + "-bos", fitKey: key + "-bos")
            s.fit = .none
            return s
        }
        return MapScene(key: key, lines: [.init(id: key, parts: lines)], pins: [.init(id: "bas", lat: a[0], lon: a[1]), .init(id: "son", lat: b[b.count - 2], lon: b[b.count - 1])], fitKey: key)
    }
}

/// Bütün ilçeler, il il: gidilenler ve gidilmeyenler.
struct DistrictsView: View {
    let seen: Set<String>
    private var data: AppData { .shared }

    private struct Province { let name: String; let seen: [String]; let missing: [String] }

    /// Çok gezilen il önce, sonra ada göre.
    private var provinces: [Province] {
        var groups: [String: [String]] = [:]
        for d in data.districts?.all ?? [] {
            let il = d.key.components(separatedBy: ", ").last ?? ""
            groups[il, default: []].append(d.key)
        }
        var out: [Province] = []
        for (il, keys) in groups {
            let sorted = keys.sorted { $0.localizedStandardCompare($1) == .orderedAscending }
            out.append(Province(name: il, seen: sorted.filter { seen.contains($0) }, missing: sorted.filter { !seen.contains($0) }))
        }
        return out.sorted { a, b in
            if a.seen.count != b.seen.count { return a.seen.count > b.seen.count }
            return a.name.localizedStandardCompare(b.name) == .orderedAscending
        }
    }

    var body: some View {
        List {
            ForEach(provinces, id: \.name) { p in
                DisclosureGroup {
                    ForEach(p.seen, id: \.self) { Label(short($0), systemImage: "checkmark") }
                    ForEach(p.missing, id: \.self) { Text(short($0)).foregroundStyle(.secondary) }
                } label: { LabeledContent(p.name, value: "\(p.seen.count) / \(p.seen.count + p.missing.count)") }
            }
        }
        .screenList()
        .navigationTitle("Bütün İlçeler")
        .navigationBarTitleDisplayMode(.inline)
    }

    private func short(_ k: String) -> String { String(k.split(separator: ",")[0]) }
}
