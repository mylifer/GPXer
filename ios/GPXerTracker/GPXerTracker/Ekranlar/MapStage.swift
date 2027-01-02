import MapKit
import OSLog
import SwiftUI
import TrackerCore

/// Kartın arkasındaki tek haritada ne görüneceği. Her ekran kendi sahnesini
/// verir; harita bir tanedir, ekran değişince yeniden kurulmaz.
struct MapScene {
    /// Çizginin rengi. Kullanıcının seçtiği renkler çizerken karışır (`LineLook`).
    enum Paint { case main, computer, passport, mode(UIColor), own(UIColor) }

    /// Çizginin kalınlığı: `line` ayardaki kalınlık ve stil, `many` çok sayıda izden biri,
    /// `guide` izin altındaki rota, `gap` kayıt olmayan yer.
    enum Size { case line, many, guide, gap, exact(Double) }

    struct Line {
        /// Değişmeyen çizgi yeniden kurulmaz.
        var id: String
        /// Parça → [enlem, boylam, enlem, boylam…]; kayıtlar sıkı durur, çizilirken açılır.
        var parts: Tracks
        var paint = Paint.main
        var size = Size.line
        var dashed = false
        /// Uçuş: dünyanın eğriliğini izler.
        var arc = false
        var alpha: CGFloat = 1
        /// İz değil, tek tek yerler: her parça bir noktadır.
        var dots = false
        /// Altına çizilen bilgisayar izleri. Aynı katmandadırlar: harita her katman
        /// için ekran boyu ayrı resim tutar.
        var under: Tracks?

        /// Çok iz ya da çok nokta: hepsini her karede çizdirmek haritayı kasar,
        /// `TrackIndex` ile kare kare çizilir.
        var heavy: Bool {
            #if targetEnvironment(simulator)
            if UserDefaults.standard.bool(forKey: "eskiCizim") { return false }
            #endif
            let low = under ?? Tracks()
            return !dashed && !arc && (dots || parts.count + low.count > 60 || parts.values + low.values > 20_000)
        }

        /// Yerler nokta nokta: iki metrelik çizgi, yuvarlak uçlarıyla nokta görünür.
        static func dots(_ id: String, _ at: [(lat: Double, lon: Double)], color: UIColor) -> Line {
            Line(id: id, parts: Tracks(at.map { [$0.lat, $0.lon, $0.lat + 0.00002, $0.lon] }), paint: .own(color), size: .exact(9), dots: true)
        }

        /// Çok sayıda iz: ince ve yarı saydam, üst üste gelen yollar koyulaşır.
        static func tracks(_ id: String, _ parts: Tracks, paint: Paint = .main, thin: Bool? = nil) -> Line {
            thin ?? (parts.count > 60) ? Line(id: id, parts: parts, paint: paint, size: .many, alpha: 0.7) : Line(id: id, parts: parts, paint: paint)
        }
    }

    enum Mark { case stop, end, note, photo(DayPhoto) }

    struct Pin: Identifiable {
        var id: String
        var lat: Double
        var lon: Double
        var title = ""
        var mark = Mark.stop
    }

    struct Regions {
        var id: String
        var areas: Districts
        var seen: Set<String>
        /// Yalnızca gezilenlere yakınlaşılır (dünya haritası).
        var onlySeen: Bool
    }

    /// Keşif haritası: gezilmeyen yerler sislidir.
    struct Fog { var id: String; var map: Explored }

    static func box(south: Double, west: Double, north: Double, east: Double) -> MKMapRect {
        let a = MKMapPoint(.init(latitude: north, longitude: west)), b = MKMapPoint(.init(latitude: south, longitude: east))
        return MKMapRect(x: a.x, y: a.y, width: b.x - a.x, height: b.y - a.y)
    }

    enum Fit: Equatable { case user, content, box(MKMapRect), none

        static func == (a: Fit, b: Fit) -> Bool {
            switch (a, b) {
            case (.user, .user), (.content, .content), (.none, .none): true
            case (.box(let x), .box(let y)): MKMapRectEqualToRect(x, y)
            default: false
            }
        }
    }

    /// Değişince harita yeniden çizilir.
    var key: String
    var lines: [Line] = []
    var pins: [Pin] = []
    var regions: Regions?
    var fog: Fog?
    var user = false
    var fit = Fit.content
    /// Değişince görünüm yeniden ortalanır; aynı kalırsa kullanıcının bıraktığı yerde durur.
    var fitKey = ""
    /// Seçimden bağımsız uydu görüntüsü (Pasaport).
    var satellite = false
    var onTap: ((String) -> Void)?
}

enum MapLook: String, CaseIterable {
    case plain, satellite
    var title: String { self == .plain ? "Standart" : "Uydu" }
    var icon: String { self == .plain ? "map" : "globe.europe.africa" }
}

@MainActor @Observable
final class MapStage {
    static let shared = MapStage()

    private(set) var scene = MapScene(key: "", user: true, fit: .user, fitKey: "ilk")
    var look = MapLook(rawValue: UserDefaults.standard.string(forKey: "haritaGorunumu") ?? "") ?? .plain {
        didSet { UserDefaults.standard.set(look.rawValue, forKey: "haritaGorunumu") }
    }
    var lineLook = LineLook.saved { didSet { lineLook.save() } }
    var satelliteNow: Bool { look == .satellite || scene.satellite }
    /// Artınca kullanıcının yerine gidilir.
    private(set) var locate = 0
    /// Uygulama arkadayken harita bellekten kalkar; dönünce aynı yer açılır.
    @ObservationIgnored fileprivate var last: Left?
    /// Kullanıcının eliyle taşıdığı harita kalkarken nereye bakıyordu, hangi ekranınkiydi.
    fileprivate struct Left { let camera: MKMapCamera; let fitKey: String; let follow: Bool }
    /// Açılış canlandırmasının noktası haritadaki yere konar.
    @ObservationIgnored weak var map: MKMapView?
    @ObservationIgnored private var owner: UUID?

