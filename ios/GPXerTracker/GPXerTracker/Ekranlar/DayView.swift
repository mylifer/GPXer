import MapKit
import SwiftUI
import TrackerCore

/// Bir gün: harita ve okunur akış.
struct DayView: View {
    let day: String
    @Environment(Recorder.self) private var recorder
    /// Düzeltilmemiş iz; düzeltmeler gösterirken uygulanır.
    @State private var raw: [Segment]?
    @State private var moving: DayItem?
    @State private var camera = MapCameraPosition.automatic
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
        VStack(spacing: 0) {
            // Harita etiketleri sonradan yenilenmiyor: ilçeler yüklenince bir kez yeniden kurulur.
            map(items, track ?? []).id(data.districts != nil).frame(height: 300)
            List {
                if !photoState.isEmpty { Text(photoState).font(.footnote).foregroundStyle(.secondary) }
                ForEach(items) { row($0, items, track ?? []) }
                if !notes.isEmpty {
                    Section("Notlar") {
                        ForEach(notes) { n in
                            Button { note = n } label: {
                                Label { HStack { Text(n.title).lineLimit(2); Spacer(); Text(Fmt.clock(n.t)).foregroundStyle(.secondary) } } icon: {
                                    Image(systemName: n.audio == nil ? "note.text" : "waveform")
                                }
                            }
                            .tint(.primary)
                        }
                    }
                }
                if !edits.isEmpty {
                    Section {
                        ForEach(edits.reversed()) { e in
                            HStack {
                                Text(e.isRemoval ? "Silinen parça" : "Düzeltilen duruş")
                                Text("\(Fmt.clock(max(e.from, range.from))) – \(Fmt.clock(min(e.to, range.to)))").foregroundStyle(.secondary)
                                Spacer()
                                Button("Geri al") { data.remove(e) }.buttonStyle(.borderless)
                            }
                        }
                    } header: { Text("Düzeltmeler") } footer: { Text("Ham günlük değişmez; her düzeltme sonradan geri alınabilir.") }
                }
                Section {
                    if Transfer.shared.folderName != nil, Transfer.shared.sent.contains(day), !PhoneSync.shared.desktopReplaces {
                        Button("Masaüstüne yeniden gönder", systemImage: "arrow.up.doc") { Transfer.shared.resend(day) }
                    }
                } footer: {
                    if Transfer.shared.sent.contains(day), !PhoneSync.shared.desktopReplaces { Text("Bu gün aktarıldı. Sonradan not eklediyseniz ya da izi düzelttiyseniz yeniden gönderin; masaüstünde eski kopya da kalır, birini silin.") }
                }
            }
            .listStyle(.plain)
            .overlay { if track == nil { ProgressView() } else if items.isEmpty { ContentUnavailableView("Bu günde iz yok", systemImage: "mappin.slash") } }
        }
        .navigationTitle(LogStore.date(day)?.formatted(.dateTime.day().month(.wide)) ?? day)
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItemGroup(placement: .topBarTrailing) {
                Button("Fotoğraflar", systemImage: "photo") { Task { await loadPhotos() } }
                shareMenu
            }
        }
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

    // MARK: Harita

    private func map(_ items: [DayItem], _ track: [Segment]) -> some View {
        Map(position: $camera) {
            ForEach(items) { i in
                if case .trip(let m) = i.kind {
                    ForEach(Array(lines(i, track).enumerated()), id: \.offset) { _, l in
                        MapPolyline(coordinates: l).stroke(m.color, style: m == .flight ? .init(lineWidth: 3, dash: [8, 6]) : .init(lineWidth: 4))
                    }
                } else if case .gap = i.kind {
                    MapPolyline(coordinates: ends(i)).stroke(.gray, style: .init(lineWidth: 2, dash: [4, 6]))
                }
            }
            ForEach(items) { i in
                if i.kind == .stay {
                    Annotation(data.name(at: i.start.lat, i.start.lon), coordinate: .init(latitude: i.start.lat, longitude: i.start.lon)) {
                        Circle().fill(.white).stroke(.blue, lineWidth: 3).frame(width: 12, height: 12)
                    }
                }
            }
            ForEach(notes) { n in
                Annotation(n.title, coordinate: .init(latitude: n.lat, longitude: n.lon)) {
                    Image(systemName: "note.text").padding(5).background(.yellow, in: .circle).font(.caption).foregroundStyle(.black).onTapGesture { note = n }
                }
            }
            ForEach(photos) { p in
                Annotation("", coordinate: .init(latitude: p.lat, longitude: p.lon)) {
                    PhotoThumb(photo: p).frame(width: 40, height: 40).clipShape(.rect(cornerRadius: 6))
                        .overlay { RoundedRectangle(cornerRadius: 6).stroke(.white, lineWidth: 2) }.onTapGesture { photo = p }
                }
            }
        }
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
        withAnimation { data.add(TrackEdit(from: from, to: to, lat: at?.lat, lon: at?.lon, made: Date().timeIntervalSince1970)) }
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
                line("mappin.circle.fill", .blue, data.name(at: i.start.lat, i.start.lon), times(i), Fmt.duration(i.duration))
            }
            .tint(.primary)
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
                line(m.icon, m.color, i.airports.isEmpty ? m.title : i.airports.map(\.iata).joined(separator: " → "), times(i) + " · " + Fmt.duration(i.duration), Fmt.distance(i.distance))
            }
            .tint(.primary)
        case .gap(let g):
            line("questionmark.circle", .gray, g.title, times(i) + " · " + Fmt.duration(i.duration), Fmt.distance(i.distance))
        }
    }

    private func times(_ i: DayItem) -> String { "\(Fmt.clock(i.from)) – \(Fmt.clock(i.to))" }

    private func line(_ icon: String, _ color: Color, _ title: String, _ sub: String, _ value: String) -> some View {
        HStack(spacing: 12) {
            Image(systemName: icon).foregroundStyle(color).font(.title3).frame(width: 28)
            VStack(alignment: .leading, spacing: 2) {
                Text(title)
                Text(sub).font(.subheadline).foregroundStyle(.secondary)
            }
            Spacer()
            Text(value).monospacedDigit().foregroundStyle(.secondary)
        }
        .contentShape(.rect)
    }

    private func focus(_ i: DayItem, _ track: [Segment]) {
        let r = lines(i, track).joined().reduce(MKMapRect.null) { $0.union(MKMapRect(origin: MKMapPoint($1), size: .init(width: 1, height: 1))) }
        withAnimation { camera = .rect(r.insetBy(dx: -r.width * 0.2 - 200, dy: -r.height * 0.2 - 200)) }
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
