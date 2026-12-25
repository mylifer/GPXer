import SwiftUI
import TrackerCore

// Pasaport'un kartları: uygulamanın renkli tek ekranı. Her kartın resmi
// kullanıcının kendi verisinden çizilir; hazır görsel yoktur. Yazılar öteki
// ekranlarla aynı ölçekten gelir (ios/TASARIM.md).

enum CardColor {
    case navy, paper, forest, sunset, slate, violet

    var fill: LinearGradient {
        let c: [Color] = switch self {
        case .navy: [Color(red: 0.17, green: 0.29, blue: 0.80), Color(red: 0.09, green: 0.13, blue: 0.45), Color(red: 0.04, green: 0.06, blue: 0.23)]
        case .paper: [Color(red: 0.96, green: 0.93, blue: 0.86), Color(red: 0.94, green: 0.90, blue: 0.81)]
        case .forest: [Color(red: 0.09, green: 0.59, blue: 0.44), Color(red: 0.04, green: 0.35, blue: 0.27)]
        case .sunset: [Color(red: 0.94, green: 0.60, blue: 0.20), Color(red: 0.84, green: 0.26, blue: 0.17), Color(red: 0.63, green: 0.15, blue: 0.22)]
        case .slate: [Color(red: 0.17, green: 0.23, blue: 0.34), Color(red: 0.08, green: 0.11, blue: 0.18)]
        case .violet: [Color(red: 0.50, green: 0.31, blue: 0.80), Color(red: 0.24, green: 0.12, blue: 0.45)]
        }
        return LinearGradient(colors: c, startPoint: self == .navy ? .topTrailing : .top, endPoint: self == .navy ? .bottomLeading : .bottom)
    }
}

/// Renkli kart. Başlığın altındaki içerik kenardan kenara çizebilir.
struct ArtCard<Trailing: View, Content: View>: View {
    let color: CardColor
    let title: String
    var subtitle: String?
    @ViewBuilder var trailing: Trailing
    @ViewBuilder var content: Content

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack(alignment: .top) {
                VStack(alignment: .leading, spacing: 2) {
                    Text(title).font(.title3.weight(.semibold))
                    if let subtitle { Text(subtitle).font(.subheadline).opacity(0.8) }
                }
                Spacer(minLength: 8)
                trailing
            }
            .padding([.horizontal, .top], 20)
            content
        }
        .foregroundStyle(color == .paper ? Color(red: 0.17, green: 0.16, blue: 0.15) : .white)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(color.fill)
        .clipShape(.rect(cornerRadius: 24, style: .continuous))
        .contentShape(.rect(cornerRadius: 24))
    }
}

/// Kartın sağ üstündeki, kartın bir yere açıldığını gösteren ok.
struct CardArrow: View {
    var body: some View { Image(systemName: "chevron.right").font(.subheadline.weight(.semibold)).opacity(0.7).accessibilityHidden(true) }
}

/// Kart içinde yan yana ölçüler.
struct CardFacts: View {
    let items: [(label: String, value: String)]
    var body: some View {
        HStack(alignment: .top, spacing: 12) {
            ForEach(items, id: \.label) { i in
                VStack(alignment: .leading, spacing: 2) {
                    Text(i.label).font(.subheadline).opacity(0.8)
                    Text(i.value).font(.title3.weight(.semibold)).monospacedDigit()
                }
                .lineLimit(1)
                .minimumScaleFactor(0.6)
                .frame(maxWidth: .infinity, alignment: .leading)
                .accessibilityElement(children: .combine)
            }
        }
    }
}

// MARK: Çizim

/// Arka planda hazırlanan çizim: ekranda yalnızca boyanır.
struct MapArt: Sendable {
    var size = CGSize.zero
    /// Kara parçaları ya da gidilmemiş bölgeler.
    var land = Path()
    /// Gidilen bölgeler.
    var lit = Path()
    var tracks = Path()
    var flights = Path()
    var ends: [CGPoint] = []

    /// Enlem-boylam kutusunu, oranını koruyarak bir dikdörtgene yerleştirir (Mercator).
    struct Frame: Sendable {
        let size: CGSize
        private let k: Double, cx: Double, cy: Double

        private static func y(_ la: Double) -> Double { log(tan(.pi / 4 + min(84, max(-84, la)) * .pi / 360)) * 180 / .pi }