    private init() {}

    /// `focus` ile bakılan yer: ekran yeni bir yer isteyene dek, çizgiler yenilenirken korunur.
    @ObservationIgnored private var focused: String?

    func claim(_ id: UUID, _ s: MapScene) { owner = id; focused = nil; scene = s }
    func update(_ id: UUID, _ s: MapScene) {
        guard owner == id else { return }
        var s = s
        if s.fitKey == focused { s.fit = scene.fit; s.fitKey = scene.fitKey } else { focused = nil }
        scene = s
    }
    func goToUser() { locate += 1 }

    /// Saat Kaydırıcısı'nın noktası; nil kaldırır. SwiftUI'dan geçmez: parmak
    /// oynadıkça yalnızca işaretin yeri değişir, harita yeniden çizilmez.
    func probe(_ at: CLLocationCoordinate2D?) { if let m = map { (m.delegate as? StageMap.Coordinator)?.probe(at, on: m) } }

    /// Haritadaki izlerin hazır dizinlerinin bellekteki yeri (MB).
    var indexSize: Int { (map?.overlays ?? []).compactMap { $0 as? TracksOverlay }.flatMap(\.source).reduce(0) { $0 + $1.bytes } / 1_048_576 }

    /// Tek yere (yolculuk, duruş) yakınlaşır.
    func focus(_ r: MKMapRect) {
        var s = scene
        if focused == nil { focused = s.fitKey }
        s.fit = .box(r)
        s.fitKey = UUID().uuidString
        scene = s
    }
}

private struct StageScene: ViewModifier {
    let scene: MapScene
    @State private var id = UUID()

    func body(content: Content) -> some View {
        content
            .onAppear { MapStage.shared.claim(id, scene) }
            .onChange(of: scene.key + "|" + scene.fitKey) { MapStage.shared.update(id, scene) }
    }
}

extension View {
    /// Bu ekran öndeyken arkadaki haritada görünecekler.
    func stage(_ s: MapScene) -> some View { modifier(StageScene(scene: s)) }
}

extension [[CLLocationCoordinate2D]] {
    var flat: [[Double]] { map { $0.flatMap { [$0.latitude, $0.longitude] } } }
}

extension [Segment] {
    var flat: [[Double]] { filter { $0.points.count > 1 }.map { $0.points.flatMap { [$0.lat, $0.lon] } } }
}

/// Binlerce iz de çizilebilsin diye SwiftUI haritası yerine MapKit.
struct StageMap: UIViewRepresentable {
    let scene: MapScene
    let satellite: Bool
    let look: LineLook
    /// Kartın örttüğü alt yükseklik.
    let bottom: CGFloat
    let locate: Int

    func makeCoordinator() -> Coordinator { Coordinator() }

