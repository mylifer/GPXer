import MapKit
import SwiftUI
import TrackerCore

/// Bir gün: haritada izi, kartta okunur akışı. `DayView()` süren gündür: Bugün
/// sekmesinde durur, iz kayıtla birlikte büyür.
struct DayView: View {
    private let fixed: String
    private let live: Bool
    @Environment(Recorder.self) private var recorder
    @Environment(\.embedded) private var embedded
    /// Geçmiş günün düzeltilmemiş izi.
    @State private var raw: [Segment]?
    @State private var flow: Flow?
    @State private var detail: DayDetail?
    /// Süren günün ayrıntıları her yenilemede çıkarılmaz.
    @State private var detailed: (count: Int, at: Date)?
    @State private var moving: DayItem?
    @State private var naming: NamedPlace?
    @State private var note: UserNote?
    @State private var photos: [DayPhoto] = []
    @State private var photoState = ""
    @State private var photo: DayPhoto?
    @State private var share: Shared?
    @State private var error: String?
    @State private var work = Work()
    @State private var probe = MapProbe()
    /// Saat Kaydırıcısı'nda büyütülen yolculuk.
    @State private var zoomed: String?

    private struct Shared: Identifiable { let id = UUID(); let urls: [URL] }

    private struct Flow: Sendable { var track: [Segment]; var items: [DayItem] }

    init(day: String) { fixed = day; live = false }
    init() { fixed = ""; live = true }

    private var day: String { live ? LogStore.dayName(Date()) : fixed }
    private var range: (from: Double, to: Double) { LogStore.date(day).map(LogStore.dayRange) ?? (0, 0) }
    private var data: AppData { .shared }
    private var edits: [TrackEdit] { data.edits(from: range.from, to: range.to) }
    private var notes: [UserNote] { data.notes(from: range.from, to: range.to) }

