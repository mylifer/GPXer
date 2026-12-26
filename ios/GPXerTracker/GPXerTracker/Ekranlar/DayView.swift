import MapKit
import SwiftUI
import TrackerCore

/// Bir gün: haritada izi, kartta okunur akışı.
struct DayView: View {
    let day: String
    @Environment(Recorder.self) private var recorder
    /// Düzeltilmemiş iz; düzeltmeler gösterirken uygulanır.
    @State private var raw: [Segment]?
    @State private var detail: DayDetail?
    @State private var moving: DayItem?
    @State private var naming: NamedPlace?
    @State private var note: UserNote?
    @State private var photos: [DayPhoto] = []
    @State private var photoState = ""
    @State private var photo: DayPhoto?
    @State private var share: Shared?
    @State private var error: String?

    private struct Shared: Identifiable { let id = UUID(); let urls: [URL] }

    private var range: (from: Double, to: Double) { LogStore.date(day).map(LogStore.dayRange) ?? (0, 0) }
    private var data: AppData { .shared }
    private var edits: [TrackEdit] { data.edits(from: range.from, to: range.to) }
    private var track: [Segment]? { raw.map { edits.apply($0) } }
    private func flow(_ t: [Segment]) -> [DayItem] { DayFlow.items(t, fixes: data.fixes, learned: data.learned, airports: data.airports) }
    private var notes: [UserNote] { data.notes(from: range.from, to: range.to) }