        /// `least`: en az gösterilecek genişlik (derece); tek sokak ekranı doldurmasın.
        init(south: Double, west: Double, north: Double, east: Double, size: CGSize, pad: Double, least: Double = 0) {
            let s = Self.y(south), n = Self.y(north)
            self.size = size
            k = min((size.width - 2 * pad) / max(east - west, least, 0.0001), (size.height - 2 * pad) / max(n - s, least * 0.6, 0.0001))
            cx = (west + east) / 2
            cy = (s + n) / 2
        }

        func at(_ la: Double, _ lo: Double) -> CGPoint { CGPoint(x: size.width / 2 + (lo - cx) * k, y: size.height / 2 - (Self.y(la) - cy) * k) }
        /// Görünen genişlik (derece).
        var span: Double { size.width / k }

        /// Bölgelerin sınırları; görünmeyen ve çok sık noktalar atılır.
        func outline(_ d: Districts, where keep: (String) -> Bool = { _ in true }) -> Path {
            var p = Path()
            let view = CGRect(origin: .zero, size: size).insetBy(dx: -40, dy: -40)
            for a in d.all where keep(a.key) {
                for ring in a.polys.joined() {
                    var pts: [CGPoint] = [], box = CGRect.null
                    for (lo, la) in ring {
                        let q = at(la, lo)
                        if let l = pts.last, abs(l.x - q.x) + abs(l.y - q.y) < 0.6 { continue }
                        pts.append(q)
                        box = box.union(CGRect(origin: q, size: .zero))
                    }
                    guard pts.count > 2, box.intersects(view) else { continue }
                    p.addLines(pts)
                    p.closeSubpath()
                }
            }
            return p
        }

        func path(_ lines: [[Double]]) -> Path {
            var p = Path()
            for l in lines where l.count >= 4 {
                var last = at(l[0], l[1])
                p.move(to: last)
                for i in stride(from: 2, to: l.count - 1, by: 2) {
                    let q = at(l[i], l[i + 1])
                    if i + 3 < l.count, abs(last.x - q.x) + abs(last.y - q.y) < 0.5 { continue }
                    p.addLine(to: q)
                    last = q
                }
            }
            return p
        }
    }

    typealias Leg = (from: (lat: Double, lon: Double), to: (lat: Double, lon: Double))

    /// Pasaportun haritası: karalar, izler ve uçuş yayları.
    static func world(_ lines: [[Double]], flights legs: [Leg], areas: [Districts], size: CGSize) -> MapArt {
        guard var b = box(lines, legs.flatMap { [$0.from, $0.to] }) else { return MapArt(size: size) }
        // Çok geniş kutuda bile Türkiye'nin çevresi okunur kalsın diye biraz pay bırakılır.
        let dy = (b.n - b.s) * 0.04, dx = (b.e - b.w) * 0.04
        b = (b.s - dy, b.w - dx, b.n + dy, b.e + dx)
        let f = Frame(south: b.s, west: b.w, north: b.n, east: b.e, size: size, pad: 26, least: 0.03)
        var out = MapArt(size: size)
        // areas: ülkeler, iller, ilçeler. Yakına inince daha ayrıntılı sınırlar.
        if let c = areas.first { out.land = f.outline(c) }
        if f.span < 16, areas.count > 1 { out.lit = f.outline(areas[f.span < 2.5 && areas.count > 2 ? 2 : 1]) }
        out.tracks = f.path(lines)
        for l in legs {
            let a = f.at(l.from.lat, l.from.lon), c = f.at(l.to.lat, l.to.lon), w = hypot(c.x - a.x, c.y - a.y)
            out.flights.move(to: a)
            out.flights.addQuadCurve(to: c, control: CGPoint(x: (a.x + c.x) / 2, y: (a.y + c.y) / 2 - w * 0.22))
            out.ends += [a, c]
        }
        return out
    }

    /// Türkiye'nin illeri: gidilenler dolu.
    static func provinces(_ d: Districts, seen: Set<String>, size: CGSize) -> MapArt {
        let f = Frame(south: 35.8, west: 25.6, north: 42.15, east: 44.85, size: size, pad: 0)
        return MapArt(size: size, land: f.outline(d) { !seen.contains($0) }, lit: f.outline(d) { seen.contains($0) })
    }

    /// Tek günün izi ve iki ucu.
    static func route(_ lines: [[Double]], size: CGSize) -> MapArt {
        guard let b = box(lines, []), let a = lines.first, let z = lines.last, a.count >= 2, z.count >= 2 else { return MapArt(size: size) }
        let f = Frame(south: b.s, west: b.w, north: b.n, east: b.e, size: size, pad: 24, least: 0.005)
        return MapArt(size: size, tracks: f.path(lines), ends: [f.at(a[0], a[1]), f.at(z[z.count - 2], z[z.count - 1])])
    }

