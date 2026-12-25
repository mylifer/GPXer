import SwiftUI
import TrackerCore

// Canlı Etkinlik'in çizimleri: yan yana iki küçük grafik ve lacivert zemin.
// Her şey `DayChart`'taki hazır sayılardan çizilir; burada hesap yapılmaz.

/// Pasaport kartının laciverti (bkz. PassportArt.swift, `CardColor.navy`).
let liveNavy = LinearGradient(
    colors: [Color(red: 0.17, green: 0.29, blue: 0.80), Color(red: 0.09, green: 0.13, blue: 0.45), Color(red: 0.04, green: 0.06, blue: 0.23)],
    startPoint: .topTrailing, endPoint: .bottomLeading
)

extension TravelMode {
    /// Lacivert ve siyah üstünde de seçilen açık tonlar; sıralama uygulamayla aynı.
    var live: Color {
        switch self {
        case .foot: Color(red: 0.29, green: 0.88, blue: 0.48)
        case .run: Color(red: 1.00, green: 0.70, blue: 0.36)
        case .bike: Color(red: 0.35, green: 0.88, blue: 0.82)
        case .vehicle: Color(red: 0.39, green: 0.71, blue: 1.00)
        case .train: Color(red: 0.79, green: 0.63, blue: 1.00)
        case .ferry: Color(red: 0.50, green: 0.92, blue: 1.00)
        case .flight: Color(red: 1.00, green: 0.56, blue: 0.70)
        }
    }
}

/// Solda günün yükselen çizgisi, sağda saat saat gidilen yol.
struct DayCharts: View {
    let chart: DayChart
    let height: CGFloat

    var body: some View {
        HStack(spacing: 20) {
            VStack(spacing: 3) { RiseChart(chart: chart).frame(height: height); HourAxis(first: chart.first) }
            VStack(spacing: 3) { HourChart(chart: chart).frame(height: height); HourAxis(first: chart.first) }
        }
        .accessibilityElement()
        .accessibilityLabel("Günün yolu ve saatleri")
    }
}

/// Altı saatte bir sayı. İki grafiğin yatay ekseni aynıdır.
private struct HourAxis: View {
    let first: Int

    var body: some View {
        HStack(spacing: 0) {
            ForEach(Array(stride(from: first, through: 24, by: 6)), id: \.self) { h in
                if h > first { Spacer(minLength: 0) }
                Text(h < 10 ? "0\(h)" : "\(h)")
            }
        }
        .font(.caption2).monospacedDigit().foregroundStyle(.white.opacity(0.8)).lineLimit(1)
    }
}

// `Canvas` kullanılmaz: 0.10.0'da Canlı Etkinlik'in içi boş kalmıştı. Yalnızca şekiller.

/// Bugünün toplamı; noktalı çizgi sıradan bir günün.
private struct RiseChart: View {
    let chart: DayChart

    var body: some View {
        ZStack {
            RiseShape(chart: chart, part: .usual).stroke(.white.opacity(0.55), style: StrokeStyle(lineWidth: 2, lineCap: .round, dash: [2, 5]))
            RiseShape(chart: chart, part: .area).fill(.white.opacity(0.16))
            RiseShape(chart: chart, part: .line).stroke(.white, style: StrokeStyle(lineWidth: 3, lineCap: .round, lineJoin: .round))
            RiseShape(chart: chart, part: .dot).fill(.white)
        }
    }
}

private struct RiseShape: Shape {
    enum Part { case usual, area, line, dot }
    let chart: DayChart
    let part: Part

