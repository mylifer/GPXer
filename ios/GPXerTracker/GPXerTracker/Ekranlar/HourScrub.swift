import CoreLocation
import SwiftUI
import TrackerCore

/// Saatlerde ya da grafikte gezen parmağın haritadaki noktası. İz yalnızca parmak
/// ekrandayken taranmaya hazır tutulur; kalkınca bırakılır.
@MainActor final class MapProbe {
    private var clock: TrackClock?

    /// - Parameter rest: izin dışında kalan anda durulan yer
    func move(to t: Double?, on track: [Segment], rest: (lat: Double, lon: Double)? = nil) {
        guard let t else { clock = nil; MapStage.shared.probe(nil); return }
        if clock == nil {
            clock = TrackClock(track)
            // Tam boydaki kart haritayı örter.
            if Nav.shared.detent == .large { Nav.shared.show() }
        }
        MapStage.shared.probe((clock?.place(at: t) ?? rest).map { CLLocationCoordinate2D(latitude: $0.lat, longitude: $0.lon) })
    }
}

/// Saat Kaydırıcısı: parmak günün saatlerinde gezerken haritadaki nokta o anda
/// bulunulan yere gider. Yolculuklar geniş, duruşlar dardır (`ScrubScale`); dokunulan
/// yolculuk bütün eni kaplar. Parmak kalkınca nokta kalkar, başka zaman hiçbir şey çalışmaz.
struct HourScrub: View {
    let items: [DayItem]
    let track: [Segment]
    /// Büyütülen yolculuk.
    @Binding var zoomed: String?
    /// Harita bu yolculuğa yakınlaşır; nil: günün tamamı.
    let show: (DayItem?) -> Void
    @State private var picked: Double?
    @State private var probe = MapProbe()
    @State private var width = 0.0
    @State private var last = ""
    @ScaledMetric(relativeTo: .footnote) private var line: Double = 18
    private static let bar = 40.0

    /// Yolculuğu olmayan günde kaydırıcı yoktur.
    static func worth(_ items: [DayItem]) -> Bool { items.contains { if case .trip = $0.kind { $0.duration > 60 } else { false } } }

