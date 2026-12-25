import SwiftUI
import TrackerCore

/// Telefonun günleri ve bilgisayardan gelen kayıtlar: hepsi tek haritada ve
/// aylara göre listede. Arama da burada.
struct HistoryView: View {
    /// Haritadaki bir gün ya da kayıt.
    private struct Item: Identifiable, Sendable {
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

    private struct Month { let id: String; let title: String; var items: [Item] = []; var meters = 0.0 }

    private func grouped(_ list: [Item]) -> [Month] {
        var out: [Month] = []
        for i in list {
            let id = i.month ?? ""
            if out.last?.id != id {
                let first = LogStore.date(id + "-01")
                out.append(Month(id: id, title: first?.formatted(.dateTime.month(.wide).year()) ?? "Tarihsiz"))
            }
            out[out.count - 1].items.append(i)
            out[out.count - 1].meters += i.meters
        }
        return out
    }

    private var searching: Bool { !query.trimmingCharacters(in: .whitespaces).isEmpty }
    private var filtered: Bool { year != 0 || source != .all }
    /// Hem telefonun hem bilgisayarın kaydı var.
    private var mixed: Bool { source != .all || items.contains { !$0.phone } }

    var body: some View {
        let shown = items.filter { (year == 0 || $0.year == year) && (source == .all || $0.phone == (source == .phone)) }
        NavigationStack(path: $nav.history) {
            List {
                if searching { SearchResults(query: query) } else {
                    if mixed { Section { Segments(title: "Kaynak", selection: $nav.source, options: Nav.Source.allCases.map { ($0, $0.rawValue) }).bareRow() } }
                    Section { NavigationLink(value: Route.journeys) { ItemRow(icon: "suitcase.fill", color: .orange, title: "Geziler", value: AppData.shared.journeys.isEmpty ? nil : "\(AppData.shared.journeys.count)") } } footer: { status }
                    // Bağlanmış ama iz gelmiyorsa üstte; hiç bağlanmamışsa öneri olarak sonda.
                    if source != .phone, !archive.hidden, archive.folderName != nil { computer }
                    ForEach(grouped(shown), id: \.id) { m in
                        Section {
                            ForEach(m.items) { i in
                                if let r = i.record { NavigationLink(value: Route.record(r.id)) { RecordRow(record: r, thumb: i.thumb, slot: true) } }
                                else if let d = i.day { NavigationLink(value: Route.day(d.day)) { DayRow(day: d.day, summary: d, thumb: i.thumb, slot: true) } }
                            }
                        } header: { SectionHead(title: m.title, detail: Fmt.distance(m.meters), all: m.id.isEmpty ? nil : .month(m.id), allTitle: "Ayrıntılar") }
                    }
                    if shown.isEmpty, edition > 0, archive.progress == nil, !history.loading {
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
            .stage(scene(shown))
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
            // Sekmeye her gelişte ve uygulamaya dönüşte bakılır.
            .task(id: phase) { if phase == .active { archive.refreshIfOld() } }
        }
    }

    private var filter: some View {
        Menu("Süz", systemImage: year != 0 ? "line.3.horizontal.decrease.circle.fill" : "line.3.horizontal.decrease") {
            Picker("Yıl", selection: $nav.year) {
                Text("Bütün Yıllar").tag(0)
                ForEach(Set(items.compactMap(\.year)).sorted(by: >), id: \.self) { Text(String($0)).tag($0) }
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

    private func scene(_ shown: [Item]) -> MapScene {
        let key = "gecmis-\(source.rawValue)-\(year)-\(shown.count)"
        var s = MapScene(key: "\(key)-\(edition)", fitKey: key)
        // Satırlardaki gibi: telefonun izi mavi, bilgisayarınki mor.
        let other = shown.filter { !$0.phone }.flatMap(\.lines), own = shown.filter(\.phone).flatMap(\.lines), thin = other.count + own.count > 60
        if !other.isEmpty { s.lines.append(.tracks(s.key + "-b", other, color: .systemIndigo, thin: thin)) }
        if !own.isEmpty { s.lines.append(.tracks(s.key + "-t", own, thin: thin)) }
        if shown.isEmpty { s.fit = .none }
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

    @ViewBuilder private var status: some View {
        if let p = archive.progress {
            Text(p.total > 0 ? "Bilgisayardaki kayıtlar okunuyor: \(p.done) / \(p.total)" : "Bilgisayardaki kayıtlara bakılıyor…").monospacedDigit()
        } else if let e = archive.error {
            Text(e)
        } else if archive.skipped > 0 {
            Text("Bilgisayardan gelen \(archive.skipped) dosya okunamadı.")
        }
    }
}

struct RecordRow: View {
    let record: ArchiveRecord
    var thumb: Path?
    var slot = false

    var body: some View {
        let date = record.start.map { Fmt.day(Date(timeIntervalSince1970: $0)) }, n = record.days?.count ?? 1
        let phone = ArchiveRecord.phoneDay(record.id) != nil
        ItemRow(icon: "point.topleft.down.to.point.bottomright.curvepath.fill", color: phone ? .blue : .indigo, title: date ?? record.name,
                subtitle: (n > 1 ? "\(n) gün · " : "") + (date == nil ? "Tarihsiz" : record.name), value: Fmt.distance(record.total), thumb: thumb, slot: slot, mark: phone ? "iphone" : "desktopcomputer")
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
                        ItemRow(icon: "calendar", color: .indigo, title: LogStore.date(k).map(Fmt.day) ?? k, subtitle: m.averageSpeed.map { "Ort. \(Fmt.speedNumber($0)), en çok \(Fmt.speed(m.maxSpeed ?? $0))" }, value: Fmt.distance(r.days?[k] ?? m.meters))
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