    var body: some View {
        let track = flow?.track, items = flow?.items ?? []
        ScrollViewReader { scroll in List {
            if live { LiveHead() }
            if flow == nil { if !live { ProgressView().frame(maxWidth: .infinity).bareRow() } } else if items.isEmpty { ContentUnavailableView(live ? "Bugün henüz iz yok" : "Bu günde iz yok", systemImage: "mappin.slash").bareRow() }
            if !items.isEmpty {
                let t = DayTotals(items), sum: String? = t.seconds > 0 ? Fmt.distance(t.meters) + " · " + Fmt.duration(t.seconds) : nil
                Section {
                    if let track, HourScrub.worth(items) { HourScrub(items: items, track: track, zoomed: $zoomed) { watch($0, track) }.padding(.horizontal, 4).bareRow() }
                    DayRulerView(items: items) { i in actions(i, items, track ?? []) }.padding(.horizontal, 4).bareRow().id("akis")
                } header: { SectionHead(title: "Günün Akışı", detail: sum) } footer: { if !photoState.isEmpty { Text(photoState) } }
                // Henüz yola çıkılmadıysa sıfırlar gösterilmez.
                if !live || t.seconds > 0 { Section { card(items).bareRow() } }
                if let d = detail {
                    Section("Ayrıntılar") { FactGrid(facts: d.facts) }
                    if !d.modes.isEmpty { Section("Ulaşım") { ForEach(d.modes, id: \.mode) { m in ItemRow(mode: m.mode, meters: m.meters, seconds: m.seconds, max: m.max) } } }
                    ProfileSections(profile: d.profile) { probe.move(to: $0, on: track ?? []) }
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
            AuditSection(day: day, live: live) { focus($0.from - 5, $0.to + 5, track ?? []) }
            if live { OnThisDay(); if recorder.recording { RecordingSwitch() } }
        }
        .task(id: detail != nil) {
            // Benzetici denemesi: `-akis YES` akışı, `-in KİMLİK` o satırı gösterir.
            // `-grafikSec YES` rakım grafiğine iner, ortasını seçer.
            let d = UserDefaults.standard, chart = d.bool(forKey: "grafikSec"), row = Nav.shared.seek
            guard detail != nil, chart || row != nil || d.bool(forKey: "akis") else { return }
            defer { Nav.shared.seek = nil }
            if row == "denetim" { for _ in 0..<30 where History.shared.audits[day] == nil { try? await Task.sleep(for: .milliseconds(500)) } }
            try? await Task.sleep(for: .seconds(1))
            scroll.scrollTo(chart ? "grafik-m" : row ?? "akis", anchor: UnitPoint(x: 0.5, y: 0.25))
        } }
        .screenList()
        .screenTitle(LogStore.date(day).map(Fmt.day) ?? day)
        .toolbar {
            if !embedded {
                ToolbarItemGroup(placement: .topBarTrailing) {
                    photoButton
                    shareMenu
                }
            }
        }
        .headMenu("\(day)|\(flow == nil)|\(recorder.recording)|\(data.places.contains(where: \.private))") {
            if live {
                Button("Not Ekle", systemImage: "square.and.pencil") {
                    guard let h = recorder.here else { return }
                    note = UserNote(t: Date().timeIntervalSince1970, lat: h.lat, lon: h.lon, text: "")
                }
                .disabled(!recorder.recording)
            }
            photoButton
            shareMenu
            if live { Button("Kayıt Durumu", systemImage: "checkmark.shield") { Nav.shared.push(.status) } }
        }
        .modifier(DayStage(day: day, live: live, items: items, track: track, notes: notes, photos: photos, tick: { tick() }) { id in
            if let n = notes.first(where: { "not-" + $0.id == id }) { note = n }
            if let p = photos.first(where: { "foto-" + $0.id == id }) { photo = p }
        })
        .task(id: key) { work.at = .now; await collect() }
        .onChange(of: edits.map(\.id)) { if live { recorder.redraw() } }
        .sheet(item: $naming) { PlaceSheet(place: $0) }
        .sheet(item: $moving) { i in MoveStaySheet(item: i) { data.add($0) } }
        .sheet(item: $note) { NoteSheet(note: $0) }
        .sheet(item: $photo) { PhotoSheet(photo: $0) }
        .sheet(item: $share) { ShareSheet(items: $0.urls) }
        .alert("Paylaşılamadı", isPresented: .init(get: { error != nil }, set: { if !$0 { error = nil } })) {} message: { Text(error ?? "") }
    }

    /// Bunlardan biri değişince akış yeniden çıkarılır.
    private var key: String {
        let f = "\(data.fixes.count)|\(data.fixes.last?.from ?? 0)|\(data.fixes.last?.mode.rawValue ?? "")|\(data.learned.count)"
        return live ? "\(day)|\(recorder.recording)|\(recorder.resting)|\(Nav.shared.low)|\(edits.map(\.id))|\(f)" : "\(edits.map(\.id))|\(f)"
    }

    /// Süren günün izi uzadı. Harita birkaç saniyede bir uzar, liste seyrek
    /// yenilenir: her seferinde bütün sayfayı kurmak telefonu ısıtıyordu.
    private func tick() {
        guard live, flow == nil || Date.now.timeIntervalSince(work.at) >= 20 else { return }
        work.at = .now
        work.task?.cancel()
        work.task = Task { await collect() }
    }

    /// Ekranı yenilemeyen bilgiler.
    private final class Work { var at = Date.distantPast; var task: Task<Void, Never>? }

    /// Akış ve ayrıntılar arka planda çıkarılır; ekran çizilirken hesap yapılmaz.
    private func collect() async {
        // Kart çubuğa dek küçükken akış görünmez; haritada izin sonu yine uzar.
        if live, Nav.shared.low, flow != nil { return }
        if live, recorder.drawn == 0, recorder.recording { return }
        // Kayıt kapalıyken açılan uygulamada bugünün izi günlükten okunur.
        let stored = !live || recorder.drawn == 0
        if stored, raw == nil {
            guard let d = LogStore.date(day) else { return }
            raw = await Task.detached { LogStore.track(localDay: d) }.value
        }
        let base = stored ? raw ?? [] : recorder.today, edits = edits, fixes = data.fixes, learned = data.learned, airports = data.airports
        let f = await Task.detached(priority: .userInitiated) { () -> Flow in
            let t = edits.apply(base)
            return Flow(track: t, items: DayFlow.items(t, fixes: fixes, learned: learned, airports: airports))
        }.value
        guard !Task.isCancelled else { return }
        flow = f
        guard !f.track.isEmpty else { detail = nil; return }
        if live, detail != nil, let d = detailed, d.count == f.items.count, Date().timeIntervalSince(d.at) < 300 { return }
        let d = await Task.detached(priority: .utility) { DayDetail(f.track, items: f.items) }.value
        guard !Task.isCancelled else { return }
        detail = d
        detailed = (f.items.count, Date())
    }

    private func card(_ items: [DayItem]) -> some View {
        let t = DayTotals(items), d = LogStore.date(day) ?? Date()
        return DayCard(title: d.formatted(.dateTime.day().month(.wide).weekday(.wide)), distance: Fmt.distance(t.meters), facts: Array(t.metrics.dropFirst()), strip: DayStrip(items, day: d))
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
                // Kaydırıcı da o yolculuğu gösterir: saatlerinde parmakla gezilir.
                Button("Haritada Göster", systemImage: "scope") { zoomed = i.id; focus(i, track) }
                Button("Bu Rotayı İzle", systemImage: "arrow.triangle.turn.up.right.diamond") {
                    recorder.startGuide(name: m.title + " · " + times(i), line: dayLines(i, track).joined().map { ($0.latitude, $0.longitude) })
                }
                Button("Yolculuğu Sil", systemImage: "trash", role: .destructive) { edit(i.from, i.to) }
            }
        case .gap: EmptyView()
        }
    }

