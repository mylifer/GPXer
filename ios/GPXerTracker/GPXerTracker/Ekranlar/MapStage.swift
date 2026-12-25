import MapKit
import SwiftUI
import TrackerCore

/// Kartın arkasındaki tek haritada ne görüneceği. Her ekran kendi sahnesini
/// verir; harita bir tanedir, ekran değişince yeniden kurulmaz.
struct MapScene {
    struct Line {
        /// Değişmeyen çizgi yeniden kurulmaz.
        var id: String
        /// Parça → [enlem, boylam, enlem, boylam…].
        var parts: [[Double]]
        var color: UIColor
        var width: CGFloat = 5
        var dashed = false
        /// Uçuş: dünyanın eğriliğini izler.
        var arc = false
        var alpha: CGFloat = 1
        /// Açık renk kenar: uydu görüntüsünde de okunur.
        var edge = true

        /// Çok sayıda iz: ince ve yarı saydam, üst üste gelen yollar koyulaşır.
        static func tracks(_ id: String, _ parts: [[Double]], color: UIColor = .systemBlue, thin: Bool? = nil) -> Line {
            thin ?? (parts.count > 60) ? Line(id: id, parts: parts, color: color, width: 2.5, alpha: 0.7, edge: false) : Line(id: id, parts: parts, color: color)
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
    /// Artınca kullanıcının yerine gidilir.
    private(set) var locate = 0
    /// Uygulama arkadayken harita bellekten kalkar; dönünce aynı yer açılır.
    @ObservationIgnored var last: MKMapRect?
    @ObservationIgnored private var owner: UUID?

    private init() {}

    func claim(_ id: UUID, _ s: MapScene) { owner = id; scene = s }
    func update(_ id: UUID, _ s: MapScene) { if owner == id { scene = s } }
    func goToUser() { locate += 1 }

    /// Tek yere (yolculuk, duruş) yakınlaşır.
    func focus(_ r: MKMapRect) {
        var s = scene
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
    /// Kartın örttüğü alt yükseklik.
    let bottom: CGFloat
    let locate: Int

    func makeCoordinator() -> Coordinator { Coordinator() }

    func makeUIView(context: Context) -> Canvas {
        let m = Canvas()
        m.delegate = context.coordinator
        m.showsCompass = false
        m.isPitchEnabled = false
        if let r = MapStage.shared.last { m.setVisibleMapRect(r, animated: false); context.coordinator.restored = true }
        return m
    }

    func updateUIView(_ m: Canvas, context: Context) {
        let c = context.coordinator
        // Boyu belli olmayan haritada yer ortalanamaz.
        m.onSize = { [weak m] in if let m { c.show(self, on: m) } }
        if m.bounds.width > 0 { c.show(self, on: m) }
    }

    final class Canvas: MKMapView {
        var onSize: (() -> Void)?
        private var size = CGSize.zero
        override func layoutSubviews() {
            super.layoutSubviews()
            guard bounds.size != size, bounds.width > 0 else { return }
            size = bounds.size
            onSize?()
        }
    }

    static func dismantleUIView(_ m: Canvas, coordinator: Coordinator) {
        m.onSize = nil
        MapStage.shared.last = m.visibleMapRect
        coordinator.stop()
        m.delegate = nil
        m.showsUserLocation = false
        m.removeOverlays(m.overlays)
        m.removeAnnotations(m.annotations)
    }

    @MainActor final class Coordinator: NSObject, MKMapViewDelegate {
        private struct Style { var color: UIColor; var width: CGFloat; var dash: [NSNumber]?; var fill: UIColor? }

        var restored = false
        private var key: String?
        private var fitKey: String?
        private var satellite: Bool?
        private var bottom: CGFloat = 0
        private var locate = 0
        private var follow = false
        /// Kullanıcı haritayı eliyle taşıdı: kart boy değiştirince yeniden ortalanmaz.
        private var moved = false
        private var drawn: [String: [MKOverlay]] = [:]
        private var styles: [ObjectIdentifier: Style] = [:]
        private var tap: ((String) -> Void)?

        func stop() { styles = [:]; drawn = [:]; tap = nil }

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
            }
            let s = v.scene
            tap = s.onTap
            let resized = bottom != v.bottom
            if resized {
                bottom = v.bottom
                m.layoutMargins = UIEdgeInsets(top: 0, left: 0, bottom: v.bottom, right: 0)
            }
            if m.showsUserLocation != s.user { m.showsUserLocation = s.user }
            if key != s.key {
                key = s.key
                draw(s, on: m)
            }
            if fitKey != s.fitKey {
                let first = fitKey == nil
                fitKey = s.fitKey
                // Arkadan dönüşte kullanıcının bıraktığı yer korunur.
                if first, restored { follow = false; moved = true } else { fit(s, on: m, animated: !first) }
            } else if resized, !moved { fit(s, on: m, animated: true) }
            if locate != v.locate { locate = v.locate; follow = true; moved = true; center(m, animated: true) }
        }

        private func draw(_ s: MapScene, on m: MKMapView) {
            var keep: [String: [MKOverlay]] = [:]
            if let r = s.regions {
                keep["bolge-" + r.id] = drawn["bolge-" + r.id] ?? paint(r)
            }
            for l in s.lines { keep[l.id] = drawn[l.id] ?? build(l) }
            for (id, o) in drawn where keep[id] == nil {
                m.removeOverlays(o)
                for x in o { styles[ObjectIdentifier(x)] = nil }
            }
            let order = (s.regions.map { ["bolge-" + $0.id] } ?? []) + s.lines.map(\.id)
            for id in order where drawn[id] == nil { m.addOverlays(keep[id] ?? [], level: .aboveRoads) }
            drawn = keep

            let old = m.annotations.compactMap { $0 as? PinPoint }, wanted = Dictionary(s.pins.map { ($0.id + $0.title, $0) }, uniquingKeysWith: { a, _ in a })
            m.removeAnnotations(old.filter { wanted[$0.key] == nil })
            let have = Set(old.map(\.key))
            for (k, p) in wanted where !have.contains(k) {
                m.addAnnotation(PinPoint(p, key: k, label: false))
                if !p.title.isEmpty { m.addAnnotation(PinPoint(p, key: k, label: true)) }
            }
        }

        private func build(_ l: MapScene.Line) -> [MKOverlay] {
            let lines = l.parts.filter { $0.count >= 4 }.map { a -> MKPolyline in
                var c: [CLLocationCoordinate2D] = []
                c.reserveCapacity(a.count / 2)
                for i in stride(from: 0, to: a.count - 1, by: 2) { c.append(.init(latitude: a[i], longitude: a[i + 1])) }
                return l.arc ? MKGeodesicPolyline(coordinates: c, count: c.count) : MKPolyline(coordinates: c, count: c.count)
            }
            guard !lines.isEmpty else { return [] }
            var out: [MKOverlay] = []
            if l.edge, !l.dashed {
                let e = MKMultiPolyline(lines)
                styles[ObjectIdentifier(e)] = Style(color: .white.withAlphaComponent(0.85), width: l.width + 3)
                out.append(e)
            }
            let o = MKMultiPolyline(lines)
            styles[ObjectIdentifier(o)] = Style(color: l.color.withAlphaComponent(l.alpha), width: l.width, dash: l.dashed ? [2, 9] : nil)
            return out + [o]
        }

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
            guard let c = m.userLocation.location?.coordinate else { return }
            let half = 700 * MKMapPointsPerMeterAtLatitude(c.latitude), p = MKMapPoint(c)
            see(MKMapRect(x: p.x - half, y: p.y - half, width: 2 * half, height: 2 * half), on: m, animated: animated)
        }