    var body: some View {
        let track = track, items = flow(track ?? [])
        ScrollViewReader { scroll in List {
            if track == nil { ProgressView().frame(maxWidth: .infinity).bareRow() } else if items.isEmpty { ContentUnavailableView("Bu günde iz yok", systemImage: "mappin.slash").bareRow() }
            if !items.isEmpty {
                Section { card(items).bareRow() } footer: { if !photoState.isEmpty { Text(photoState) } }
                if let d = detail { Section("Ayrıntılar") { FactGrid(facts: d.facts) } }
                Section("Günün Akışı") { DayRulerView(items: items) { i in actions(i, items, track ?? []) }.padding(.horizontal, 4).bareRow().id("akis") }
                if let d = detail {
                    if !d.modes.isEmpty { Section("Ulaşım") { ForEach(d.modes, id: \.mode) { m in ItemRow(mode: m.mode, meters: m.meters, seconds: m.seconds, max: m.max) } } }
                    ProfileSections(profile: d.profile)
                }
            }
            if !notes.isEmpty {
                Section("Notlar") {
                    ForEach(notes) { n in
                        Button { note = n } label: { ItemRow(icon: n.audio == nil ? "note.text" : "waveform", color: .orange, title: n.title, subtitle: data.name(at: n.lat, n.lon), value: Fmt.clock(n.t)) }.buttonStyle(.plain)
                    }
                }
            }
            if !edits.isEmpty {
                Section {
                    ForEach(edits.reversed()) { e in
                        HStack {
                            ItemRow(title: e.isRemoval ? "Silinen Parça" : "Düzeltilen Duruş", subtitle: "\(Fmt.clock(max(e.from, range.from))) – \(Fmt.clock(min(e.to, range.to)))")
                            Button("Geri Al") { data.remove(e) }.buttonStyle(.borderless)
                        }
                    }
                } header: { Text("Düzeltmeler") } footer: { Text("Ham günlük değişmez; her düzeltme sonradan geri alınabilir.") }
            }
            if Transfer.shared.sent.contains(day), !PhoneSync.shared.desktopReplaces {
                Section {
                    if Transfer.shared.folderName != nil { Button("Bilgisayara Yeniden Gönder") { Transfer.shared.resend(day) } }
                } footer: { Text("Bu gün aktarıldı. Sonradan not eklediyseniz ya da izi düzelttiyseniz yeniden gönderin; bilgisayarda eski kopya da kalır, birini silin.") }
            }
        }
        .task(id: detail != nil) {
            // Benzetici denemesi: `-akis YES` akışı gösterir.
            guard detail != nil, UserDefaults.standard.bool(forKey: "akis") else { return }
            try? await Task.sleep(for: .seconds(1))
            scroll.scrollTo("akis", anchor: UnitPoint(x: 0.5, y: 0.25))
        } }
        .screenList()
        .navigationTitle(LogStore.date(day).map(Fmt.day) ?? day)
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItemGroup(placement: .topBarTrailing) {
                Button("Fotoğraflar", systemImage: "photo") { Task { await loadPhotos() } }
                shareMenu
            }
        }
        .stage(scene(items, track))
        .task {
            guard let d = LogStore.date(day) else { return }
            raw = await Task.detached { LogStore.track(localDay: d) }.value
        }
        // İz ya da türler değişince arka planda çıkarılır; ekran çizilirken hesap yapılmaz.
        .task(id: "\(raw != nil)|\(edits.map(\.id))|\(data.fixes.count)|\(data.fixes.last?.mode.rawValue ?? "")") {
            guard let track, !track.isEmpty else { return }
            let items = flow(track)
            let d = await Task.detached(priority: .userInitiated) { DayDetail(track, items: items) }.value
            if !Task.isCancelled { detail = d }
        }
        .sheet(item: $naming) { PlaceSheet(place: $0) }
        .sheet(item: $moving) { i in MoveStaySheet(item: i) { data.add($0) } }
        .sheet(item: $note) { NoteSheet(note: $0) }
        .sheet(item: $photo) { PhotoSheet(photo: $0) }
        .sheet(item: $share) { ShareSheet(items: $0.urls) }
        .alert("Paylaşılamadı", isPresented: .init(get: { error != nil }, set: { if !$0 { error = nil } })) {} message: { Text(error ?? "") }
    }

    private func card(_ items: [DayItem]) -> some View {
        let t = DayTotals(items), d = LogStore.date(day) ?? Date()
        return DayCard(title: d.formatted(.dateTime.day().month(.wide).weekday(.wide)), distance: Fmt.distance(t.meters), facts: Array(t.metrics.dropFirst()), strip: DayStrip(items, day: d))
    }

    // MARK: Harita

    private func scene(_ items: [DayItem], _ track: [Segment]?) -> MapScene {
        let names = data.places.map { "\($0.name)\($0.lat)\($0.lon)" }
        let look = items.map { "\(Int($0.from))\($0.kind)\($0.start.lat)\($0.start.lon)" }.joined() + "|\(data.districts != nil)|\(notes.map(\.title))|\(photos.count)|\(names)"
        var s = MapScene(key: "gun-\(day)-\(look.hashValue)", fitKey: "gun-\(day)-\(track != nil)")
        guard let track else { s.fit = .none; return s }
        for i in items {
            switch i.kind {
            case .trip(let m):
                s.lines.append(.init(id: "\(day)-\(i.from)-\(i.to)-\(m.rawValue)-\(i.start.lat)-\(i.end.lat)-\(i.end.lon)", parts: lines(i, track).flat, color: UIColor(m.color), arc: m == .flight))
            case .gap:
                s.lines.append(.init(id: "\(day)-\(i.from)-bos-\(i.start.lat)-\(i.end.lat)-\(i.end.lon)", parts: [ends(i)].flat, color: .systemGray, width: 4, dashed: true, edge: false))
            case .stay:
                s.pins.append(.init(id: "duruş-\(i.id)", lat: i.start.lat, lon: i.start.lon, title: data.name(at: i.start.lat, i.start.lon).components(separatedBy: ", ")[0]))
            }
        }
        s.pins += notes.map { .init(id: "not-\($0.id)", lat: $0.lat, lon: $0.lon, title: $0.title, mark: .note) }
        s.pins += photos.map { .init(id: "foto-\($0.id)", lat: $0.lat, lon: $0.lon, mark: .photo($0)) }
        s.onTap = { id in
            if let n = notes.first(where: { "not-" + $0.id == id }) { note = n }
            if let p = photos.first(where: { "foto-" + $0.id == id }) { photo = p }
        }
        return s
    }

    private func ends(_ i: DayItem) -> [CLLocationCoordinate2D] {
        [.init(latitude: i.start.lat, longitude: i.start.lon), .init(latitude: i.end.lat, longitude: i.end.lon)]
    }

    /// Uçuş boşluğunda aradaki nokta yoktur: uçlar birleştirilir.
    private func lines(_ i: DayItem, _ track: [Segment]) -> [[CLLocationCoordinate2D]] {
        let l = track.lines(from: i.from, to: i.to)
        return l.isEmpty ? [ends(i)] : l
    }

    // MARK: Satırlar

    private func edit(_ from: Double, _ to: Double, _ at: (lat: Double, lon: Double)? = nil) {
        data.add(TrackEdit(from: from, to: to, lat: at?.lat, lon: at?.lon, made: Date().timeIntervalSince1970))
    }

    /// Komşu duruş (arada tek yolculuk ya da boşluk varken).
    private func neighbor(_ i: DayItem, _ step: Int, _ items: [DayItem]) -> DayItem? {
        guard let k = items.firstIndex(where: { $0.id == i.id }), items.indices.contains(k + 2 * step), items[k + 2 * step].kind == .stay else { return nil }
        return items[k + 2 * step]
    }

    /// İki duruş, uzun olanın yerinde tek duruş olur.
    private func join(_ a: DayItem, _ b: DayItem) { edit(min(a.from, b.from), max(a.to, b.to), a.duration >= b.duration ? a.start : b.start) }

    /// Cetveldeki satıra dokununca açılan menü; başında tam saatler yazar.
    @ViewBuilder private func actions(_ i: DayItem, _ items: [DayItem], _ track: [Segment]) -> some View {
        switch i.kind {
        case .stay:
            Section(times(i, last: i.id == items.last?.id)) {
                Button(data.place(at: i.start.lat, i.start.lon) == nil ? "Ad Ver" : "Yeri Düzenle", systemImage: "pencil") {
                    naming = data.place(at: i.start.lat, i.start.lon) ?? NamedPlace(name: "", lat: i.start.lat, lon: i.start.lon)
                }
                Button("Haritada Göster", systemImage: "scope") { focus(i, track) }
                Button("Yerini Düzelt", systemImage: "mappin.and.ellipse") { moving = i }
                if let p = neighbor(i, -1, items) { Button("Önceki Duruşla Birleştir", systemImage: "arrow.up.to.line") { join(p, i) } }
                if let n = neighbor(i, 1, items) { Button("Sonraki Duruşla Birleştir", systemImage: "arrow.down.to.line") { join(i, n) } }
                Button("Duruşu Sil", systemImage: "trash", role: .destructive) { edit(i.from, i.to) }
            }
        case .trip(let m):
            Section(times(i)) {
                Picker("Ulaşım", selection: .init(get: { m }, set: { data.setMode($0, from: i.from, to: i.to, track: track) })) {
                    ForEach(TravelMode.allCases, id: \.self) { Label($0.title, systemImage: $0.icon).tag($0) }
                }
                Button("Kendiliğinden Bul", systemImage: "wand.and.stars") { data.setMode(nil, from: i.from, to: i.to, track: track) }
                Button("Haritada Göster", systemImage: "scope") { focus(i, track) }
                Button("Bu Rotayı İzle", systemImage: "arrow.triangle.turn.up.right.diamond") {
                    recorder.startGuide(name: m.title + " · " + times(i), line: lines(i, track).joined().map { ($0.latitude, $0.longitude) })
                }
                Button("Yolculuğu Sil", systemImage: "trash", role: .destructive) { edit(i.from, i.to) }
            }
        case .gap: EmptyView()
        }
    }

    /// Bugünün son duruşu hâlâ sürüyordur.
    private func times(_ i: DayItem, last: Bool = false) -> String { "\(Fmt.clock(i.from)) – \(last && day == LogStore.dayName(Date()) ? "şimdi" : Fmt.clock(i.to))" }

    private func focus(_ i: DayItem, _ track: [Segment]) {
        let r = lines(i, track).joined().reduce(MKMapRect.null) { $0.union(MKMapRect(origin: MKMapPoint($1), size: .init(width: 1, height: 1))) }
        MapStage.shared.focus(r)
        // Tam boydaki kart haritayı örter.
        Nav.shared.show()
    }

    // MARK: Paylaşma ve fotoğraf

    private var shareMenu: some View {
        Menu("Paylaş", systemImage: "square.and.arrow.up") {
            if data.places.contains(where: \.private) {
                Button("GPX (gizli yerler çıkarılmış)", systemImage: "eye.slash") { export(hidden: true) }
            }
            Button("GPX (tamamı)", systemImage: "point.topleft.down.to.point.bottomright.curvepath") { export(hidden: false) }
            Button("Ham günlük (bütün konumlar)", systemImage: "doc.text") {
                if let d = LogStore.date(day) { share = Shared(urls: LogStore.rawFiles(localDay: d)) }
            }
        }
        .disabled(track == nil)
    }

    private func export(hidden: Bool) {
        guard let track, let d = LogStore.date(day) else { return }
        do {
            let t = hidden ? Privacy.strip(track, places: data.places) : track, n = hidden ? Privacy.strip(notes, places: data.places) : notes
            share = Shared(urls: [try LogStore.shareFile(day: d, track: t, notes: n, suffix: hidden ? "-gizli" : "")])
        } catch { self.error = error.localizedDescription }
    }

    private func loadPhotos() async {
        photoState = "Fotoğraflar aranıyor…"
        guard let p = await DayPhotos.load(from: range.from, to: range.to, track: track ?? []) else {
            photoState = "Fotoğraf izni kapalı; iPhone Ayarları'ndan açabilirsiniz."
            return
        }
        photos = p
        photoState = p.isEmpty ? "Bu güne ait fotoğraf yok." : "\(p.count) fotoğraf haritada."
    }
}