    func makeUIView(context: Context) -> Canvas {
        let m = Canvas()
        MapStage.shared.map = m
        m.delegate = context.coordinator
        m.showsCompass = false
        m.isPitchEnabled = false
        let hold = UILongPressGestureRecognizer(target: context.coordinator, action: #selector(Coordinator.held))
        m.addGestureRecognizer(hold)
        context.coordinator.left = MapStage.shared.last
        // Konum düğmesine eskiden basılmış olması haritayı yeniden götürmesin.
        context.coordinator.locate = locate
        return m
    }

    func updateUIView(_ m: Canvas, context: Context) {
        let c = context.coordinator
        // Boyu belli olmayan haritada yer ortalanamaz.
        m.onSize = { [weak m] in if let m { c.show(self, on: m) } }
        if m.bounds.width > 0 { c.show(self, on: m) }
    }

    final class Canvas: MKMapView {
        /// Bellekte duran harita sayısı: arkaya geçince sıfır olmalı.
        nonisolated(unsafe) private(set) static var alive = 0
        var onSize: (() -> Void)?
        private var size = CGSize.zero
        override init(frame: CGRect) { super.init(frame: frame); Self.alive += 1 }
        required init?(coder: NSCoder) { nil }
        deinit { Self.alive -= 1 }
        override func layoutSubviews() {
            super.layoutSubviews()
            guard bounds.size != size, bounds.width > 0 else { return }
            size = bounds.size
            onSize?()
        }
    }

    static func dismantleUIView(_ m: Canvas, coordinator: Coordinator) {
        m.onSize = nil
        MapStage.shared.last = coordinator.leaving(m)
        coordinator.stop()
        m.delegate = nil
        m.showsUserLocation = false
        m.removeOverlays(m.overlays)
        m.removeAnnotations(m.annotations)
    }

    @MainActor final class Coordinator: NSObject, MKMapViewDelegate {
        /// Hazırlanan ama haritaya henüz konmamış dizinler (altta kalan önce). Konunca
        /// yalnızca katman tutar: ekrandan kalkan izler bellekte de kalmaz.
        private var ready: [String: [TrackIndex]] = [:]
        private var building: Task<Void, Never>?
        /// Dizin hazırlanırken istenen ortalama.
        private var fitLater: MapScene?
        private struct Style { var color: UIColor; var width: CGFloat; var dash: [NSNumber]?; var fill: UIColor? }

        /// Arkaya geçerken kalkan haritadan devralınan.
        fileprivate var left: MapStage.Left?
        private var key: String?
        private var fitKey: String?
        private var satellite: Bool?
        private var look = LineLook()
        private var bottom: CGFloat = 0
        fileprivate var locate = 0
        private var follow = false
        /// Kullanıcı haritayı eliyle taşıdı: kart boy değiştirince yeniden ortalanmaz.
        private var moved = false
        private var drawn: [String: [MKOverlay]] = [:]
        private var styles: [ObjectIdentifier: Style] = [:]
        private var tap: ((String) -> Void)?

        /// Apple'ın haritasında olmayabilen yollar: çizginin altında, yalnızca bakılan yer kadar.
        private struct Ground { var line: MKMultiPolyline?; var box: MKMapRect; var key: String; var mark: Int }
        private var ground: Ground?
        private var laying: Task<Void, Never>?
        /// Altına yol çizilecek izler; `index` binlerce izin hazır dizinidir.
        private var paths: (key: String, lines: [Tracks], index: [TrackIndex]) = ("", [], [])

        /// Yalnızca kullanıcının taşıdığı yer saklanır; ötekiler dönünce yeniden
        /// ortalanır. Hiç ortalanmamış harita eskiden başka bir ülkede kalıyordu.
        fileprivate func leaving(_ m: MKMapView) -> MapStage.Left? {
            guard moved || Self.testing, let fitKey, let c = m.camera.copy() as? MKMapCamera,
                  c.centerCoordinateDistance > 50, CLLocationCoordinate2DIsValid(c.centerCoordinate) else { return nil }
            return .init(camera: c, fitKey: fitKey, follow: follow)
        }

        #if targetEnvironment(simulator)
        /// `-tasindi YES`: harita elle taşınmış sayılır.
        private static var testing: Bool { UserDefaults.standard.bool(forKey: "tasindi") }
        #else
        private static let testing = false
        #endif

        func stop() { building?.cancel(); laying?.cancel(); ready = [:]; styles = [:]; drawn = [:]; ground = nil; paths = ("", [], []); tap = nil }

        func show(_ v: StageMap, on m: MKMapView) {
            if satellite != v.satellite {
                satellite = v.satellite
                // Dükkân ve durak simgeleri izle karışmasın.
                if v.satellite {
                    let c = MKHybridMapConfiguration(elevationStyle: .flat)
                    c.pointOfInterestFilter = .excludingAll
                    m.preferredConfiguration = c
                } else {
                    let c = MKStandardMapConfiguration(elevationStyle: .flat, emphasisStyle: .muted)
                    c.pointOfInterestFilter = .excludingAll
                    m.preferredConfiguration = c
                }
                lay(on: m)
            }
            let s = v.scene
            tap = s.onTap
            let resized = bottom != v.bottom
            if resized {
                bottom = v.bottom
                m.layoutMargins = UIEdgeInsets(top: 0, left: 0, bottom: v.bottom, right: 0)
            }
            if m.showsUserLocation != s.user { m.showsUserLocation = s.user }
            let repaint = look != v.look
            if repaint { look = v.look; strip(m) }
            if repaint || key != s.key {
                key = s.key
                draw(s, on: m)
            }
            if fitKey != s.fitKey {
                let first = fitKey == nil
                fitKey = s.fitKey
                // Arkadan dönüşte kullanıcının bıraktığı yer korunur; o arada başka
                // ekran açıldıysa onun yerine gidilir.
                if let l = left, l.fitKey == s.fitKey {
                    m.camera = l.camera
                    follow = l.follow
                    moved = true
                } else { place(s, on: m, animated: !first) }
                left = nil
            } else if resized, !moved { place(s, on: m, animated: true) }
            if locate != v.locate { locate = v.locate; follow = true; moved = true; center(m, animated: true) }
        }

        /// Çizgi ayarı değişti: çizgiler kalkar, yeniden boyanır. Binlerce izin hazır
        /// dizini saklanır, yeniden kurulmaz.
        private func strip(_ m: MKMapView) {
            for (id, o) in drawn where !id.hasPrefix("bolge-") {
                if let t = o.first as? TracksOverlay { ready[id] = t.source }
                m.removeOverlays(o)
                for x in o { styles[ObjectIdentifier(x)] = nil }
                drawn[id] = nil
            }
        }

        private func draw(_ s: MapScene, on m: MKMapView) {
            building?.cancel()
            building = nil
            // Önceki dizin bitmeden sahne değişti: ortalama isteği unutulmaz.
            let owed = fitLater != nil
            fitLater = nil
            let missing = s.lines.filter { l in drawn[l.id] == nil && ready[l.id] == nil && l.heavy }
            guard missing.isEmpty else {
                // Binlerce iz arka planda hazırlanır; o arada ekrandaki çizgiler durur.
                building = Task { [weak self, weak m] in
                    let new = await Task.detached(priority: .userInitiated) { missing.map { l -> (String, [TrackIndex]) in
                        guard let u = l.under else { return (l.id, [TrackIndex(l.parts)]) }
                        return (l.id, [TrackIndex(u), TrackIndex(l.parts)])
                    } }.value
                    guard let self, let m, !Task.isCancelled else { return }
                    ready = Dictionary(new) { $1 }
                    building = nil
                    put(s, on: m)
                    if let f = fitLater { fitLater = nil; fit(f, on: m, animated: true) }
                }
                if owed { fitLater = s }
                return put(s, on: m, waiting: Set(missing.map(\.id)))
            }
            put(s, on: m)
            if owed { fit(s, on: m, animated: true) }
        }

        /// Basılı tutulan yer: "buraya ne zaman geldim?" Uzaktan bakarken parmağın
        /// altı geniştir, çevre de ona göre başlar.
        @objc func held(_ g: UILongPressGestureRecognizer) {
            guard g.state == .began, let m = g.view as? MKMapView else { return }
            let p = g.location(in: m), c = m.convert(p, toCoordinateFrom: m), side = m.convert(CGPoint(x: p.x + 22, y: p.y), toCoordinateFrom: m)
            guard CLLocationCoordinate2DIsValid(c) else { return }
            let finger = meters(c.latitude, c.longitude, side.latitude, side.longitude)
            UIImpactFeedbackGenerator(style: .medium).impactOccurred()
            Nav.shared.open(Spot(lat: c.latitude, lon: c.longitude, radius: Spot.sizes.first { $0 >= finger } ?? Spot.sizes.last!))
        }

        /// - Parameter waiting: dizini henüz hazır olmayan çizgiler
        private func put(_ s: MapScene, on m: MKMapView, waiting: Set<String> = []) {
            var keep: [String: [MKOverlay]] = [:]
            if let r = s.regions {
                keep["bolge-" + r.id] = drawn["bolge-" + r.id] ?? paint(r)
            }
            if let f = s.fog { keep["sis-" + f.id] = drawn["sis-" + f.id] ?? [FogOverlay(f.map, color: Self.fogColor.resolvedColor(with: m.traitCollection).cgColor)] }
            for l in s.lines where !waiting.contains(l.id) { keep[l.id] = drawn[l.id] ?? build(l, dark: m.traitCollection) }
            if !waiting.isEmpty { for (id, o) in drawn where o.contains(where: { $0 is TracksOverlay }) { keep[id] = o } }
            for (id, o) in drawn where keep[id] == nil {
                m.removeOverlays(o)
                for x in o { styles[ObjectIdentifier(x)] = nil }
            }
            let order = (s.regions.map { ["bolge-" + $0.id] } ?? []) + s.lines.map(\.id) + (s.fog.map { ["sis-" + $0.id] } ?? [])
            for id in order where drawn[id] == nil { m.addOverlays(keep[id] ?? [], level: .aboveRoads) }
            drawn = keep
            ready = [:]
            pave(s, on: m)

            let old = m.annotations.compactMap { $0 as? PinPoint }, wanted = Dictionary(s.pins.map { ("\($0.id)|\($0.title)|\($0.lat)|\($0.lon)", $0) }, uniquingKeysWith: { a, _ in a })
            m.removeAnnotations(old.filter { wanted[$0.key] == nil })
            let have = Set(old.map(\.key))
            for (k, p) in wanted where !have.contains(k) {
                m.addAnnotation(PinPoint(p, key: k, label: false))
                if !p.title.isEmpty { m.addAnnotation(PinPoint(p, key: k, label: true)) }
            }
        }

        // MARK: Çizginin altındaki yollar

        /// Sokakların görünmediği uzaklıkta (ekranın eni, m) yol eklenmez.
        private static let streets = 2500.0
        /// Apple'ın sokaklarının rengi: eklenen yol haritanın kendi yolu gibi durur.
        private static let asphalt = UIColor { $0.userInterfaceStyle == .dark ? UIColor(red: 74 / 255, green: 86 / 255, blue: 110 / 255, alpha: 1) : .white }

        private func pave(_ s: MapScene, on m: MKMapView) {
            paths = ("", [], [])
            if s.regions == nil, s.fog == nil {
                for l in s.lines where !l.dashed && !l.arc && !l.dots {
                    if case .exact = l.size { continue }
                    paths.key += l.id + "|"
                    if let t = drawn[l.id]?.first as? TracksOverlay { paths.index += t.source } else if !l.heavy { paths.lines += [l.under, l.parts].compactMap { $0 } }
                }
            }
            lay(on: m)
        }

        /// Çizginin geçtiği ve kestiği yolları haritaya ekler: yeni açılan yol Apple'ın
        /// haritasında yoksa iz boşlukta duruyordu. Yakındayken, ekran kadar yere bakılır.
        private func lay(on m: MKMapView) {
            laying?.cancel()
            let r = m.visibleMapRect, unit = MKMapPointsPerMeterAtLatitude(m.centerCoordinate.latitude), wide = r.width / unit
            guard satellite == false, !(paths.lines.isEmpty && paths.index.isEmpty), m.bounds.width > 0, wide > 0, wide <= Self.streets, let roads = Roads.ground else {
                if let o = ground?.line { m.removeOverlay(o); styles[ObjectIdentifier(o)] = nil }
                ground = nil
                return
            }
            // Bir sokak yaklaşık 9 metredir.
            let width = min(16, max(2, 9 * m.bounds.width / wide)), key = paths.key + "\(m.traitCollection.userInterfaceStyle.rawValue)"
            if let o = ground?.line {
                styles[ObjectIdentifier(o)]?.width = width
                (m.renderer(for: o) as? MKMultiPolylineRenderer)?.lineWidth = width
            }
            if let g = ground, g.key == key, g.box.contains(r) { return }
            let box = r.insetBy(dx: -r.width / 2, dy: -r.height / 4), paths = paths
            laying = Task { [weak self, weak m] in
                let found = await Task.detached(priority: .utility) { () -> [[Double]] in
                    let a = MKMapPoint(x: box.minX, y: box.maxY).coordinate, b = MKMapPoint(x: box.maxX, y: box.minY).coordinate
                    var lines = paths.lines.flatMap { $0.filter { $0.count >= 4 } }
                    for i in paths.index {
                        lines += i.strokes(x: box.minX, y: box.minY, width: box.width, height: box.height, scale: 0.02, margin: 0).map { $0.flatMap(TrackIndex.place) }
                    }
                    return roads.ways(near: lines, south: a.latitude, west: a.longitude, north: b.latitude, east: b.longitude)
                }.value
                guard let self, let m, !Task.isCancelled else { return }
                lay(found, box, key, width, on: m)
            }
        }

        private func lay(_ found: [[Double]], _ box: MKMapRect, _ key: String, _ width: CGFloat, on m: MKMapView) {
            let mark = found.hashValue, old = ground
            ground = Ground(line: old?.line, box: box, key: key, mark: mark)
            guard mark != old?.mark || key.last != old?.key.last else { return }
            if let o = old?.line { m.removeOverlay(o); styles[ObjectIdentifier(o)] = nil }
            ground?.line = nil
            guard !found.isEmpty else { return }
            let o = MKMultiPolyline(found.map { a in
                let c = stride(from: 0, to: a.count - 1, by: 2).map { CLLocationCoordinate2D(latitude: a[$0], longitude: a[$0 + 1]) }
                return MKPolyline(coordinates: c, count: c.count)
            })
            styles[ObjectIdentifier(o)] = Style(color: Self.asphalt.resolvedColor(with: m.traitCollection), width: width)
            ground?.line = o
            m.insertOverlay(o, at: 0, level: .aboveRoads)
        }

        func mapView(_ m: MKMapView, regionDidChangeAnimated animated: Bool) { lay(on: m) }

        private func build(_ l: MapScene.Line, dark: UITraitCollection) -> [MKOverlay] {
            if l.heavy, let i = ready[l.id] {
                // Çizim başka iş parçacığındadır: renk burada kesinleşir.
                var layers: [TracksOverlay.Layer] = []
                for (index, paint) in zip(i, l.under == nil ? [l.paint] : [.computer, l.paint]) where !index.isEmpty {
                    layers.append(.init(index: index, color: look.color(paint).resolvedColor(with: dark).cgColor))
                }
                // Işıltı ve kesik burada çizilmez: binlerce izde lekelenir ve telefonu yorar.
                let p = passes(l, .clear), edge = p.count > 1 && (l.dots || look.style == .edged) ? CGFloat(p[0].width) : nil
                return layers.isEmpty ? [] : [TracksOverlay(i, layers, width: p[p.count - 1].width, alpha: l.alpha, edge: edge)]
            }
            if let u = l.under {
                var low = l, high = l
                low.parts = u
                low.paint = .computer
                low.under = nil
                high.under = nil
                return build(low, dark: dark) + build(high, dark: dark)
            }
            let strokes = passes(l, look.color(l.paint).withAlphaComponent(l.alpha))
            if let p = strokes.last, !p.dash.isEmpty, !l.arc {
                let paths = l.parts.map(DashPath.init).filter { !$0.isEmpty }
                return paths.isEmpty ? [] : [DashOverlay(paths, color: p.color.resolvedColor(with: dark).cgColor, width: p.width, dash: p.dash)]
            }
            let lines = l.parts.filter { $0.count >= 4 }.map { a -> MKPolyline in
                var c: [CLLocationCoordinate2D] = []
                c.reserveCapacity(a.count / 2)
                for i in stride(from: 0, to: a.count - 1, by: 2) { c.append(.init(latitude: a[i], longitude: a[i + 1])) }
                return l.arc ? MKGeodesicPolyline(coordinates: c, count: c.count) : MKPolyline(coordinates: c, count: c.count)
            }
            guard !lines.isEmpty else { return [] }
            return strokes.map { p -> MKOverlay in
                let o = MKMultiPolyline(lines)
                styles[ObjectIdentifier(o)] = Style(color: p.color, width: p.width, dash: l.dashed ? [2, 9] : nil)
                return o
            }
        }

        /// Çizginin geçişleri, alttaki önce.
        private func passes(_ l: MapScene.Line, _ color: UIColor) -> [LineLook.Pass] {
            switch l.size {
            case .line: look.passes(color)
            case .many: [.init(color: color, width: look.many)]
            case .guide: [LineLook.edge(look.width + 4), .init(color: color, width: look.width + 4)]
            case .gap: [.init(color: color, width: min(4, look.width))]
            case .exact(let w): l.dots ? [LineLook.edge(w), .init(color: color, width: w)] : [.init(color: color, width: w)]
            }
        }

        private static let fogColor = UIColor { $0.userInterfaceStyle == .dark ? UIColor(white: 0, alpha: 0.62) : UIColor(white: 0.32, alpha: 0.55) }

        private func paint(_ r: MapScene.Regions) -> [MKOverlay] {
            var on: [MKPolygon] = [], off: [MKPolygon] = []
            for a in r.areas.all {
                let p = a.polys.map(Self.polygon)
                if r.seen.contains(a.key) { on += p } else { off += p }
            }
            let rest = MKMultiPolygon(off), painted = MKMultiPolygon(on)
            styles[ObjectIdentifier(rest)] = Style(color: .systemGray.withAlphaComponent(0.6), width: 0.4, fill: .systemGray.withAlphaComponent(0.08))
            styles[ObjectIdentifier(painted)] = Style(color: .systemGreen, width: 0.8, fill: .systemGreen.withAlphaComponent(0.55))
            return [rest, painted]
        }

        private static func polygon(_ rings: [[(Double, Double)]]) -> MKPolygon {
            func points(_ r: [(Double, Double)]) -> [CLLocationCoordinate2D] { r.map { .init(latitude: $0.1, longitude: $0.0) } }
            let outer = points(rings.first ?? [])
            let holes = rings.dropFirst().map { r -> MKPolygon in let c = points(r); return MKPolygon(coordinates: c, count: c.count) }
            return MKPolygon(coordinates: outer, count: outer.count, interiorPolygons: Array(holes))
        }

        // MARK: Görünüm

        /// Çizgileri hazırlanan sahne, hazır olunca ortalanır.
        private func place(_ s: MapScene, on m: MKMapView, animated: Bool) {
            if building != nil, s.fit == .content { fitLater = s } else { fitLater = nil; fit(s, on: m, animated: animated) }
        }

        private func fit(_ s: MapScene, on m: MKMapView, animated: Bool) {
            follow = false
            moved = false
            switch s.fit {
            case .none: return
            case .user:
                follow = true
                center(m, animated: animated)
            case .box(let r): see(r, on: m, animated: animated)
            case .content:
                var box = MKMapRect.null
                if let r = s.regions {
                    let o = drawn["bolge-" + r.id] ?? []
                    box = (r.onlySeen ? o.suffix(1) : o[...]).reduce(box) { ($1 as? MKMultiPolygon)?.polygons.isEmpty == true ? $0 : $0.union($1.boundingMapRect) }
                }
                for l in s.lines { box = (drawn[l.id] ?? []).reduce(box) { $0.union($1.boundingMapRect) } }
                for p in s.pins { box = box.union(MKMapRect(origin: MKMapPoint(.init(latitude: p.lat, longitude: p.lon)), size: .init(width: 1, height: 1))) }
                if box.isNull { if s.user { follow = true; center(m, animated: animated) } } else { see(box, on: m, animated: animated) }
            }
        }

        private func see(_ r: MKMapRect, on m: MKMapView, animated: Bool) {
            // Kartın örttüğü yer `layoutMargins` ile zaten düşülür.
            // Tek noktaya sokak düzeyinde bakılır.
            let small = 800 * MKMapPointsPerMeterAtLatitude(r.origin.coordinate.latitude)
            let box = r.insetBy(dx: min(0, (r.width - small) / 2), dy: min(0, (r.height - small) / 2))
            m.setVisibleMapRect(box, edgePadding: UIEdgeInsets(top: 18, left: 30, bottom: 26, right: 48), animated: animated)
        }

        private func center(_ m: MKMapView, animated: Bool) {
            // Harita konumu birkaç saniye sonra öğrenir: o ana dek kaydın son bildiği yere bakılır.
            guard let c = m.userLocation.location?.coordinate ?? Recorder.shared.here.map({ CLLocationCoordinate2D(latitude: $0.lat, longitude: $0.lon) }) else { return }
            let half = 700 * MKMapPointsPerMeterAtLatitude(c.latitude), p = MKMapPoint(c)
            see(MKMapRect(x: p.x - half, y: p.y - half, width: 2 * half, height: 2 * half), on: m, animated: animated)
        }

        private var probed: MKPointAnnotation?
        /// Nokta ekranda görünmediği için değiştirilen görünüm; parmak kalkınca geri gelir.
        private var before: (camera: MKMapCamera, follow: Bool, moved: Bool)?

        fileprivate func probe(_ at: CLLocationCoordinate2D?, on m: MKMapView) {
            guard let at else {
                if let p = probed { m.removeAnnotation(p); probed = nil }
                if let b = before {
                    before = nil
                    follow = b.follow
                    moved = b.moved
                    m.setCamera(b.camera, animated: true)
                }
                return
            }
            if let p = probed { p.coordinate = at } else {
                let p = MKPointAnnotation(coordinate: at)
                probed = p
                m.addAnnotation(p)
            }
            guard before == nil else { return }
            let p = m.convert(at, toPointTo: m), view = CGRect(x: 0, y: m.safeAreaInsets.top, width: m.bounds.width, height: m.bounds.height - bottom - m.safeAreaInsets.top).insetBy(dx: 16, dy: 16)
            guard !view.contains(p), let c = m.camera.copy() as? MKMapCamera else { return }
            // Günün tamamı bir kez gösterilir: nokta gezerken harita kaymaz, yeni kareler istenmez.
            let box = drawn.filter { !$0.key.hasPrefix("rota-") }.values.joined().reduce(MKMapRect.null) { $0.union($1.boundingMapRect) }
            guard !box.isNull else { return }
            before = (c, follow, moved)
            follow = false
            moved = true
            see(box, on: m, animated: true)
        }

        func mapView(_ m: MKMapView, didUpdate u: MKUserLocation) {
            #if targetEnvironment(simulator)
            if UserDefaults.standard.double(forKey: "uyut") > 0 {
                Logger(subsystem: "gpxer", category: "ekran").notice("harita: konum \(u.location != nil), izliyor \(self.follow), yükseklik \(Int(m.camera.centerCoordinateDistance)) m, orta \(m.centerCoordinate.latitude, privacy: .public)")
            }
            #endif
            guard follow, let l = u.location else { return }
            // Yalnızca ortadan uzaklaşınca: her saniye kaydırma pil ve işlemci yer.
            let at = m.convert(l.coordinate, toPointTo: m), view = m.bounds.insetBy(dx: m.bounds.width * 0.3, dy: 0)
            let mid = (m.bounds.height - bottom + m.safeAreaInsets.top) / 2
            if !view.contains(at) || abs(at.y - mid) > 90 { center(m, animated: !Splash.shared.covering) }
        }

        func mapView(_ m: MKMapView, regionWillChangeAnimated animated: Bool) {
            // Parmakla kaydırınca izleme bırakılır.
            let hand = m.subviews.first?.gestureRecognizers?.contains { $0.state == .began || $0.state == .changed } ?? false
            if hand { follow = false; moved = true }
        }

        // MARK: Çizim

        func mapView(_ m: MKMapView, rendererFor o: MKOverlay) -> MKOverlayRenderer {
            if let t = o as? TracksOverlay { return TracksRenderer(t) }
            if let d = o as? DashOverlay { return DashRenderer(d) }
            if let f = o as? FogOverlay { return FogRenderer(f) }
            guard let s = styles[ObjectIdentifier(o)] else { return MKOverlayRenderer(overlay: o) }
            let r: MKOverlayPathRenderer
            switch o {
            case let l as MKMultiPolyline: r = MKMultiPolylineRenderer(multiPolyline: l)
            case let p as MKMultiPolygon: r = MKMultiPolygonRenderer(multiPolygon: p)
            default: return MKOverlayRenderer(overlay: o)
            }
            r.strokeColor = s.color
            r.fillColor = s.fill
            r.lineWidth = s.width
            r.lineDashPattern = s.dash
            r.lineCap = .round
            r.lineJoin = .round
            return r
        }

        func mapView(_ m: MKMapView, viewFor a: MKAnnotation) -> MKAnnotationView? {
            if a === probed {
                let v = m.dequeueReusableAnnotationView(withIdentifier: "saat") ?? ProbeView(annotation: a, reuseIdentifier: "saat")
                v.annotation = a
                return v
            }
            guard let p = a as? PinPoint else { return nil }
            let id = p.label ? "ad" : "isaret"
            let v = m.dequeueReusableAnnotationView(withIdentifier: id) as? PinView ?? PinView(annotation: a, reuseIdentifier: id)
            v.annotation = a
            v.fill(p)
            return v
        }

        func mapView(_ m: MKMapView, didSelect a: MKAnnotation) {
            guard let p = a as? PinPoint else { return }
            m.deselectAnnotation(a, animated: false)
            tap?(p.pin.id)
        }
    }
}

#if targetEnvironment(simulator)
/// Benzetici denemesi (`-kareOlc YES`): iki saniyede bir en uzun kare arası ve
/// işlemci süresi. Haritanın kasıp kasmadığı tahmin edilmez, ölçülür.
@MainActor final class FrameMeter: NSObject {
    static let shared = FrameMeter()
    private var last = 0.0, start = 0.0, worst = 0.0, count = 0, cpu = 0.0