    private static func box(_ lines: [[Double]], _ more: [(lat: Double, lon: Double)]) -> (s: Double, w: Double, n: Double, e: Double)? {
        var b = (s: 90.0, w: 180.0, n: -90.0, e: -180.0)
        func add(_ la: Double, _ lo: Double) { b = (min(b.s, la), min(b.w, lo), max(b.n, la), max(b.e, lo)) }
        for l in lines { for i in stride(from: 0, to: l.count - 1, by: 2) { add(l[i], l[i + 1]) } }
        for p in more { add(p.lat, p.lon) }
        return b.n >= b.s ? b : nil
    }
}

/// Çizimi kartın genişliğine ölçekler.
private struct Drawing: View {
    let art: MapArt
    let paint: (GraphicsContext, MapArt) -> Void

    var body: some View {
        Canvas { c, size in
            guard art.size.width > 0 else { return }
            c.scaleBy(x: size.width / art.size.width, y: size.width / art.size.width)
            paint(c, art)
        }
        .aspectRatio(art.size.width > 0 ? art.size.width / art.size.height : 1, contentMode: .fit)
        .accessibilityHidden(true)
    }
}

struct WorldDrawing: View {
    let art: MapArt
    var body: some View {
        Drawing(art: art) { c, a in
            c.fill(a.land, with: .color(.white.opacity(0.10)), style: FillStyle(eoFill: true))
            c.stroke(a.lit, with: .color(.white.opacity(0.10)), lineWidth: 0.5)
            c.stroke(a.land, with: .color(.white.opacity(0.24)), lineWidth: 0.6)
            let round = { (w: CGFloat) in StrokeStyle(lineWidth: w, lineCap: .round, lineJoin: .round) }
            let glow = Color(red: 0.37, green: 0.78, blue: 1), core = Color(red: 0.78, green: 0.93, blue: 1)
            c.stroke(a.tracks, with: .color(glow.opacity(0.28)), style: round(5))
            c.stroke(a.tracks, with: .color(core), style: round(1.4))
            c.stroke(a.flights, with: .color(.white.opacity(0.9)), style: StrokeStyle(lineWidth: 1.4, lineCap: .round, dash: [1, 4]))
            for p in a.ends { c.fill(Path(ellipseIn: CGRect(x: p.x - 2.5, y: p.y - 2.5, width: 5, height: 5)), with: .color(.white)) }
        }
        // Harita kartın zemininde erir, kenarı görünmez.
        .mask(LinearGradient(stops: [.init(color: .clear, location: 0), .init(color: .black, location: 0.16), .init(color: .black, location: 0.86), .init(color: .clear, location: 1)], startPoint: .top, endPoint: .bottom))
    }
}

struct ProvinceDrawing: View {
    let art: MapArt
    var body: some View {
        Drawing(art: art) { c, a in
            let line = Color(red: 0.05, green: 0.42, blue: 0.32)
            c.fill(a.land, with: .color(.white.opacity(0.16)))
            c.fill(a.lit, with: .color(.white.opacity(0.95)))
            c.stroke(a.land, with: .color(line), lineWidth: 0.7)
            c.stroke(a.lit, with: .color(line), lineWidth: 0.7)
        }
    }
}

struct RouteDrawing: View {
    let art: MapArt
    var body: some View {
        Drawing(art: art) { c, a in
            c.stroke(a.tracks, with: .color(.white.opacity(0.25)), style: StrokeStyle(lineWidth: 10, lineCap: .round, lineJoin: .round))
            c.stroke(a.tracks, with: .color(.white), style: StrokeStyle(lineWidth: 3.5, lineCap: .round, lineJoin: .round))
            func dot(_ p: CGPoint, _ r: CGFloat, _ x: Color) { c.fill(Path(ellipseIn: CGRect(x: p.x - r, y: p.y - r, width: 2 * r, height: 2 * r)), with: .color(x)) }
            if let p = a.ends.first { dot(p, 6, .white) }
            if let p = a.ends.last { dot(p, 8, .white); dot(p, 4, Color(red: 0.84, green: 0.26, blue: 0.17)) }
        }
    }
}

// MARK: Kartlar