struct ShareSheet: UIViewControllerRepresentable {
    let items: [URL]
    func makeUIViewController(context: Context) -> UIActivityViewController { UIActivityViewController(activityItems: items, applicationActivities: nil) }
    func updateUIViewController(_ c: UIActivityViewController, context: Context) {}
}

struct PhotoThumb: View {
    let photo: DayPhoto
    var side: CGFloat = 120
    @State private var image: UIImage?

    var body: some View {
        ZStack {
            Color.gray.opacity(0.3)
            if let image { Image(uiImage: image).resizable().scaledToFill() }
        }
        .task { image = await DayPhotos.image(photo.asset, side: side) }
    }
}

struct PhotoSheet: View {
    let photo: DayPhoto
    @State private var image: UIImage?

    var body: some View {
        VStack {
            if let image { Image(uiImage: image).resizable().scaledToFit() } else { ProgressView() }
            if let d = photo.asset.creationDate { Text(d.formatted(date: .abbreviated, time: .shortened)).foregroundStyle(.secondary) }
        }
        .padding()
        .task { image = await DayPhotos.image(photo.asset, side: 1600) }
        .presentationDetents([.large])
    }
}

/// Duruşun yerini haritada kaydırarak düzeltme.
private struct MoveStaySheet: View {
    let item: DayItem
    let save: (TrackEdit) -> Void
    @State private var center: CLLocationCoordinate2D?
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        NavigationStack {
            Map(initialPosition: .camera(.init(centerCoordinate: .init(latitude: item.start.lat, longitude: item.start.lon), distance: 800))) {
                MapCircle(center: .init(latitude: item.start.lat, longitude: item.start.lon), radius: 6).foregroundStyle(.gray.opacity(0.6))
            }
            .onMapCameraChange(frequency: .continuous) { center = $0.region.center }
            .overlay { Image(systemName: "mappin").font(.largeTitle).foregroundStyle(.red).offset(y: -16).allowsHitTesting(false) }
            .navigationTitle("Haritayı kaydırın")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Vazgeç") { dismiss() } }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Kaydet") {
                        if let c = center { save(TrackEdit(from: item.from, to: item.to, lat: c.latitude, lon: c.longitude, made: Date().timeIntervalSince1970)) }
                        dismiss()
                    }
                }
            }
        }
    }
}