        func mapView(_ m: MKMapView, didUpdate u: MKUserLocation) {
            guard follow, let l = u.location else { return }
            // Yalnızca ortadan uzaklaşınca: her saniye kaydırma pil ve işlemci yer.
            let at = m.convert(l.coordinate, toPointTo: m), view = m.bounds.insetBy(dx: m.bounds.width * 0.3, dy: 0)
            let mid = (m.bounds.height - bottom + m.safeAreaInsets.top) / 2
            if !view.contains(at) || abs(at.y - mid) > 90 { center(m, animated: true) }
        }

        func mapView(_ m: MKMapView, regionWillChangeAnimated animated: Bool) {
            // Parmakla kaydırınca izleme bırakılır.
            let hand = m.subviews.first?.gestureRecognizers?.contains { $0.state == .began || $0.state == .changed } ?? false
            if hand { follow = false; moved = true }
        }

        // MARK: Çizim

        func mapView(_ m: MKMapView, rendererFor o: MKOverlay) -> MKOverlayRenderer {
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

private final class PinPoint: NSObject, MKAnnotation {
    let pin: MapScene.Pin
    let key: String
    /// Ad ayrı bir işarettir: yer kalmazsa yalnızca o gizlenir.
    let label: Bool
    var coordinate: CLLocationCoordinate2D { .init(latitude: pin.lat, longitude: pin.lon) }
    init(_ p: MapScene.Pin, key k: String, label l: Bool) { pin = p; key = k; label = l }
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