    /// Yolculuk silinmiş ya da değişmişse günün tamamı.
    private var scale: ScrubScale? { ScrubScale(items, width: width, only: zoomed) ?? ScrubScale(items, width: width) }
    private var open: DayItem? { zoomed.flatMap { z in items.first { $0.id == z } } }

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            head
            strip
        }
        .padding(.vertical, 6)
        .onDisappear { probe.move(to: nil, on: []) }
    }

    /// Parmağın altındaki saat ve yer.
    private var head: some View {
        HStack(spacing: 6) {
            if let t = picked {
                let i = item(at: t)
                Text(Fmt.clock(t)).fontWeight(.semibold).monospacedDigit()
                icon(i)
                Text(i.map(name) ?? "Kayıt yok").foregroundStyle(.secondary)
            } else if let i = open {
                icon(i)
                Text("\(name(i)) · \(Fmt.clock(i.from)) – \(Fmt.clock(i.to))").monospacedDigit().foregroundStyle(.secondary)
            } else { Text("Basılı tutup gezin, büyütmek için dokunun").foregroundStyle(.secondary) }
            Spacer(minLength: 0)
            if open != nil { Button("Tüm Gün") { zoom(nil) }.buttonStyle(.borderless) }
        }
        .font(.subheadline)
        .lineLimit(1)
        .frame(minHeight: line + 4)
    }

    @ViewBuilder private func icon(_ i: DayItem?) -> some View {
        if case .trip(let m) = i?.kind { Image(systemName: m.icon).foregroundStyle(m.color) }
    }

    private var strip: some View {
        Bars(items: items, scale: scale, whole: open == nil, bar: Self.bar)
            .equatable()
            .frame(height: Self.bar + line + 4)
            .frame(maxWidth: .infinity)
            .overlay(alignment: .topLeading) {
                if let t = picked, let s = scale {
                    Capsule().fill(Color.primary).frame(width: 3, height: Self.bar + 8)
                        .background { Capsule().fill(Color(.systemBackground)).padding(-1.5) }
                        .offset(x: s.x(at: t) - 1.5, y: -4)
                        .allowsHitTesting(false)
                }
            }
            .contentShape(.rect)
            .onGeometryChange(for: Double.self) { Double($0.size.width) } action: { width = $0 }
            .onTapGesture { tap($0.x) }
            .gesture(HoldScrub(move: move, tap: tap))
            .gesture(SlideScrub(move: move))
            .id("kaydirici")
            .accessibilityElement(children: .ignore)
            .accessibilityLabel("Günün saatleri")
            .accessibilityValue(last)
            .accessibilityIdentifier("saatler")
            // Benzetici denemesi: `-saatSec YES` günün ortasını seçer, `-saatBuyut YES` ilk yolculuğu büyütür.
            .task(id: width > 0) {
                let d = UserDefaults.standard, big = d.bool(forKey: "saatBuyut")
                guard width > 0, big || d.bool(forKey: "saatSec") else { return }
                try? await Task.sleep(for: .seconds(6))
                if big { zoom(items.first { if case .trip = $0.kind { true } else { false } }) }
                try? await Task.sleep(for: .seconds(3))
                move(width * 0.4)
            }
    }

    private func move(_ x: Double?) {
        guard let x, let s = scale else {
            // Benzetici denemesi: parmak nereye dek gitti.
            #if targetEnvironment(simulator)
            last = picked.map(Fmt.clock) ?? last
            #endif
            picked = nil
            probe.move(to: nil, on: track)
            return
        }
        let t = s.time(at: x)
        if picked == nil || item(at: picked!)?.id != item(at: t)?.id { UISelectionFeedbackGenerator().selectionChanged() }
        picked = t
        // İlk ölçümden önce ve sonuncudan sonra o duruşun yeri geçerlidir.
        probe.move(to: t, on: track, rest: item(at: t).flatMap { $0.kind == .stay ? $0.start : nil })
    }

    private func tap(_ x: Double) {
        guard open == nil, let s = scale?.slot(at: x), s.trip else { return }
        zoom(items[s.index])
    }

    private func zoom(_ i: DayItem?) {
        withAnimation(.snappy) { zoomed = i?.id }
        show(i)
    }

    private func item(at t: Double) -> DayItem? { items.last { $0.from <= t && $0.to >= t && $0.kind != .stay } ?? items.last { $0.from <= t && $0.to >= t } }

    private func name(_ i: DayItem) -> String {
        switch i.kind {
        case .stay: AppData.shared.name(at: i.start.lat, i.start.lon)
        case .trip(let m): i.airports.isEmpty ? m.title : i.airports.map(Fmt.city).joined(separator: " → ")
        case .gap(let g): g.title
        }
    }
}

/// Cetvelin kendisi tek çizimdir; parmak gezerken yeniden çizilmez.
private struct Bars: View, Equatable {
    let items: [DayItem]
    let scale: ScrubScale?
    /// Günün tamamı mı, tek yolculuk mu.
    let whole: Bool
    let bar: Double

