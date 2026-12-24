import SwiftUI
import TrackerCore

/// Telefonun günleri ve bilgisayardan gelen kayıtlar: hepsi tek haritada ve
/// yıllara göre listede.
struct ArchiveView: View {
    private enum Source: String, CaseIterable { case all = "Hepsi", phone = "iPhone", desktop = "Bilgisayar" }

    /// Haritadaki bir gün ya da kayıt.
    private struct Item: Identifiable {
        let id: String
        let year: Int?
        let start: Double
        let phone: Bool
        let meters: Double
        let lines: [[Double]]
        let day: DaySummary?
        let record: ArchiveRecord?
    }

    @State private var path = Route.launch(.archive)
    @State private var source = Source.all
    /// 0: bütün yıllar.
    @State private var year = 0
    @State private var items: [Item] = []
    @State private var picking = false
    @State private var pickingMain = false
    @Environment(\.scenePhase) private var phase
    private var history: History { .shared }
    private var archive: Archive { .shared }
    private var transfer: Transfer { .shared }

    private static let hint = "Bilgisayardaki GPXer'da Ayarlar → GPXer klasörü'nde aynı klasörü seçip “İzlerimi telefonda ve diğer bilgisayarlarda göster”i açınca oradaki kayıtlar buraya gelir."

    private func pick(main: Bool) { pickingMain = main; picking = true }

    /// Liste her çizimde yeniden kurulmaz: binlerce kayıt olabilir.
    private var itemsKey: String { "\(archive.records.count)|\(archive.records.first?.id ?? "")|\(history.days.count)|\(history.lines.count)" }

    private func collect() {
        let cal = Calendar.current
        // Uçuş sayılmaz: Günlerim'deki mesafeyle aynı olsun.
        items = (history.days.map { d in
            Item(id: d.day, year: Int(d.day.prefix(4)), start: LogStore.date(d.day)?.timeIntervalSince1970 ?? 0, phone: true, meters: PeriodStats([d]).ground, lines: history.lines[d.day] ?? [], day: d, record: nil)
        } + archive.records.map { r in
            Item(id: r.id, year: r.start.map { cal.component(.year, from: Date(timeIntervalSince1970: $0)) }, start: r.start ?? 0,
                 // Eski telefonun ya da silinip kurulan uygulamanın günleri de telefonundur.
                 phone: ArchiveRecord.phoneDay(r.id) != nil, meters: r.distance, lines: r.lines, day: nil, record: r)
        }).sorted { ($0.start, $0.id) > ($1.start, $1.id) }
    }

    private struct Year { let title: String; var items: [Item] = []; var meters = 0.0 }

    private func grouped(_ list: [Item]) -> [Year] {
        var out: [Year] = []
        for i in list {
            let t = i.year.map(String.init) ?? "Tarihsiz"
            if out.last?.title != t { out.append(Year(title: t)) }
            out[out.count - 1].items.append(i)
            out[out.count - 1].meters += i.meters
        }
        return out
    }

    var body: some View {
        let shown = items.filter { (year == 0 || $0.year == year) && (source == .all || $0.phone == (source == .phone)) }
        NavigationStack(path: $path) {
            List {
                filters(shown).listRowBackground(Color.clear).listRowSeparator(.hidden).listRowInsets(.init(top: 4, leading: 0, bottom: 8, trailing: 0))
                if archive.folderName == nil { connect.panelRow() } else if source != .phone {
                    if archive.records.isEmpty, archive.progress == nil, let m = archive.missing { steps(m).padding(16).outlined().panelRow() }
                    status.panelRow()
                }
                ForEach(grouped(shown), id: \.title) { y in
                    HStack(alignment: .firstTextBaseline) {
                        Text(y.title).font(.title3.bold())
                        Spacer()
                        Text("\(y.items.count) kayıt · \(Fmt.distance(y.meters))").font(.subheadline).foregroundStyle(.secondary).monospacedDigit()
                    }
                    .panelRow(8)
                    ForEach(y.items) { i in
                        if let r = i.record { NavigationLink(value: Route.record(r.id)) { RecordRow(record: r) }.panelRow(8) }
                        else if let d = i.day { NavigationLink(value: Route.day(d.day)) { DayRow(day: d.day, summary: d) }.panelRow(8) }
                    }
                }
            }
            .panelList()
            .navigationTitle("Arşiv")
            .toolbarTitleDisplayMode(.inlineLarge)
            .navigationDestination(for: Route.self) { $0.screen }
            .stage(scene(shown))
            .toolbar {
                if archive.folderName != nil {
                    Menu("Klasör", systemImage: "folder") {
                        Button("Yenile", systemImage: "arrow.clockwise") { archive.refresh() }
                        if !archive.usesMain, transfer.folderName != nil { Button("GPXer klasörünü kullan", systemImage: "folder") { archive.useMain() } }
                        Button("Arşiv için başka klasör seç", systemImage: "folder.badge.gearshape") { pick(main: false) }
                    }
                    .tint(.primary)
                }
            }
            .fileImporter(isPresented: $picking, allowedContentTypes: [.folder]) {
                if case .success(let u) = $0 { if pickingMain { transfer.choose(u) } else { archive.choose(u) } }
            }
            .refreshable { await archive.reload() }
            .task(id: itemsKey) { collect() }
            // Sekmeye her gelişte ve uygulamaya dönüşte bakılır.
            .task(id: phase) { if phase == .active { archive.refreshIfOld() } }
        }
    }