    func run() {
        guard UserDefaults.standard.bool(forKey: "kareOlc"), start == 0 else { return }
        CADisplayLink(target: self, selector: #selector(tick)).add(to: .main, forMode: .common)
    }

    private static func used() -> Double {
        var r = rusage()
        getrusage(RUSAGE_SELF, &r)
        return Double(r.ru_utime.tv_sec + r.ru_stime.tv_sec) + Double(r.ru_utime.tv_usec + r.ru_stime.tv_usec) / 1e6
    }

    @objc private func tick() {
        let now = CACurrentMediaTime()
        if start == 0 { start = now; last = now; cpu = Self.used() }
        worst = max(worst, now - last)
        last = now
        count += 1
        guard now - start > 2 else { return }
        let c = Self.used()
        Logger(subsystem: "gpxer", category: "kare").notice("en uzun \(Int(self.worst * 1000)) ms, \(Int(Double(self.count) / (now - self.start))) kare/sn, işlemci \(Int((c - self.cpu) / (now - self.start) * 100))%")
        start = now; worst = 0; count = 0; cpu = c
    }
}
#endif

/// Binlerce izin tek katmanı. Değişmez: harita onu kendi iş parçacıklarında okur.
private final class TracksOverlay: NSObject, MKOverlay, @unchecked Sendable {
    struct Layer { let index: TrackIndex, color: CGColor }
    /// Altta kalan önce. `source` boş olanları da tutar: ayar değişince yeniden boyanır.
    let source: [TrackIndex], layers: [Layer], width: CGFloat, alpha: CGFloat
    /// Beyaz kenarın kalınlığı.
    let edge: CGFloat?
    let boundingMapRect: MKMapRect
    let coordinate: CLLocationCoordinate2D