    func path(in box: CGRect) -> Path {
        let r = 4.5, w = box.width - 2 * r, h = box.height - 2 * r, first = Double(chart.first)
        let top = Double(max(1000, chart.line.last ?? 0, chart.usual?.last ?? 0))
        func at(_ hour: Double, _ m: Int) -> CGPoint { CGPoint(x: box.minX + r + (hour - first) / (24 - first) * w, y: box.minY + r + h - Double(m) / top * h) }
        var p = Path()
        if part == .usual {
            if let u = chart.usual, u.count == 25 { p.addLines((chart.first...24).map { at(Double($0), u[$0]) }) }
            return p
        }
        let points = chart.line.enumerated().map { at(min(chart.now, first + Double($0.offset) / 4), $0.element) }
        guard let last = points.last else { return p }
        if part == .dot { p.addEllipse(in: CGRect(x: last.x - r, y: last.y - r, width: 2 * r, height: 2 * r)); return p }
        p.addLines(points)
        if part == .area {
            p.addLine(to: CGPoint(x: last.x, y: box.minY + r + h))
            p.addLine(to: CGPoint(x: points[0].x, y: box.minY + r + h))
            p.closeSubpath()
        }
        return p
    }
}

/// Her saat bir çubuk; rengi ulaşım türü. Yol olmayan saat soluk bir çizgidir.
private struct HourChart: View {
    let chart: DayChart

    var body: some View {
        ZStack {
            HourShape(chart: chart, mode: nil).fill(.white.opacity(0.22))
            ForEach(TravelMode.allCases.filter { m in chart.bars.contains { $0.mode == m } }, id: \.self) { HourShape(chart: chart, mode: $0).fill($0.live) }
        }
    }
}

/// Bir türün bütün çubukları; `nil`: yol olmayan saatler.
private struct HourShape: Shape {
    let chart: DayChart
    let mode: TravelMode?

    func path(in box: CGRect) -> Path {
        let step = box.width / CGFloat(24 - chart.first), width = max(1, step - 2.4), hours = Dictionary(grouping: chart.bars, by: \.hour)
        let top = Double(max(1000, hours.values.map { $0.reduce(0) { $0 + $1.meters } }.max() ?? 0))
        var p = Path()
        for h in chart.first..<24 {
            let x = box.minX + CGFloat(h - chart.first) * step + 1.2
            var y = box.maxY
            guard let bars = hours[h] else {
                if mode == nil { p.addRoundedRect(in: CGRect(x: x, y: y - 4, width: width, height: 4), cornerSize: CGSize(width: min(2, width / 2), height: 2)) }
                continue
            }
            // En az 4 pt; iki tür üst üste binince de kart boyunu aşmaz.
            let room = box.height - CGFloat(bars.count - 1) * 5.5, round = min(2.5, width / 2)
            for b in bars {
                let tall = max(4, Double(b.meters) / top * room)
                if b.mode == mode { p.addRoundedRect(in: CGRect(x: x, y: y - tall, width: width, height: tall), cornerSize: CGSize(width: round, height: min(round, tall / 2))) }
                y -= tall + 1.5
            }
        }
        return p
    }
}

/// Dynamic Island'ın küçük hâli: yol gidilen son dört saat. Yol azsa soluk
/// noktalarla tamamlanır; görünüm günün başında da aynıdır.
struct MiniBars: View {
    private let bars: [(mode: TravelMode, meters: Int)?]

    init(_ chart: DayChart) {
        let hours = Dictionary(grouping: chart.bars, by: \.hour)
        let last = hours.keys.sorted().suffix(4).map { h -> (mode: TravelMode, meters: Int)? in
            let all = hours[h]!
            return (all.max { $0.meters < $1.meters }!.mode, all.reduce(0) { $0 + $1.meters })
        }
        bars = Array(repeating: nil, count: 4 - last.count) + last
    }

    var body: some View {
        let top = Double(max(1000, bars.map { $0?.meters ?? 0 }.max() ?? 0))
        HStack(alignment: .bottom, spacing: 2.5) {
            ForEach(bars.indices, id: \.self) { i in
                Capsule().fill(bars[i]?.mode.live ?? .white.opacity(0.35)).frame(width: 4, height: max(4, 18 * Double(bars[i]?.meters ?? 0) / top))
            }
        }
        // Yalnız noktalar varken de ortada durur; altta kalsa yuvarlak köşeye değerdi.
        .frame(height: 18)
        // Sağdaki yazının kenara uzaklığıyla eşit görünsün.
        .padding(.leading, 5)
        .accessibilityHidden(true)
    }
}