    private func filters(_ shown: [Item]) -> some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 8) {
                Menu {
                    Picker("Yıl", selection: $year) {
                        Text("Bütün yıllar").tag(0)
                        ForEach(Set(items.compactMap(\.year)).sorted(by: >), id: \.self) { Text(String($0)).tag($0) }
                    }
                } label: {
                    HStack(spacing: 5) { Text(year == 0 ? "Bütün yıllar" : String(year)); Image(systemName: "chevron.down").font(.caption.bold()) }
                        .font(.subheadline.weight(.semibold)).padding(.horizontal, 15).padding(.vertical, 9).background(Color.primary.opacity(0.09), in: .capsule)
                }
                .tint(.primary)
                ForEach(Source.allCases, id: \.self) { s in Pill(title: s.rawValue, on: source == s) { source = s } }
            }
            .padding(.horizontal, 20)
        }
    }

    private func scene(_ shown: [Item]) -> MapScene {
        let key = "arsiv-\(source.rawValue)-\(year)-\(shown.count)-\(history.lines.count)"
        var s = MapScene(key: key, fitKey: key, wide: true)
        let phone = shown.filter(\.phone).flatMap(\.lines), rest = shown.filter { !$0.phone }.flatMap(\.lines), many = phone.count + rest.count > 60
        s.lines = [
            .init(id: key + "a", parts: rest, color: UIColor(red: 0.35, green: 0.62, blue: 1, alpha: 1), width: many ? 3 : 5, alpha: many ? 0.8 : 1, edge: !many),
            .init(id: key + "t", parts: phone, color: .systemOrange, width: many ? 3.5 : 5, alpha: 0.95, edge: !many),
        ]
        if shown.isEmpty { s.fit = .none }
        return s
    }

    /// Bilgisayarın izleri henüz bağlanmamış.
    private var connect: some View {
        VStack(alignment: .leading, spacing: 12) {
            Label("Bilgisayardaki izlerinizi de görün", systemImage: "desktopcomputer").font(.headline)
            Text(Self.hint + " İzler bir kez okunur, sonra internet gerekmez.").font(.subheadline).foregroundStyle(.secondary)
            if transfer.folderName == nil {
                Button("GPXer klasörü seç", systemImage: "folder.badge.plus") { pick(main: true) }.labelStyle(.titleOnly).buttonStyle(.borderedProminent)
            } else {
                Button("GPXer klasöründeki izleri göster", systemImage: "folder") { archive.useMain() }.labelStyle(.titleOnly).buttonStyle(.borderedProminent)
            }
            Button("Arşiv için başka klasör seç", systemImage: "folder.badge.gearshape") { pick(main: false) }.buttonStyle(.bordered)
        }
        .padding(16)
        .outlined()
    }

    /// Bilgisayarın izleri neden gelmiyor, ne yapmalı.
    @ViewBuilder private func steps(_ m: SharedFolderStep) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            Label("Bilgisayardan henüz iz gelmedi", systemImage: "desktopcomputer").font(.headline)
            switch m {
            case .desktop:
                Text("Bilgisayardaki GPXer bu klasörü henüz kullanmıyor. Orada:")
                Text("1. Ayarlar → GPXer klasörü'nü açın.\n2. “\(archive.folderName ?? "GPXer")” klasörünü seçin.\n3. “İzlerimi telefonda ve diğer bilgisayarlarda göster”i açın.")
            case .tracks:
                Text("Bilgisayar bu klasöre bağlı ama izlerini buraya kopyalamıyor. Orada Ayarlar → GPXer klasörü'nde “İzlerimi telefonda ve diğer bilgisayarlarda göster”i açın (eski sürümde adı “Diğer bilgisayarlarla eşitle”).")
            }
            Text("Sonra bu listeyi aşağı çekin. iCloud'un dosyaları taşıması birkaç dakika sürebilir.").foregroundStyle(.secondary)
        }
        .font(.subheadline)
        .padding(.vertical, 4)
    }

    @ViewBuilder private var status: some View {
        if let p = archive.progress {
            HStack { ProgressView(); Text(p.total > 0 ? "Okunuyor: \(p.done) / \(p.total)" : "Klasöre bakılıyor…") }
        } else if let e = archive.error {
            Text(e).foregroundStyle(.orange)
        } else {
            if archive.records.isEmpty, archive.usesMain, archive.missing == nil { Text("GPXer klasöründe bilgisayardan gelen kayıt yok. " + Self.hint) }
            Text("\(archive.records.count) kayıt · \(archive.folderName ?? "")" + (archive.skipped > 0 ? " · \(archive.skipped) dosya okunamadı" : ""))
                .font(.footnote).foregroundStyle(.secondary)
        }
    }
}

