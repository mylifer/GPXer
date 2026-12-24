import MapKit
import SwiftUI
import TrackerCore

/// Bir gün: haritada izi, kartta okunur akışı.
struct DayView: View {
    let day: String
    @Environment(Recorder.self) private var recorder
    /// Düzeltilmemiş iz; düzeltmeler gösterirken uygulanır.
    @State private var raw: [Segment]?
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
        List {
            header(items).panelRow(4)
            if !photoState.isEmpty { Text(photoState).font(.footnote).foregroundStyle(.secondary).panelRow() }
            if track == nil { ProgressView().frame(maxWidth: .infinity).panelRow(30) } else if items.isEmpty { ContentUnavailableView("Bu günde iz yok", systemImage: "mappin.slash").panelRow() }
            if !items.isEmpty {
                facts(items, track ?? []).panelRow(6)
                Text("Günün akışı").font(.title3.bold()).panelRow(8)
                ForEach(items) { i in row(i, items, track ?? []).panelRow(0) }
            }
            if !notes.isEmpty {
                Text("Notlar").font(.title3.bold()).panelRow(8)
                ForEach(notes) { n in
                    Button { note = n } label: {
                        HStack(spacing: 12) {
                            RoundIcon(name: n.audio == nil ? "note.text" : "waveform", color: .orange)
                            Text(n.title).lineLimit(3)
                            Spacer()
                            Text(Fmt.clock(n.t)).foregroundStyle(.secondary).monospacedDigit()
                        }
                        .contentShape(.rect)
                    }
                    .buttonStyle(.plain)
                    .panelRow(7)
                }
            }
            if !edits.isEmpty {
                Text("Düzeltmeler").font(.title3.bold()).panelRow(8)
                ForEach(edits.reversed()) { e in
                    HStack {
                        VStack(alignment: .leading, spacing: 2) {
                            Text(e.isRemoval ? "Silinen parça" : "Düzeltilen duruş")
                            Text("\(Fmt.clock(max(e.from, range.from))) – \(Fmt.clock(min(e.to, range.to)))").font(.subheadline).foregroundStyle(.secondary)
                        }
                        Spacer()
                        Button("Geri al") { data.remove(e) }.buttonStyle(.bordered)
                    }
                    .panelRow(6)
                }
                Text("Ham günlük değişmez; her düzeltme sonradan geri alınabilir.").font(.footnote).foregroundStyle(.secondary).panelRow()
            }
            if Transfer.shared.sent.contains(day), !PhoneSync.shared.desktopReplaces {
                if Transfer.shared.folderName != nil { Button("Masaüstüne yeniden gönder", systemImage: "arrow.up.doc") { Transfer.shared.resend(day) }.panelRow(10) }
                Text("Bu gün aktarıldı. Sonradan not eklediyseniz ya da izi düzelttiyseniz yeniden gönderin; masaüstünde eski kopya da kalır, birini silin.").font(.footnote).foregroundStyle(.secondary).panelRow()
            }
        }
        .panelList()
        .navigationTitle(LogStore.date(day)?.formatted(.dateTime.day().month(.wide)) ?? day)
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            // Başlık listenin içinde, büyük yazılır.
            ToolbarItem(placement: .principal) { Text("") }
            ToolbarItemGroup(placement: .topBarTrailing) {
                Button("Fotoğraflar", systemImage: "photo") { Task { await loadPhotos() } }.tint(.primary)
                shareMenu.tint(.primary)
            }
        }
        .stage(scene(items, track))
        .task {
            guard let d = LogStore.date(day) else { return }
            raw = await Task.detached { LogStore.track(localDay: d) }.value
        }
        .sheet(item: $naming) { PlaceSheet(place: $0) }
        .sheet(item: $moving) { i in MoveStaySheet(item: i) { data.add($0) } }
        .sheet(item: $note) { NoteSheet(note: $0) }
        .sheet(item: $photo) { PhotoSheet(photo: $0) }
        .sheet(item: $share) { ShareSheet(items: $0.urls) }
        .alert("Paylaşılamadı", isPresented: .init(get: { error != nil }, set: { if !$0 { error = nil } })) {} message: { Text(error ?? "") }
    }

    /// "PER, 24 ARALIK 2026" ve "Ev → İş".
    private func header(_ items: [DayItem]) -> some View {
        VStack(alignment: .leading, spacing: 3) {
            Overline(LogStore.date(day)?.formatted(.dateTime.weekday(.wide).day().month(.wide).year()) ?? day)
            Text(route(items)).font(.title.bold()).lineLimit(2).minimumScaleFactor(0.7)
        }
    }

    private func route(_ items: [DayItem]) -> String {
        var names: [String] = []
        for i in items where i.kind == .stay {
            let n = data.name(at: i.start.lat, i.start.lon).components(separatedBy: ", ")[0]
            if !names.contains(n) { names.append(n) }
        }
        if names.isEmpty { return items.isEmpty ? (LogStore.date(day)?.formatted(.dateTime.day().month(.wide)) ?? day) : "Yolda" }
        return names.prefix(3).joined(separator: " → ") + (names.count > 3 ? " +\(names.count - 3)" : "")
    }

    private func facts(_ items: [DayItem], _ track: [Segment]) -> some View {
        var meters = 0.0, seconds = 0.0, walked = 0.0, stayed = 0.0, count = 0
        for i in items {
            switch i.kind {
            case .trip(let m):
                if m != .flight { meters += i.distance }
                if m == .foot || m == .run { walked += i.distance }
                seconds += i.duration
                count += 1
            case .stay: stayed += i.duration
            case .gap: break
            }
        }
        return Grid(horizontalSpacing: 10, verticalSpacing: 10) {
            GridRow {
                FactCard(title: "Yol", value: Fmt.distance(meters), icon: "road.lanes", color: Design.accent)
                FactCard(title: count > 0 ? "\(count) yolculuk" : "Yolda", value: Fmt.duration(seconds), icon: "clock.fill", color: Design.good)
            }
            GridRow {
                FactCard(title: "Yürüme", value: Fmt.distance(walked), icon: "figure.walk", color: .green)
                FactCard(title: "Duruşlarda", value: Fmt.duration(stayed), icon: "mappin.circle.fill", color: .orange)
            }
        }
    }

    // MARK: Harita

    private func scene(_ items: [DayItem], _ track: [Segment]?) -> MapScene {
        let look = items.map { "\(Int($0.from))\($0.kind)" }.joined() + "|\(data.districts != nil)|\(notes.map(\.title))|\(photos.count)|\(data.places.count)"
        var s = MapScene(key: "gun-\(day)-\(look.hashValue)", fitKey: "gun-\(day)-\(track != nil)")
        guard let track else { s.fit = .none; return s }
        for i in items {
            switch i.kind {
            case .trip(let m):
                s.lines.append(.init(id: "\(day)-\(i.from)-\(i.to)-\(m.rawValue)", parts: lines(i, track).flat, color: UIColor(m.color), width: 6, dashed: false, arc: m == .flight))
            case .gap:
                s.lines.append(.init(id: "\(day)-\(i.from)-bos", parts: [ends(i)].flat, color: .systemGray, width: 4, dashed: true, edge: false))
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

    @ViewBuilder private func row(_ i: DayItem, _ items: [DayItem], _ track: [Segment]) -> some View {
        switch i.kind {
        case .stay:
            Menu {
                Button(data.place(at: i.start.lat, i.start.lon) == nil ? "Ad ver" : "Yeri düzenle", systemImage: "pencil") {
                    naming = data.place(at: i.start.lat, i.start.lon) ?? NamedPlace(name: "", lat: i.start.lat, lon: i.start.lon)
                }
                Button("Haritada göster", systemImage: "scope") { focus(i, track) }
                Button("Yerini düzelt", systemImage: "mappin.and.ellipse") { moving = i }
                if let p = neighbor(i, -1, items) { Button("Önceki duruşla birleştir", systemImage: "arrow.up.to.line") { join(p, i) } }
                if let n = neighbor(i, 1, items) { Button("Sonraki duruşla birleştir", systemImage: "arrow.down.to.line") { join(i, n) } }
                Button("Duruşu sil", systemImage: "trash", role: .destructive) { edit(i.from, i.to) }
            } label: {
                stop(i, first: i.id == items.first?.id, last: i.id == items.last?.id)
            }
            .buttonStyle(.plain)
        case .trip(let m):
            Menu {
                Picker("Ulaşım", selection: .init(get: { m }, set: { data.setMode($0, from: i.from, to: i.to, track: track) })) {
                    ForEach(TravelMode.allCases, id: \.self) { Label($0.title, systemImage: $0.icon).tag($0) }
                }
                Button("Kendiliğinden bul", systemImage: "wand.and.stars") { data.setMode(nil, from: i.from, to: i.to, track: track) }
                Button("Haritada göster", systemImage: "scope") { focus(i, track) }
                Button("Bu rotayı izle", systemImage: "arrow.triangle.turn.up.right.diamond") {
                    recorder.startGuide(name: m.title + " · " + times(i), line: lines(i, track).joined().map { ($0.latitude, $0.longitude) })
                }
                Button("Yolculuğu sil", systemImage: "trash", role: .destructive) { edit(i.from, i.to) }
            } label: {
                leg(m.icon, m.color, i.airports.isEmpty ? m.title : i.airports.map { "\($0.city) (\($0.iata))" }.joined(separator: " → "), i)
            }
            .buttonStyle(.plain)
        case .gap(let g):
            leg("questionmark", .gray, g.title, i)
        }
    }

    private func times(_ i: DayItem) -> String { "\(Fmt.clock(i.from)) – \(Fmt.clock(i.to))" }

    /// Duruş: yerin adı, büyük yeşil varış ve ayrılış saatleri.
    private func stop(_ i: DayItem, first: Bool, last: Bool) -> some View {
        HStack(alignment: .top, spacing: 14) {
            RoundIcon(name: "mappin", color: Design.accent, side: 30)
            VStack(alignment: .leading, spacing: 3) {
                HStack(spacing: 5) {
                    Text(data.name(at: i.start.lat, i.start.lon)).font(.title3.weight(.semibold)).lineLimit(1)
                    Image(systemName: "chevron.right").font(.footnote.bold()).foregroundStyle(.tertiary)
                }
                HStack(spacing: 14) {
                    // Günün başındaki ve sonundaki duruş gece yarısını aşar: o saat varış ya da çıkış değildir.
                    if i.from > range.from + 60 { time("arrow.down.right", Fmt.clock(i.from)) }
                    if i.to < range.to - 60, !(last && Calendar.current.isDateInToday(LogStore.date(day) ?? .distantPast)) { time("arrow.up.right", Fmt.clock(i.to)) }
                    Spacer(minLength: 0)
                    Text(Fmt.duration(i.duration)).font(.subheadline).foregroundStyle(.secondary).monospacedDigit()
                }
            }
        }
        .padding(.vertical, 9)
        .contentShape(.rect)
    }

    private func time(_ icon: String, _ t: String) -> some View {
        HStack(spacing: 5) {
            Image(systemName: icon).font(.system(size: 10, weight: .black)).foregroundStyle(.white).frame(width: 18, height: 18).background(Design.good, in: .circle)
            Text(t).font(.title2.weight(.semibold)).monospacedDigit().foregroundStyle(Design.good)
        }
    }

    /// İki duruş arası: solda türün renginde çizgi.
    private func leg(_ icon: String, _ color: Color, _ title: String, _ i: DayItem) -> some View {
        HStack(spacing: 14) {
            Capsule().fill(color).frame(width: 4).frame(width: 30)
            Image(systemName: icon).font(.subheadline.bold()).foregroundStyle(color).frame(width: 22)
            VStack(alignment: .leading, spacing: 1) {
                Text(title).font(.subheadline.weight(.semibold)).lineLimit(1)
                Text(times(i)).font(.footnote).foregroundStyle(.secondary).monospacedDigit()
            }
            Spacer(minLength: 4)
            Text("\(Fmt.duration(i.duration)) · \(Fmt.distance(i.distance))").font(.subheadline).foregroundStyle(.secondary).monospacedDigit().lineLimit(1)
        }
        .frame(minHeight: 52)
        .contentShape(.rect)
    }

    private func focus(_ i: DayItem, _ track: [Segment]) {
        let r = lines(i, track).joined().reduce(MKMapRect.null) { $0.union(MKMapRect(origin: MKMapPoint($1), size: .init(width: 1, height: 1))) }
        MapStage.shared.focus(r)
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

private struct PhotoSheet: View {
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
                if exists { Button("Adı sil", role: .destructive) { AppData.shared.delete(place); dismiss() } }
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