    init(_ s: [TrackIndex], _ l: [Layer], width w: CGFloat, alpha a: CGFloat, edge e: CGFloat?) {
        source = s; layers = l; width = w; alpha = a; edge = e
        var box = MKMapRect.null
        for i in l.map(\.index) {
            box = box.union(MKMapRect(x: Double(i.low.x), y: Double(i.low.y), width: Double(max(1, i.high.x - i.low.x)), height: Double(max(1, i.high.y - i.low.y))))
        }
        boundingMapRect = box
        coordinate = MKMapPoint(x: boundingMapRect.midX, y: boundingMapRect.midY).coordinate
    }
}

/// Haritanın istediği kareyi bir kez çizer; kaydırırken hazır kareler kayar,
/// izler yeniden çizilmez.
private final class TracksRenderer: MKOverlayRenderer {
    private let tracks: TracksOverlay

    init(_ t: TracksOverlay) {
        tracks = t
        super.init(overlay: t)
        // Saydamlık katmanın bütününedir: üst üste gelen izler lekelenmez.
        alpha = t.alpha
    }

    override func draw(_ r: MKMapRect, zoomScale z: MKZoomScale, in c: CGContext) {
        let wide = tracks.edge ?? tracks.width, scale = Double(z)
        var layers: [(lines: [[TrackIndex.Point]], color: CGColor)] = []
        for l in tracks.layers {
            let lines = l.index.strokes(x: r.minX, y: r.minY, width: r.width, height: r.height, scale: scale, margin: Double(wide))
            if !lines.isEmpty { layers.append((lines, l.color)) }
        }
        guard !layers.isEmpty else { return }
        // Kare içindeki yer: büyük sayılarla çizince çizgi titrer.
        let from = point(for: r.origin)
        c.translateBy(x: from.x, y: from.y)
        c.setLineCap(.round)
        c.setLineJoin(.round)
        func stroke(_ lines: [[TrackIndex.Point]], _ color: CGColor, _ width: CGFloat) {
            c.setStrokeColor(color)
            c.setLineWidth(width / z)
            for l in lines {
                c.beginPath()
                c.addLines(between: l.map { CGPoint(x: Double($0.x) - r.minX, y: Double($0.y) - r.minY) })
                c.strokePath()
            }
        }
        for l in layers {
            if tracks.edge != nil { stroke(l.lines, CGColor(gray: 1, alpha: 0.85), wide) }
            stroke(l.lines, l.color, tracks.width)
        }
    }
}

/// Kesikli ve noktalı iz. Değişmez: harita onu kendi iş parçacıklarında okur.
private final class DashOverlay: NSObject, MKOverlay, @unchecked Sendable {
    let paths: [DashPath], color: CGColor, width: Double, dash: [Double]
    let boundingMapRect: MKMapRect
    let coordinate: CLLocationCoordinate2D

