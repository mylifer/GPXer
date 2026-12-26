import SwiftUI
import TrackerCore

/// Fotoğraflardan geçmiş: kaydı olmayan, ama fotoğraf çekilmiş günler.
struct PhotosView: View {
    private struct Year: Identifiable, Sendable { let id: String; var days: [PhotoDay] }

    @State private var years: [Year]?
    @State private var key = ""
    /// Haritadaki noktalar; her çizimde yeniden kurulmaz.
    @State private var dots: MapScene.Line?
    @Environment(\.openURL) private var openURL
    @Environment(\.scenePhase) private var phase
    private var life: PhotoLife { .shared }

    var body: some View {
        List {
            if !life.enabled {
                Section {
                    Text("Telefonunuzdaki fotoğrafların çekildiği yer ve saatten, kaydınızın olmadığı eski günlerde nerede olduğunuz bulunur.").font(.subheadline)
                    Button("Fotoğraflarıma Bak") { Task { await life.turn(true) } }
                } footer: { Text("Resimler açılmaz, hiçbir şey telefonunuzdan çıkmaz. Pasaport'taki kilometreler değişmez.") }
            } else if life.denied {
                Section {
                    Text("Fotoğraf izni kapalı.").font(.subheadline)
                    Button("iPhone Ayarları'nı Aç") { if let u = URL(string: UIApplication.openSettingsURLString) { openURL(u) } }
                } footer: { Text("Fotoğraflar için “Tam Erişim”i seçin.") }
            } else if let years, !years.isEmpty {
                ForEach(years) { y in
                    Section {
                        ForEach(y.days) { PhotoLink(day: $0) }
                    } header: { SectionHead(title: y.id, detail: "\(y.days.count) gün") }
                }
            } else if years == nil || life.busy {
                HStack(spacing: 8) { ProgressView(); Text("Fotoğraflara bakılıyor…").foregroundStyle(.secondary) }.frame(maxWidth: .infinity).bareRow()
            } else {
                ContentUnavailableView("Yeni gün bulunamadı", systemImage: "photo", description: Text("Konumu olan fotoğrafların günleri zaten kayıtlı.")).bareRow()
            }
            if life.enabled, !life.denied {
                Section {
                    if !life.removed.isEmpty { Button("Çıkarılan \(life.removed.count) Günü Geri Al") { life.restore() } }
                } footer: { Text("Başkasının gönderdiği fotoğraf onun yerini gösterebilir; yanlış günü sola kaydırıp çıkarın.") }
            }
        }
        .screenList()
        .navigationTitle("Fotoğraflardan")
        .navigationBarTitleDisplayMode(.inline)
        .stage(scene)
        // İzin iPhone Ayarları'ndan açılıp dönülebilir.
        .task(id: phase) { if phase == .active { life.refreshIfOld() } }
        .task(id: "\(life.edition)|\(life.busy)|\(Archive.shared.edition)|\(History.shared.days.count)") { await load() }
    }

    private var scene: MapScene {
        var s = MapScene(key: "fotograflar-\(key)", fitKey: "fotograflar-\(dots == nil)")
        if let dots { s.lines = [dots] } else { s.fit = .none }
        return s
    }

    private func load() async {
        let list = await life.gaps()
        var out: [Year] = []
        for d in list {
            let y = String(d.day.prefix(4))
            if out.last?.id == y { out[out.count - 1].days.append(d) } else { out.append(Year(id: y, days: [d])) }
        }
        guard !Task.isCancelled else { return }
        years = out
        key = "\(life.edition)-\(list.count)"
        dots = list.isEmpty ? nil : .dots("fotograflar-\(key)", list.flatMap(\.stops).map { ($0.lat, $0.lon) }, color: .systemPink)
    }
}

/// Listede öğe başına tek görünüm.
private struct PhotoLink: View {
    let day: PhotoDay