struct RecordRow: View {
    let record: ArchiveRecord
    var body: some View {
        HStack(spacing: 13) {
            RoundIcon(name: "point.topleft.down.to.point.bottomright.curvepath.fill", color: Color(red: 0.25, green: 0.52, blue: 0.95))
            VStack(alignment: .leading, spacing: 2) {
                if let s = record.start { Overline(Date(timeIntervalSince1970: s).formatted(.dateTime.weekday(.abbreviated).day().month(.abbreviated).year().hour().minute())) }
                Text(record.name).font(.body.weight(.semibold)).lineLimit(1)
            }
            Spacer(minLength: 4)
            Text(Fmt.distance(record.distance)).font(.body.weight(.semibold)).monospacedDigit()
        }
        .contentShape(.rect)
    }
}

struct RecordView: View {
    @Environment(Recorder.self) private var recorder
    let id: String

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
            VStack(alignment: .leading, spacing: 3) {
                if let a = record.start { Overline(Date(timeIntervalSince1970: a).formatted(.dateTime.weekday(.wide).day().month(.wide).year())) }
                Text(record.name).font(.title.bold()).lineLimit(3).minimumScaleFactor(0.7)
            }
            .panelRow(4)
            Grid(horizontalSpacing: 10, verticalSpacing: 10) {
                GridRow {
                    FactCard(title: "Yol", value: Fmt.distance(record.distance), icon: "road.lanes", color: Design.accent)
                    if let a = record.start, let b = record.end { FactCard(title: "Süre", value: Fmt.duration(b - a), icon: "clock.fill", color: Design.good) }
                }
                if let a = record.start, let b = record.end {
                    GridRow {
                        FactCard(title: "Başlangıç", value: Fmt.clock(a), icon: "arrow.up.right.circle.fill", color: Design.good)
                        FactCard(title: "Bitiş", value: Fmt.clock(b), icon: "arrow.down.right.circle.fill", color: Design.good)
                    }
                }
            }
            .panelRow()
            Button { recorder.startGuide(name: record.name, line: line(record)) } label: {
                Label("Bu rotayı izle", systemImage: "arrow.triangle.turn.up.right.diamond.fill").font(.body.weight(.semibold)).frame(maxWidth: .infinity).padding(.vertical, 12).foregroundStyle(.white).background(Design.accent, in: .rect(cornerRadius: 15))
            }
            .buttonStyle(.plain)
            .panelRow()
            if !record.districts.isEmpty {
                Text("Geçtiği ilçeler").font(.title3.bold()).panelRow(8)
                ForEach(record.districts, id: \.self) { Text($0).panelRow(6) }
            }
        }
        .panelList()
        .navigationTitle(record.name)
        .navigationBarTitleDisplayMode(.inline)
        .toolbar { ToolbarItem(placement: .principal) { Text("") } }
        .stage(MapScene(key: "kayit-" + id, lines: [.init(id: "kayit-" + id, parts: record.lines, color: UIColor(Design.accent), width: 6)], pins: ends(record), fitKey: "kayit-" + id))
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
        for (il, keys) in groups {
            let sorted = keys.sorted { $0.localizedStandardCompare($1) == .orderedAscending }
            out.append(Province(name: il, seen: sorted.filter { data.visited.contains($0) }, missing: sorted.filter { !data.visited.contains($0) }))
        }
        return out.sorted { a, b in
            if a.seen.count != b.seen.count { return a.seen.count > b.seen.count }
            return a.name.localizedStandardCompare(b.name) == .orderedAscending
        }
    }

    var body: some View {
        List {
            Section {} header: { Text("\(data.visited.count) / \(data.districts?.all.count ?? 0) ilçe") }
            ForEach(provinces, id: \.name) { p in
                DisclosureGroup {
                    ForEach(p.seen, id: \.self) { Label(short($0), systemImage: "checkmark").foregroundStyle(.green) }
                    ForEach(p.missing, id: \.self) { Text(short($0)).foregroundStyle(.secondary) }
                } label: { LabeledContent(p.name, value: "\(p.seen.count) / \(p.seen.count + p.missing.count)") }
            }
        }
        .scrollContentBackground(.hidden).background(Design.panel)
        .navigationTitle("Gezilen ilçeler")
        .navigationBarTitleDisplayMode(.inline)
    }

    private func short(_ k: String) -> String { String(k.split(separator: ",")[0]) }
}