/// Yere ad verme.
struct PlaceSheet: View {
    @State var place: NamedPlace
    @Environment(\.dismiss) private var dismiss

    private var exists: Bool { AppData.shared.places.contains { $0.id == place.id } }

    var body: some View {
        NavigationStack {
            Form {
                Section { TextField("Ad (Ev, İş…)", text: $place.name) }
                Section {
                    Map(initialPosition: .camera(.init(centerCoordinate: .init(latitude: place.lat, longitude: place.lon), distance: 1500)), interactionModes: []) {
                        MapCircle(center: .init(latitude: place.lat, longitude: place.lon), radius: place.radiusM).foregroundStyle(.blue.opacity(0.25)).stroke(.blue)
                    }
                    .frame(height: 180)
                    .listRowInsets(.init())
                    Stepper("Çevresi: \(Int(place.radiusM)) m", value: $place.radiusM, in: 50...1000, step: 50)
                }
                Section {
                    Toggle("Gizli", isOn: $place.private)
                } footer: { Text("Paylaşırken bu yerin çevresindeki en az 300 m çıkarılabilir. Masaüstüne aktarılan dosya eksiksizdir.") }
                if exists { Button("Adı Sil", role: .destructive) { AppData.shared.delete(place); dismiss() } }
            }
            .navigationTitle("Yer")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Vazgeç") { dismiss() } }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Kaydet") { AppData.shared.save(place); dismiss() }.disabled(place.name.trimmingCharacters(in: .whitespaces).isEmpty)
                }
            }
        }
    }
}