    init(_ p: [DashPath], color c: CGColor, width w: Double, dash d: [Double]) {
        paths = p; color = c; width = w; dash = d
        let box = p.reduce(MKMapRect.null) { $0.union(MKMapRect(x: $1.low.x, y: $1.low.y, width: max(1, $1.high.x - $1.low.x), height: max(1, $1.high.y - $1.low.y))) }
        boundingMapRect = box
        coordinate = MKMapPoint(x: box.midX, y: box.midY).coordinate
    }
}

/// Karede yalnızca kareden geçen parça kesiklere bölünür.
private final class DashRenderer: MKOverlayRenderer {
    private let line: DashOverlay
    init(_ l: DashOverlay) { line = l; super.init(overlay: l) }

    override func draw(_ r: MKMapRect, zoomScale z: MKZoomScale, in c: CGContext) {
        let from = point(for: r.origin), scale = Double(z), lengths = line.dash.map { CGFloat($0 / scale) }, period = line.dash.reduce(0, +) / scale
        c.translateBy(x: from.x, y: from.y)
        c.setLineCap(.round)
        c.setLineJoin(.round)
        c.setStrokeColor(line.color)
        c.setLineWidth(line.width / scale)
        for p in line.paths {
            for run in p.runs(x: r.minX, y: r.minY, width: r.width, height: r.height, margin: line.width / scale) {
                c.setLineDash(phase: run.from.truncatingRemainder(dividingBy: period), lengths: lengths)
                c.beginPath()
                c.addLines(between: run.points.map { CGPoint(x: $0.x - r.minX, y: $0.y - r.minY) })
                c.strokePath()
            }
        }
    }
}

/// Dünyayı örten sis. Değişmez: harita onu kendi iş parçacıklarında okur.
private final class FogOverlay: NSObject, MKOverlay, @unchecked Sendable {
    let map: Explored, color: CGColor
    let boundingMapRect = MKMapRect.world
    let coordinate = CLLocationCoordinate2D(latitude: 0, longitude: 0)
    init(_ m: Explored, color c: CGColor) { map = m; color = c }
}

/// Haritanın istediği kareyi sisle doldurur, gezilen yerleri siler. Uzaktan
/// bakınca büyük kareler kullanılır: karedeki iş hep sınırlıdır.
private final class FogRenderer: MKOverlayRenderer {
    private let fog: FogOverlay
    init(_ f: FogOverlay) { fog = f; super.init(overlay: f) }

