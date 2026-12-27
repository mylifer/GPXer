import SwiftUI
import TrackerCore

/// Günün akışı saat cetvelinde: solda saatler, yanında günün çubuğu, karşısında
/// durulan yer ya da yolculuk. Dokununca satırın menüsü açılır.
struct DayRulerView<Actions: View>: View {
    let items: [DayItem]
    @ViewBuilder let actions: (DayItem) -> Actions
    @ScaledMetric(relativeTo: .headline) private var unit: Double = 24
    @ScaledMetric(relativeTo: .footnote) private var gutter: Double = 26

    /// Çubuğun ve yazının soldan uzaklığı.
    private var bar: Double { gutter + 14 }
    private var text: Double { bar + 24 }

    /// Liste, bölümün köşesini yuvarlak keser: köşeye denk gelen saat yazısı bu
    /// kadar içeride durursa kesilmez.
    private var clear: Double { 12 + gutter / 5 }
    private func top(_ r: DayRuler) -> Double { max(8, clear - (r.hours.first?.y ?? .infinity)) }
    private func bottom(_ r: DayRuler) -> Double { max(8, clear - (r.height - (r.hours.last?.y ?? -.infinity))) }

    var body: some View {
        let r = DayRuler(items, unit: unit)
        ZStack(alignment: .topLeading) {
            back(r)
            ForEach(r.marks, id: \.index) { m in
                let i = items[m.index]
                if let y = m.label {
                    tappable(i) { label(i) }.frame(height: unit).padding(.leading, text).offset(y: y - unit / 2)
                } else {
                    // Yazısı sığmayan kısa yolculuğun çubuğuna dokunulur.
                    let h = max(m.height, 30)
                    tappable(i) { Color.clear.frame(width: 44, height: h).contentShape(.rect) }
                        .accessibilityLabel(spoken(i))
                        .offset(x: bar - 17, y: m.top + m.height / 2 - h / 2)
                }
            }
        }
        .frame(maxWidth: .infinity, alignment: .topLeading)
        .frame(height: r.height, alignment: .topLeading)
        // Liste satırı taşanı keser: ilk ve son saatin yazısına yer.
        .padding(.top, top(r)).padding(.bottom, bottom(r))
    }

    /// Saat çizgileri ve çubuklar tek çizimdir.
    private func back(_ r: DayRuler) -> some View {
        Canvas { c, size in
            c.translateBy(x: 0, y: top(r))
            for h in r.hours {
                c.fill(Path(CGRect(x: gutter, y: h.y, width: size.width - gutter, height: 0.5)), with: .color(Color(.separator)))
                c.draw(Text(h.hour, format: .number.precision(.integerLength(2))).font(.footnote).monospacedDigit().foregroundStyle(.secondary), at: CGPoint(x: 0, y: h.y), anchor: .leading)
            }
            // Yolculuklar üstte: kısa olan da en az 5 punto görünür.
            for m in r.marks.filter({ items[$0.index].kind == .stay }) + r.marks.filter({ items[$0.index].kind != .stay }) {
                let i = items[m.index], stay = i.kind == .stay, h = max(stay ? 3 : 5, m.height - (stay ? 2 : 0))
                let y = min(max(0, m.top + (m.height - h) / 2), r.height - h)
                let p = Path(roundedRect: CGRect(x: bar, y: y, width: 10, height: h), cornerRadius: min(5, h / 2))
                if case .gap = i.kind { c.stroke(p, with: .color(.gray), style: StrokeStyle(lineWidth: 1.5, dash: [3, 3])) } else { c.fill(p, with: .color(color(i))) }
            }
        }
        // Saat yazısı ilk ve son çizgide kesilmesin.
        .padding(.top, -top(r)).padding(.bottom, -bottom(r))
        .accessibilityHidden(true)
        .allowsHitTesting(false)
    }

    @ViewBuilder private func tappable(_ i: DayItem, @ViewBuilder _ label: () -> some View) -> some View {
        if case .gap = i.kind { label() } else { Menu { actions(i) } label: { label() }.buttonStyle(.plain) }
    }

    private func label(_ i: DayItem) -> some View {
        let stay = i.kind == .stay
        return HStack(spacing: 8) {
            HStack(spacing: 6) {
                if case .trip(let m) = i.kind { Image(systemName: m.icon).foregroundStyle(m.color) }
                Text(title(i)).lineLimit(1)
            }
            .font(stay ? .headline : .subheadline)
            .padding(.horizontal, 4)
            .background(Color(.systemGroupedBackground))
            Spacer(minLength: 0)
            Text(value(i)).font(.subheadline).foregroundStyle(stay ? .secondary : .primary).monospacedDigit().lineLimit(1)
                .padding(.leading, 6)
                .background(Color(.systemGroupedBackground))
                .layoutPriority(1)
        }
        .contentShape(.rect)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(spoken(i))
    }

    private func title(_ i: DayItem) -> String {
        switch i.kind {
        case .stay: AppData.shared.name(at: i.start.lat, i.start.lon)
        case .trip(let m): "\(i.airports.isEmpty ? m.title : i.airports.map(Fmt.city).joined(separator: " → ")) · \(Fmt.duration(i.duration))"
        case .gap(let g): g.title
        }
    }

    private func value(_ i: DayItem) -> String {
        if case .trip = i.kind { Fmt.distance(i.distance) } else { Fmt.duration(i.duration) }
    }

    private func spoken(_ i: DayItem) -> String { "\(title(i)), \(value(i)), \(Fmt.clock(i.from)) – \(Fmt.clock(i.to))" }

    private func color(_ i: DayItem) -> Color {
        if case .trip(let m) = i.kind { m.color } else { Color(.systemGray2) }
    }
}
