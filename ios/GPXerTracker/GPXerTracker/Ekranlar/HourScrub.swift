import Charts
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
/// bulunulan yere gider. Parmak kalkınca nokta kalkar; başka zaman hiçbir şey çalışmaz.
struct HourScrub: View {
    let items: [DayItem]
    let track: [Segment]
    let span: (from: Double, to: Double)
    @State private var picked: Date?
    @State private var probe = MapProbe()

    /// İlk yola çıkıştan son varışa; evde geçen gece yer kaplamaz. Yolculuk yoksa nil.
    static func span(_ items: [DayItem]) -> (from: Double, to: Double)? {
        let trips = items.filter { if case .trip = $0.kind { true } else { false } }
        guard let a = trips.first?.from, let b = trips.last?.to, b - a > 300 else { return nil }
        let pad = max(300, (b - a) * 0.02)
        return (a - pad, b + pad)
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            head
            bars(span)
        }
        .padding(.vertical, 6)
        .onDisappear { probe.move(to: nil, on: []) }
    }

    /// Parmağın altındaki saat ve yer.
    private var head: some View {
        let i = picked.flatMap { item(at: $0.timeIntervalSince1970) }
        return HStack(spacing: 6) {
            if let p = picked {
                Text(Fmt.clock(p.timeIntervalSince1970)).fontWeight(.semibold).monospacedDigit()
                if case .trip(let m) = i?.kind { Image(systemName: m.icon).foregroundStyle(m.color) }
                Text(i.map(name) ?? "Kayıt yok").foregroundStyle(.secondary)
            } else { Text("Saatlerde gezin, haritada yerinizi görün").foregroundStyle(.secondary) }
            Spacer(minLength: 0)
        }
        .font(.subheadline)
        .lineLimit(1)
    }

    private func bars(_ s: (from: Double, to: Double)) -> some View {
        let marks = Self.marks(s)
        return Chart {
            // Yolculuklar üstte: kısa olan duruşun altında kalmasın.
            ForEach(items.filter { $0.kind == .stay } + items.filter { $0.kind != .stay }) { i in
                let a = max(i.from, s.from), b = min(i.to, s.to)
                if b > a {
                    RectangleMark(xStart: .value("Başı", Self.date(a)), xEnd: .value("Sonu", Self.date(b)), yStart: .value("", 0), yEnd: .value("", 1)).foregroundStyle(color(i))
                }
            }
            if let p = picked {
                RuleMark(x: .value("Saat", p)).foregroundStyle(Color.primary).lineStyle(StrokeStyle(lineWidth: 2, lineCap: .round))
            }
        }
        .chartXSelection(value: Binding(get: { picked }, set: { pick($0, s) }))
        .chartXScale(domain: Self.date(s.from)...Self.date(s.to))
        .chartYScale(domain: 0...1)
        .chartYAxis(.hidden)
        .chartXAxis {
            AxisMarks(values: marks) { _ in
                AxisGridLine()
                AxisValueLabel(format: .dateTime.hour(.twoDigits(amPM: .omitted)))
            }
        }
        .frame(height: 52)
        .id("kaydirici")
        .accessibilityLabel("Günün saatleri")
        // Benzetici denemesi: `-saatSec YES` günün ortasını seçer.
        .task {
            guard UserDefaults.standard.bool(forKey: "saatSec") else { return }
            try? await Task.sleep(for: .seconds(6))
            pick(Self.date(s.from + (s.to - s.from) * 0.4), s)
        }
    }

    /// En çok altı tam saat; sağ uca sığmayan yazılmaz.
    private static func marks(_ s: (from: Double, to: Double)) -> [Date] {
        let long = s.to - s.from, step = max(1, Int((long / 3600 / 6).rounded(.up)))
        let start = Calendar.current.startOfDay(for: date(s.from)).timeIntervalSince1970
        var out: [Date] = [], t = start
        while t < s.to - long * 0.07 {
            if t >= s.from { out.append(date(t)) }
            t += Double(step) * 3600
        }
        return out
    }

    private func pick(_ d: Date?, _ s: (from: Double, to: Double)) {
        guard let d else { picked = nil; probe.move(to: nil, on: track); return }
        let t = min(max(d.timeIntervalSince1970, s.from), s.to)
        // Çeyrek dakikadan küçük oynama yeniden çizdirmez.
        if let p = picked, abs(p.timeIntervalSince1970 - t) < 15 { return }
        picked = Self.date(t)
        // İlk ölçümden önce ve sonuncudan sonra o duruşun yeri geçerlidir.
        probe.move(to: t, on: track, rest: item(at: t).flatMap { $0.kind == .stay ? $0.start : nil })
    }

    private func item(at t: Double) -> DayItem? { items.last { $0.from <= t && $0.to >= t && $0.kind != .stay } ?? items.last { $0.from <= t && $0.to >= t } }

    private func name(_ i: DayItem) -> String {
        switch i.kind {
        case .stay: AppData.shared.name(at: i.start.lat, i.start.lon)
        case .trip(let m): i.airports.isEmpty ? m.title : i.airports.map(Fmt.city).joined(separator: " → ")
        case .gap(let g): g.title
        }
    }

    private func color(_ i: DayItem) -> Color {
        switch i.kind {
        case .trip(let m): m.color
        case .stay: Color(.systemGray4)
        case .gap: .clear
        }
    }

    private static func date(_ t: Double) -> Date { Date(timeIntervalSince1970: t) }
}