/// Pasaportun ilk sayfası; paylaşılan resim de budur.
struct PassportCard<Trailing: View>: View {
    let title: String
    let distance: String
    let note: String
    let facts: [(label: String, value: String)]
    let code: String
    let art: MapArt
    @ViewBuilder var trailing: Trailing

    var body: some View {
        ArtCard(color: .navy, title: "Pasaport", subtitle: title) { trailing } content: {
            VStack(alignment: .leading, spacing: 0) {
                WorldDrawing(art: art)
                VStack(alignment: .leading, spacing: 16) {
                    VStack(alignment: .leading, spacing: 2) {
                        Text(distance).font(.largeTitle.bold()).monospacedDigit().lineLimit(1).minimumScaleFactor(0.6)
                        Text(note).font(.subheadline).opacity(0.8)
                    }
                    CardFacts(items: facts)
                }
                .padding(.horizontal, 20)
                .padding(.bottom, 20)
                // Pasaportların makinece okunan satırı.
                // Taşan yazı kartı genişletmesin diye boş satırın üstüne çizilir.
                Text(" ").font(.caption.monospaced()).frame(maxWidth: .infinity)
                    .overlay(alignment: .leading) { Text(code + String(repeating: "<", count: 60)).font(.caption.monospaced()).opacity(0.55).lineLimit(1).fixedSize() }
                    .padding(.horizontal, 20).padding(.vertical, 12)
                    .background(.black.opacity(0.22)).clipped()
                    .accessibilityHidden(true)
            }
        }
    }
}

/// Bir ile ya da ülkeye ilk gidiş.
struct Stamp: Identifiable, Sendable {
    let name: String
    /// "2026-12-24"; tarihsiz kayıtta nil.
    let day: String?
    let route: Route?
    let abroad: Bool
    var id: String { name }
}

/// Mürekkep damga: biçimi, rengi ve eğimi yerin adından gelir, hep aynı kalır.
struct StampView: View {
    let stamp: Stamp

    private static let inks = [Color(red: 0.14, green: 0.25, blue: 0.50), Color(red: 0.64, green: 0.23, blue: 0.20), Color(red: 0.17, green: 0.42, blue: 0.31), Color(red: 0.42, green: 0.28, blue: 0.59)]

    var body: some View {
        let seed = stamp.name.unicodeScalars.reduce(7) { ($0 * 31 + Int($1.value)) % 100_003 }, kind = seed % 3
        let size = [CGSize(width: 98, height: 98), CGSize(width: 104, height: 78), CGSize(width: 106, height: 74)][kind], radius: CGFloat = [49, 14, 37][kind]
        VStack(spacing: 1) {
            Image(systemName: stamp.abroad ? "airplane" : "mappin").font(.caption2)
            Text(stamp.name.uppercased(with: Locale(identifier: "tr"))).font(.footnote.weight(.heavy)).lineLimit(1).minimumScaleFactor(0.5)
            if let d = stamp.day { Text(d.split(separator: "-").reversed().joined(separator: ".")).font(.caption2.weight(.semibold)).monospacedDigit() }
        }
        .padding(.horizontal, 9)
        .frame(width: size.width, height: size.height)
        .overlay { RoundedRectangle(cornerRadius: radius, style: .continuous).strokeBorder(lineWidth: 2.5) }
        .overlay { RoundedRectangle(cornerRadius: radius - 5, style: .continuous).strokeBorder(lineWidth: 1).padding(5) }
        .foregroundStyle(Self.inks[seed / 3 % 4])
        .opacity(0.85)
        .rotationEffect(.degrees(Double(seed / 12 % 23) - 11))
        // Damga resimdir: yazı boyutu büyüse de çerçevesinden taşmaz.
        .dynamicTypeSize(.large)
        .accessibilityElement(children: .combine)
    }
}

/// Pasaport sayfasının ince dalgalı deseni.
struct PaperPattern: View {
    var body: some View {
        Canvas { c, size in
            var p = Path()
            for y in stride(from: 4.0, to: size.height + 6, by: 9) {
                p.move(to: CGPoint(x: 0, y: y))
                for x in stride(from: 0.0, through: size.width + 6, by: 6) { p.addLine(to: CGPoint(x: x, y: y + 4 * sin(x / 18 + y / 9))) }
            }
            c.stroke(p, with: .color(Color(red: 0.72, green: 0.62, blue: 0.42).opacity(0.28)), lineWidth: 0.7)
        }
        .accessibilityHidden(true)
    }
}
