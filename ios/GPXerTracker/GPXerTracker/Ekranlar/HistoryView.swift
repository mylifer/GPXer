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
        /// İzin küçük resmi.
        let thumb: Path?
    }

    @Bindable private var nav = Nav.shared
    private var query: String { nav.query }
    private var source: Nav.Source { nav.source }
    private var year: Int { nav.year }
    @State private var items: [Item] = []
    @State private var shown = Shown()
    /// `items` her hazırlandığında artar.
    @State private var edition = 0
    @State private var picking = false
    @State private var pickingMain = false
    @Environment(\.scenePhase) private var phase
    private var history: History { .shared }
    private var archive: Archive { .shared }
    private var transfer: Transfer { .shared }

    private func pick(main: Bool) { pickingMain = main; picking = true }

    /// Liste her çizimde yeniden kurulmaz: binlerce kayıt olabilir.
    private var itemsKey: String { "\(archive.edition)|\(history.days.count)|\(history.days.first?.meters ?? 0)|\(history.lines.count)" }

    /// Binlerce kayıt olabilir: arka planda hazırlanır.
    private func collect() async {
        let days = history.days, lines = history.lines, records = archive.records
        let list = await Task.detached(priority: .userInitiated) { () -> [Item] in
            let cal = Calendar.current
            // Uçuş sayılmaz: Bugün'deki mesafeyle aynı olsun.
            return (days.map { d in
                let l = lines[d.day] ?? []
                return Item(id: d.day, year: Int(d.day.prefix(4)), month: String(d.day.prefix(7)), start: LogStore.date(d.day)?.timeIntervalSince1970 ?? 0, phone: true, meters: PeriodStats([d]).ground, lines: l, day: d, record: nil, thumb: MapArt.thumb(l))
            } + records.map { r in
                Item(id: r.id, year: r.start.map { cal.component(.year, from: Date(timeIntervalSince1970: $0)) }, month: r.start.map { String(LogStore.dayName(Date(timeIntervalSince1970: $0)).prefix(7)) }, start: r.start ?? 0,
                     // Eski telefonun ya da silinip kurulan uygulamanın günleri de telefonundur.
                     phone: ArchiveRecord.phoneDay(r.id) != nil, meters: r.distance, lines: r.lines, day: nil, record: r, thumb: MapArt.thumb(r.lines))
            }).sorted { ($0.start, $0.id) > ($1.start, $1.id) }
        }.value
        if !Task.isCancelled { items = list; edition += 1 }
    }

    private struct Month: Sendable { let id: String; let title: String; var items: [Item] = []; var meters = 0.0 }

    /// Süzülmüş liste ve haritanın çizgileri. Arka planda hazırlanır: binlerce
    /// kaydı her çizimde süzüp aylara bölmek listeyi ve haritayı kasardı.
    private struct Shown: Sendable {
        var key = ""
        var months: [Month] = []
        var count = 0
        var phone: [[Double]] = []
        var computer: [[Double]] = []
        var years: [Int] = []
        var hasComputer = false
    }

    private var shownKey: String { "\(edition)|\(year)|\(source.rawValue)" }

    private func arrange() async {
        let items = items, year = year, source = source, key = shownKey
        guard edition > 0 else { return }
        let s = await Task.detached(priority: .userInitiated) { () -> Shown in
            var s = Shown(key: key)
            for i in items {
                if !i.phone { s.hasComputer = true }
                guard year == 0 || i.year == year, source == .all || i.phone == (source == .phone) else { continue }
                let id = i.month ?? ""
                if s.months.last?.id != id { s.months.append(Month(id: id, title: LogStore.date(id + "-01")?.formatted(.dateTime.month(.wide).year()) ?? "Tarihsiz")) }
                s.months[s.months.count - 1].items.append(i)
                s.months[s.months.count - 1].meters += i.meters
                s.count += 1
                if i.phone { s.phone += i.lines } else { s.computer += i.lines }
            }
            s.years = Set(items.compactMap(\.year)).sorted(by: >)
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
                    if mixed { Section { Segments(title: "Kaynak", selection: $nav.source, options: Nav.Source.allCases.map { ($0, $0.rawValue) }).bareRow() } }
                    Section { NavigationLink(value: Route.journeys) { ItemRow(icon: "suitcase.fill", color: .orange, title: "Geziler", value: AppData.shared.journeys.isEmpty ? nil : "\(AppData.shared.journeys.count)") } } footer: { ArchiveStatus() }
                    Section { NavigationLink(value: Route.photos) { ItemRow(icon: "photo.fill", color: .pink, title: "Fotoğraflardan", subtitle: "Kaydı olmayan günler") } }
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
                    Button("Takvim", systemImage: "calendar") { nav.calendarDay = LogStore.dayName(Date()); nav.history.append(.calendar) }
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

    private var filter: some View {
        Menu("Süz", systemImage: year != 0 ? "line.3.horizontal.decrease.circle.fill" : "line.3.horizontal.decrease") {
            Picker("Yıl", selection: $nav.year) {
                Text("Bütün Yıllar").tag(0)
                ForEach(shown.years, id: \.self) { Text(String($0)).tag($0) }
            }
            .pickerStyle(.menu)
            if archive.folderName != nil {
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
        let key = "gecmis-\(shown.key.split(separator: "|").dropFirst().joined(separator: "-"))-\(shown.count)"
        var s = MapScene(key: "gecmis-\(shown.key)", fitKey: key)
        // Satırlardaki gibi: telefonun izi mavi, bilgisayarınki mor.
        let thin = shown.computer.count + shown.phone.count > 60
        if !shown.computer.isEmpty { s.lines.append(.tracks(s.key + "-b", shown.computer, color: .systemIndigo, thin: thin)) }
        if !shown.phone.isEmpty { s.lines.append(.tracks(s.key + "-t", shown.phone, thin: thin)) }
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
        } else if archive.records.isEmpty, archive.progress == nil, let m = archive.missing {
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

private struct HistoryRow: View {
    let item: HistoryView.Item

    var body: some View {
        NavigationLink(value: item.record.map { Route.record($0.id) } ?? .day(item.id)) {
            if let r = item.record { RecordRow(record: r, thumb: item.thumb, slot: true) } else { DayRow(day: item.id, summary: item.day, thumb: item.thumb, slot: true) }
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
                subtitle: (n > 1 ? "\(n) gün · " : "") + (date == nil ? "Tarihsiz" : record.name), value: Fmt.distance(one ?? record.total), thumb: thumb, slot: slot, mark: phone ? "iphone" : "desktopcomputer")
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
        List {
            Section {
                DayCard(title: record.start.map { Date(timeIntervalSince1970: $0).formatted(.dateTime.day().month(.wide).year()) } ?? "Tarihsiz", distance: Fmt.distance(record.total), facts: facts(record)).bareRow()
            }
            details(record)
            Section {
                LabeledContent("Kaynak", value: ArchiveRecord.phoneDay(record.id) == nil ? "Bilgisayar" : "iPhone")
            }
            Section {
                Button("Bu Rotayı İzle") { recorder.startGuide(name: record.name, line: line(record)) }
            } footer: { Text("Haritada rotayı gösterir, uzaklaşınca uyarır.") }
            if !record.districts.isEmpty {
                Section("Geçtiği İlçeler") { ForEach(record.districts, id: \.self) { Text($0) } }
            }
        }
        .screenList()
        .navigationTitle(record.name)
        .navigationBarTitleDisplayMode(.inline)
        .task(id: "\(id)|\(record.distance)|\(record.end ?? 0)") {
            detail = await Archive.shared.detail(id)
            loaded = true
        }
        .stage(MapScene(key: "kayit-" + id, lines: [.init(id: "kayit-" + id, parts: record.lines, color: .systemBlue)], pins: ends(record), fitKey: "kayit-" + id))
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
        let records = records, key = "kayit-gun-" + day + "-" + ids.joined(separator: "|"), lines = parts.flatMap(\.lines)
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
        .navigationTitle(LogStore.date(day).map(Fmt.day) ?? day)
        .navigationBarTitleDisplayMode(.inline)
        .task(id: key) {
            var out: [DayPart] = []
            for id in ids { if let p = await Archive.shared.part(id, day: day) { out.append(p) } }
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
        return MapScene(key: key, lines: [.init(id: key, parts: lines, color: .systemBlue)], pins: [.init(id: "bas", lat: a[0], lon: a[1]), .init(id: "son", lat: b[b.count - 2], lon: b[b.count - 1])], fitKey: key)
    }
}

struct DistrictsView: View {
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
        let seen = data.seen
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
        .navigationTitle("Gezilen İlçeler")
        .navigationBarTitleDisplayMode(.inline)
    }

    private func short(_ k: String) -> String { String(k.split(separator: ",")[0]) }
}