    var body: some View {
        Canvas { c, size in
            guard let scale else { return }
            var free = -Double.infinity
            for s in scale.slots {
                let i = items[s.index]
                switch i.kind {
                case .trip(let m):
                    c.fill(Path(roundedRect: CGRect(x: s.x, y: 0, width: s.width, height: bar), cornerRadius: min(10, s.width / 2)), with: .color(m.color))
                    if s.width >= 26 { c.draw(Text(Image(systemName: m.icon)).font(.subheadline.weight(.semibold)).foregroundStyle(.white), at: CGPoint(x: s.x + s.width / 2, y: bar / 2)) }
                case .stay:
                    c.fill(Path(roundedRect: CGRect(x: s.x, y: bar / 2 - 3, width: s.width, height: 6), cornerRadius: 3), with: .color(Color(.systemGray3)))
                case .gap:
                    var p = Path()
                    p.move(to: CGPoint(x: s.x, y: bar / 2))
                    p.addLine(to: CGPoint(x: s.x + s.width, y: bar / 2))
                    c.stroke(p, with: .color(Color(.systemGray3)), style: StrokeStyle(lineWidth: 2, dash: [3, 3]))
                }
                guard s.trip else { continue }
                // Yolculuğun başladığı saat; öncekinin yazısına değecekse yazılmaz.
                let t = time(i.from, c), w = t.measure(in: size).width, x = min(s.x, size.width - w)
                if x >= free { c.draw(t, at: CGPoint(x: x, y: size.height), anchor: .bottomLeading); free = x + w + 6 }
                if !whole {
                    let end = time(i.to, c), mid = time((i.from + i.to) / 2, c)
                    c.draw(end, at: CGPoint(x: size.width, y: size.height), anchor: .bottomTrailing)
                    if size.width > 3.5 * w { c.draw(mid, at: CGPoint(x: size.width / 2, y: size.height), anchor: .bottom) }
                }
            }
        }
        .accessibilityHidden(true)
    }

    private func time(_ t: Double, _ c: GraphicsContext) -> GraphicsContext.ResolvedText {
        c.resolve(Text(Fmt.clock(t)).font(.footnote).monospacedDigit().foregroundStyle(.secondary))
    }
}

/// Basılı tutunca gezinme başlar; aşağı yukarı çekiş listenindir. Kısa dokunuş
/// biraz uzun sürdüyse de dokunuştur.
private struct HoldScrub: UIGestureRecognizerRepresentable {
    let move: (Double?) -> Void
    let tap: (Double) -> Void

    final class Coordinator { var from = CGPoint.zero; var at = 0.0; var moved = false }

    func makeCoordinator(converter: CoordinateSpaceConverter) -> Coordinator { Coordinator() }

    func makeUIGestureRecognizer(context: Context) -> UILongPressGestureRecognizer {
        let g = UILongPressGestureRecognizer()
        g.minimumPressDuration = 0.15
        return g
    }

    func handleUIGestureRecognizerAction(_ g: UILongPressGestureRecognizer, context: Context) {
        let p = context.converter.localLocation, c = context.coordinator, now = ProcessInfo.processInfo.systemUptime
        switch g.state {
        case .began: c.from = p; c.at = now; c.moved = false; move(p.x)
        case .changed:
            if abs(p.x - c.from.x) > 6 { c.moved = true }
            move(p.x)
        default:
            move(nil)
            if g.state == .ended, !c.moved, now - c.at < 0.2 { tap(p.x) }
        }
    }
}

/// Yana kaydırınca beklemeden gezinilir.
private struct SlideScrub: UIGestureRecognizerRepresentable {
    let move: (Double?) -> Void

    final class Coordinator: NSObject, UIGestureRecognizerDelegate {
        func gestureRecognizerShouldBegin(_ g: UIGestureRecognizer) -> Bool {
            guard let p = g as? UIPanGestureRecognizer else { return true }
            let v = p.velocity(in: p.view)
            return abs(v.x) > abs(v.y)
        }

        /// Sayfayı sağa çekmek geri götürür: cetvelde gezerken götürmesin.
        func gestureRecognizer(_ g: UIGestureRecognizer, shouldBeRequiredToFailBy other: UIGestureRecognizer) -> Bool {
            other is UIPanGestureRecognizer && !(other.view is UIScrollView)
        }
    }

    func makeCoordinator(converter: CoordinateSpaceConverter) -> Coordinator { Coordinator() }

    func makeUIGestureRecognizer(context: Context) -> UIPanGestureRecognizer {
        let g = UIPanGestureRecognizer()
        g.maximumNumberOfTouches = 1
        g.delegate = context.coordinator
        return g
    }

    func handleUIGestureRecognizerAction(_ g: UIPanGestureRecognizer, context: Context) {
        switch g.state {
        case .began, .changed: move(context.converter.localLocation.x)
        default: move(nil)
        }
    }
}