    override func draw(_ r: MKMapRect, zoomScale z: MKZoomScale, in c: CGContext) {
        let from = point(for: r.origin), found = fog.map.cells(x: r.minX, y: r.minY, width: r.width, height: r.height, least: 4 / Double(z)), side = found.side
        c.translateBy(x: from.x, y: from.y)
        c.setFillColor(fog.color)
        c.fill(CGRect(x: 0, y: 0, width: r.width, height: r.height))
        c.setBlendMode(.clear)
        // Yakında yuvarlak kenarlı, uzakta (birkaç punto) düz kareler.
        let soft = side * Double(z) > 9, grow = soft ? side * 0.45 : 0
        let boxes = found.at.map { CGRect(x: $0.x - r.minX - grow, y: $0.y - r.minY - grow, width: side + 2 * grow, height: side + 2 * grow) }
        if soft { for b in boxes { c.fillEllipse(in: b) } } else { c.fill(boxes) }
    }
}

private final class PinPoint: NSObject, MKAnnotation {
    let pin: MapScene.Pin
    let key: String
    /// Ad ayrı bir işarettir: yer kalmazsa yalnızca o gizlenir.
    let label: Bool
    var coordinate: CLLocationCoordinate2D { .init(latitude: pin.lat, longitude: pin.lon) }
    init(_ p: MapScene.Pin, key k: String, label l: Bool) { pin = p; key = k; label = l }
}

/// Saat Kaydırıcısı'nın noktası.
private final class ProbeView: MKAnnotationView {
    override init(annotation: MKAnnotation?, reuseIdentifier: String?) {
        super.init(annotation: annotation, reuseIdentifier: reuseIdentifier)
        let side: CGFloat = 24, d = UIView(frame: CGRect(x: 0, y: 0, width: side, height: side))
        bounds = d.frame
        d.backgroundColor = .systemOrange
        d.layer.cornerRadius = side / 2
        d.layer.borderWidth = 4
        d.layer.borderColor = UIColor.white.cgColor
        d.isUserInteractionEnabled = false
        addSubview(d)
        layer.shadowOpacity = 0.35
        layer.shadowRadius = 3
        layer.shadowOffset = .zero
        layer.shadowPath = UIBezierPath(ovalIn: d.frame).cgPath
        displayPriority = .required
        collisionMode = .none
        zPriority = .max
        isEnabled = false
    }
    required init?(coder: NSCoder) { nil }
}

private final class PinView: MKAnnotationView {
    private var loading: Task<Void, Never>?