    var body: some View {
        NavigationLink(value: Route.photoDay(day.day)) { PhotoDayRow(day: day) }
            .swipeActions { Button("Çıkar", role: .destructive) { PhotoLife.shared.remove(day.day) } }
    }
}

struct PhotoDayRow: View {
    let day: PhotoDay

    var body: some View {
        let names = day.districts.map { $0.components(separatedBy: ", ")[0] } + day.countries.map(Regions.country)
        ItemRow(icon: "photo.fill", color: .pink, title: LogStore.date(day.day).map(Fmt.day) ?? day.day, subtitle: names.isEmpty ? "Yeri bilinmiyor" : names.joined(separator: ", "), value: "\(day.count) fotoğraf", mark: "camera")
    }
}

/// Fotoğraflardan bilinen tek gün.
struct PhotoDayView: View {
    let day: String
    @State private var photos: [DayPhoto] = []
    @State private var open: DayPhoto?
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        Group {
            if let d = PhotoLife.shared.day(day) { page(d) } else { ContentUnavailableView("Gün bulunamadı", systemImage: "photo") }
        }
        .navigationTitle(LogStore.date(day).map(Fmt.day) ?? day)
        .navigationBarTitleDisplayMode(.inline)
        .sheet(item: $open) { PhotoSheet(photo: $0) }
        .toolbar {
            ToolbarItem(placement: .topBarTrailing) {
                Menu("Diğer", systemImage: "ellipsis") { Button("Bu Günü Çıkar", systemImage: "minus.circle", role: .destructive) { PhotoLife.shared.remove(day); dismiss() } }
            }
        }
    }

    private func page(_ d: PhotoDay) -> some View {
        List {
            if !photos.isEmpty {
                Section {
                    ScrollView(.horizontal) {
                        LazyHStack(spacing: 8) {
                            ForEach(photos) { p in
                                Button { open = p } label: { PhotoThumb(photo: p, side: 240).frame(width: 90, height: 90).clipShape(.rect(cornerRadius: 12)) }.buttonStyle(.plain)
                            }
                        }
                        .frame(height: 90)
                    }
                    .scrollIndicators(.hidden)
                    .bareRow()
                }
            }
            Section {
                ForEach(Array(d.stops.enumerated()), id: \.offset) { _, s in
                    NavigationLink(value: Route.spot(Spot(lat: s.lat, lon: s.lon))) {
                        ItemRow(icon: "mappin", color: .pink, title: Self.name(s), subtitle: s.to - s.from < 60 ? Fmt.clock(s.from) : "\(Fmt.clock(s.from)) – \(Fmt.clock(s.to))", value: "\(s.count) fotoğraf")
                    }
                }
            } header: { Text("Fotoğraf Çekilen Yerler") } footer: { Text("Bu günün konum kaydı yok; yerler fotoğraflardan alındı. Bir yere dokununca oraya başka ne zaman gittiğiniz çıkar.") }
        }
        .screenList()
        .stage(MapScene(key: "foto-gun-\(day)-\(d.count)", pins: Self.pins(d), fitKey: "foto-gun-\(day)"))
        .task {
            guard DayPhotos.allowed, let date = LogStore.date(day) else { return }
            let r = LogStore.dayRange(date)
            photos = await DayPhotos.load(from: r.from, to: r.to, track: []) ?? []
        }
    }

    @MainActor static func name(_ s: PhotoDay.Stop) -> String {
        AppData.shared.place(at: s.lat, s.lon)?.name ?? s.district ?? s.country.map(Regions.country) ?? "Bilinmeyen Yer"
    }

    @MainActor static func pins(_ d: PhotoDay) -> [MapScene.Pin] {
        d.stops.prefix(60).enumerated().map { .init(id: "foto-\(d.day)-\($0.offset)", lat: $0.element.lat, lon: $0.element.lon, title: name($0.element).components(separatedBy: ", ")[0]) }
    }
}