    /// Bugünün son duruşu hâlâ sürüyordur.
    private func times(_ i: DayItem, last: Bool = false) -> String { "\(Fmt.clock(i.from)) – \(last && day == LogStore.dayName(Date()) ? "şimdi" : Fmt.clock(i.to))" }

    private func focus(_ i: DayItem, _ track: [Segment]) { focus(dayLines(i, track)) }

    /// Kaydırıcıda açılan yolculuk; nil: günün tamamı.
    private func watch(_ i: DayItem?, _ track: [Segment]) { if let i { focus(i, track) } else { focus(-.infinity, .infinity, track) } }

    private func focus(_ from: Double, _ to: Double, _ track: [Segment]) { focus([track.flatMap(\.points).filter { $0.t >= from && $0.t <= to }.map { .init(latitude: $0.lat, longitude: $0.lon) }]) }

    private func focus(_ l: [[CLLocationCoordinate2D]]) {
        let r = l.joined().reduce(MKMapRect.null) { $0.union(MKMapRect(origin: MKMapPoint($1), size: .init(width: 1, height: 1))) }
        MapStage.shared.focus(r)
        // Tam boydaki kart haritayı örter.
        Nav.shared.show()
    }

    // MARK: Paylaşma ve fotoğraf

    private var photoButton: some View { Button("Fotoğraflar", systemImage: "photo") { Task { await loadPhotos() } } }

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
        .disabled(flow == nil)
    }

    private func export(hidden: Bool) {
        guard let track = flow?.track, let d = LogStore.date(day) else { return }
        do {
            let t = hidden ? Privacy.strip(track, places: data.places) : track, n = hidden ? Privacy.strip(notes, places: data.places) : notes
            share = Shared(urls: [try LogStore.shareFile(day: d, track: t, notes: n, suffix: hidden ? "-gizli" : "")])
        } catch { self.error = error.localizedDescription }
    }

    private func loadPhotos() async {
        photoState = "Fotoğraflar aranıyor…"
        guard let p = await DayPhotos.load(from: range.from, to: range.to, track: flow?.track ?? []) else {
            photoState = "Fotoğraf izni kapalı; iPhone Ayarları'ndan açabilirsiniz."
            return
        }
        photos = p
        photoState = p.isEmpty ? "Bu güne ait fotoğraf yok." : "\(p.count) fotoğraf haritada."
    }
}

private func dayEnds(_ i: DayItem) -> [CLLocationCoordinate2D] {
    [.init(latitude: i.start.lat, longitude: i.start.lon), .init(latitude: i.end.lat, longitude: i.end.lon)]
}

/// Uçuş boşluğunda aradaki nokta yoktur: uçlar birleştirilir.
private func dayLines(_ i: DayItem, _ track: [Segment]) -> [[CLLocationCoordinate2D]] {
    let l = track.lines(from: i.from, to: i.to)
    return l.isEmpty ? [dayEnds(i)] : l
}

/// Günün haritası. Süren günde birkaç saniyede bir yenilenir; ayrı durur ki
/// liste onunla birlikte yeniden kurulmasın.
private struct DayStage: ViewModifier {
    let day: String
    let live: Bool
    let items: [DayItem]
    let track: [Segment]?
    let notes: [UserNote]
    let photos: [DayPhoto]
    /// İz uzadı.
    let tick: () -> Void
    let tap: (String) -> Void
    @Environment(Recorder.self) private var recorder
    private var data: AppData { .shared }