    func fill(_ p: PinPoint) {
        loading?.cancel()
        subviews.forEach { $0.removeFromSuperview() }
        layer.shadowOpacity = 0
        centerOffset = .zero
        isEnabled = true
        if p.label {
            let l = UILabel()
            l.font = UIFontMetrics(forTextStyle: .caption1).scaledFont(for: .systemFont(ofSize: 12, weight: .semibold), maximumPointSize: 18)
            l.text = p.pin.title.count > 28 ? p.pin.title.prefix(27) + "…" : p.pin.title
            l.textColor = .label
            l.sizeToFit()
            put(l, l.bounds.size)
            layer.shadowColor = UIColor.systemBackground.resolvedColor(with: traitCollection).cgColor
            layer.shadowOpacity = 1
            layer.shadowRadius = 1.5
            layer.shadowOffset = .zero
            centerOffset = CGPoint(x: 0, y: 17)
            displayPriority = .defaultLow
            collisionMode = .rectangle
            isEnabled = false
            return
        }
        displayPriority = .required
        collisionMode = .none
        switch p.pin.mark {
        case .stop, .end:
            let side: CGFloat = 14
            let d = UIView()
            d.backgroundColor = .white
            d.layer.cornerRadius = side / 2
            d.layer.borderWidth = 3
            d.layer.borderColor = UIColor.systemBlue.cgColor
            put(d, .init(width: side, height: side))
        case .note:
            let i = UIImageView(image: UIImage(systemName: "note.text", withConfiguration: UIImage.SymbolConfiguration(pointSize: 12, weight: .bold)))
            i.contentMode = .center
            i.tintColor = .white
            i.backgroundColor = .systemOrange
            i.layer.cornerRadius = 13
            put(i, .init(width: 26, height: 26))
        case .photo(let photo):
            let i = UIImageView()
            i.contentMode = .scaleAspectFill
            i.clipsToBounds = true
            i.backgroundColor = .systemGray
            i.layer.cornerRadius = 10
            i.layer.borderWidth = 2
            i.layer.borderColor = UIColor.white.cgColor
            put(i, .init(width: 44, height: 44))
            loading = Task { let x = await DayPhotos.image(photo.asset, side: 120); if !Task.isCancelled { i.image = x } }
        }
    }

    private func put(_ v: UIView, _ s: CGSize) {
        v.isUserInteractionEnabled = false
        bounds = CGRect(origin: .zero, size: s)
        v.frame = bounds
        addSubview(v)
    }
}
