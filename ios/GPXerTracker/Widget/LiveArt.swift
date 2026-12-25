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

/// Bugünün toplamı; noktalı çizgi sıradan bir günün.
private struct RiseChart: View {
    let chart: DayChart

    var body: some View {
        Canvas { g, size in
            let r = 4.5, w = size.width - 2 * r, h = size.height - 2 * r
            let top = Double(max(1000, chart.line.last ?? 0, chart.usual?.last ?? 0)), span = Double(24 - chart.first)
            func at(_ hour: Double, _ m: Int) -> CGPoint { CGPoint(x: r + (hour - Double(chart.first)) / span * w, y: r + h - Double(m) / top * h) }

            if let u = chart.usual, u.count == 25 {
                var p = Path()
                p.addLines((chart.first...24).map { at(Double($0), u[$0]) })
                g.stroke(p, with: .color(.white.opacity(0.55)), style: StrokeStyle(lineWidth: 2, lineCap: .round, dash: [2, 5]))
            }
            let points = chart.line.enumerated().map { at(min(chart.now, Double(chart.first) + Double($0.offset) / 4), $0.element) }
            guard let last = points.last else { return }
            var p = Path()
            p.addLines(points)
            var fill = p
            fill.addLine(to: CGPoint(x: last.x, y: r + h))
            fill.addLine(to: CGPoint(x: r, y: r + h))
            fill.closeSubpath()
            g.fill(fill, with: .color(.white.opacity(0.16)))
            g.stroke(p, with: .color(.white), style: StrokeStyle(lineWidth: 3, lineCap: .round, lineJoin: .round))
            g.fill(Path(ellipseIn: CGRect(x: last.x - r, y: last.y - r, width: 2 * r, height: 2 * r)), with: .color(.white))
        }
    }
}

/// Her saat bir çubuk; rengi ulaşım türü. Yol olmayan saat soluk bir çizgidir.
private struct HourChart: View {
    let chart: DayChart

    var body: some View {
        Canvas { g, size in
            let step = size.width / CGFloat(24 - chart.first), width = step - 2.4
            let hours = Dictionary(grouping: chart.bars, by: \.hour)
            let top = Double(max(1000, hours.values.map { $0.reduce(0) { $0 + $1.meters } }.max() ?? 0))
            for h in chart.first..<24 {
                let x = CGFloat(h - chart.first) * step + 1.2
                var y = size.height
                guard let bars = hours[h] else {
                    g.fill(Path(roundedRect: CGRect(x: x, y: y - 4, width: width, height: 4), cornerRadius: 2), with: .color(.white.opacity(0.22)))
                    continue
                }
                // En az 4 pt; iki tür üst üste binince de kart boyunu aşmaz.
                let room = size.height - CGFloat(bars.count - 1) * 5.5
                for b in bars {
                    let tall = max(4, Double(b.meters) / top * room)
                    g.fill(Path(roundedRect: CGRect(x: x, y: y - tall, width: width, height: tall), cornerRadius: min(2.5, width / 2)), with: .color(b.mode.live))
                    y -= tall + 1.5
                }
            }
        }
    }
}

/// Dynamic Island'ın küçük hâli: yol gidilen son dört saat.
struct MiniBars: View {
    let bars: [DayChart.Bar]

    /// İki saatten azı çubuk gibi okunmaz; o zaman simge gösterilir.
    init?(_ chart: DayChart?) {
        guard let chart else { return nil }
        let hours = Dictionary(grouping: chart.bars, by: \.hour)
        bars = hours.keys.sorted().suffix(4).map { h in
            let all = hours[h]!, main = all.max { $0.meters < $1.meters }!
            return DayChart.Bar(hour: h, mode: main.mode, meters: all.reduce(0) { $0 + $1.meters })
        }
        if bars.count < 2 { return nil }
    }

    var body: some View {
        let top = Double(max(1, bars.map(\.meters).max() ?? 1))
        HStack(alignment: .bottom, spacing: 2.5) {
            ForEach(bars, id: \.hour) { b in Capsule().fill(b.mode.live).frame(width: 4, height: max(4, 18 * Double(b.meters) / top)) }
        }
        .frame(height: 18, alignment: .bottom)
        .accessibilityHidden(true)
    }
}