    func body(content: Content) -> some View {
        content.stage(scene).onChange(of: live ? recorder.drawn : 0) { tick() }
    }

    private var scene: MapScene {
        let names = data.places.map { "\($0.name)\($0.lat)\($0.lon)" }
        let look = items.map { "\(Int($0.from))\($0.kind)\($0.start.lat)\($0.start.lon)" }.joined() + "|\(data.districts != nil)|\(notes.map(\.title))|\(photos.count)|\(names)"
        var s = MapScene(key: "gun-\(day)-\(look.hashValue)", fitKey: "gun-\(day)-\(track != nil)")
        if live {
            s.key = "canli-\(recorder.drawn)-\(recorder.showsRaw)-\(recorder.guide?.id.uuidString ?? "")-\(look.hashValue)"
            s.fitKey = "canli"
            s.user = true
            s.fit = .user
            if let g = recorder.guide {
                s.lines.append(.init(id: "rota-\(g.id)", parts: [g.follower.line.flatMap { [$0.lat, $0.lon] }], paint: .own(.systemOrange), size: .guide, alpha: 0.75))
            }
        } else if track == nil { s.fit = .none }
        // Süren günde bitmiş parçalar yeniden çizilmez, yalnızca izin sonu uzar.
        let track = track ?? []
        /// Uydunun olmadığı yerde yol tahmindir: aynı renkte ama soluk çizilir.
        func add(_ id: String, _ l: (sure: [[Double]], guessed: [[Double]]), _ paint: MapScene.Paint) {
            if !l.sure.isEmpty { s.lines.append(.init(id: id, parts: Tracks(l.sure), paint: paint)) }
            if !l.guessed.isEmpty { s.lines.append(.init(id: id + "-tahmin", parts: Tracks(l.guessed), paint: paint, alpha: 0.4)) }
        }
        for i in live ? Array(items.dropLast()) : items {
            switch i.kind {
            case .trip(let m):
                let id = "\(day)-\(i.from)-\(i.to)-\(m.rawValue)-\(i.start.lat)-\(i.end.lat)-\(i.end.lon)", l = track.drawn(from: i.from, to: i.to)
                if m == .flight || l.sure.isEmpty && l.guessed.isEmpty {
                    s.lines.append(.init(id: id, parts: Tracks(dayLines(i, track).flat), paint: .mode(UIColor(m.color)), arc: m == .flight))
                } else { add(id, l, .mode(UIColor(m.color))) }
            case .gap:
                s.lines.append(.init(id: "\(day)-\(i.from)-bos-\(i.start.lat)-\(i.end.lat)-\(i.end.lon)", parts: Tracks([dayEnds(i)].flat), paint: .own(.systemGray), size: .gap, dashed: true))
            case .stay:
                s.pins.append(.init(id: "duruş-\(i.id)", lat: i.start.lat, lon: i.start.lon, title: data.name(at: i.start.lat, i.start.lon).components(separatedBy: ", ")[0]))
            }
        }
        if live {
            var paint = MapScene.Paint.main, mode = ""
            if case .trip(let m) = items.last?.kind { paint = .mode(UIColor(m.color)); mode = m.rawValue }
            add("bugun-\(recorder.drawn)-\(items.last?.from ?? 0)-\(mode)", (recorder.drawn > 0 ? recorder.today : track).drawn(from: items.last?.from ?? 0, to: .infinity), paint)
            if recorder.showsRaw {
                // Her ölçüm kısa bir çizgidir: binlerce ayrı daireden hafiftir.
                let raw = recorder.rawToday.suffix(1500).map { [$0.lat, $0.lon, $0.lat + 0.000004, $0.lon] }
                s.lines.append(.init(id: "ham-\(recorder.drawn)", parts: Tracks(raw), paint: .own(.systemRed), size: .exact(5), alpha: 0.6))
            }
        }
        s.pins += notes.map { .init(id: "not-\($0.id)", lat: $0.lat, lon: $0.lon, title: $0.title, mark: .note) }
        s.pins += photos.map { .init(id: "foto-\($0.id)", lat: $0.lat, lon: $0.lon, mark: .photo($0)) }
        s.onTap = tap
        return s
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
