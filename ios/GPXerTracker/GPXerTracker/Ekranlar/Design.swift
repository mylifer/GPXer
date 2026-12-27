import SwiftUI
import TrackerCore

// Tasarım kuralları: ios/TASARIM.md. Ekranlar yazı biçimi, kart ve renk
// uydurmaz; buradaki parçaları ve sistemin kendi listelerini kullanır.

extension View {
    /// iOS 26'da sıvı cam, öncesinde buzlu zemin. Yalnızca haritanın üstündekiler için.
    @ViewBuilder func glass(_ shape: some Shape = Capsule()) -> some View {
        if #available(iOS 26, *) {
            glassEffect(.regular.interactive(), in: shape)
        } else {
            background(.regularMaterial, in: shape)
        }
    }

    /// Bütün ekranların listesi: sistemin gruplu listesi, belirgin bölüm başlıkları.
    func screenList() -> some View {
        listStyle(.insetGrouped)
            .headerProminence(.increased)
            .listSectionSpacing(20)
            // Sistemin ilk bölümden önce bıraktığı boşluk başlığı içerikten koparıyordu.
            .contentMargins(.top, 8, for: .scrollContent)
            .scrollContentBackground(.hidden)
            .background(Color(.systemGroupedBackground))
    }

    /// Listede kendi görünüşü olan satır: sistemin oku ve zemini görünmez.
    func opens(_ r: Route) -> some View { background { NavigationLink("", value: r).opacity(0) } }

    /// Kart zemini olmayan satır (dönem seçici gibi).
    func bareRow() -> some View {
        listRowBackground(Color.clear).listRowInsets(.init()).listRowSeparator(.hidden)
    }
}

/// Renkli daire içinde simge: her listede aynı boy.
struct RowIcon: View {
    let name: String
    let color: Color
    @ScaledMetric(relativeTo: .headline) private var side = 36

    var body: some View {
        Image(systemName: name)
            .font(.subheadline.weight(.semibold))
            .foregroundStyle(.white)
            .frame(width: side, height: side)
            .background(color, in: .circle)
            .accessibilityHidden(true)
    }
}

/// Bütün listelerin satırı: simge, başlık, alt yazı ve sağda tek değer.
struct ItemRow: View {
    var icon: String?
    var color = Color.blue
    let title: String
    var subtitle: String?
    var value: String?
    /// İzin küçük resmi; varsa simgenin yerini alır.
    var thumb: Path?
    /// Listede küçük resim de varsa simge de o genişlikte durur: başlıklar hizalı kalsın.
    var slot = false
    /// Alt yazının başındaki küçük simge: kaydı yapan cihaz.
    var mark: String?
    /// Başlık iki, alt yazı birkaç satır olabilir; değer başlığın hizasındadır ki
    /// alt yazı satırın tamamına sığsın.
    var tall = false
    @ScaledMetric(relativeTo: .headline) private var wide = 44

    var body: some View {
        HStack(spacing: 12) {
            if let thumb { RouteThumb(path: thumb, color: color, side: wide) } else if let icon { RowIcon(name: icon, color: color).frame(minWidth: slot ? wide : 0) }
            VStack(alignment: .leading, spacing: 2) {
                if tall {
                    HStack(alignment: .firstTextBaseline, spacing: 8) { Text(title).font(.headline).lineLimit(2); Spacer(minLength: 0); amount }
                } else { Text(title).font(.headline).lineLimit(1) }
                if let subtitle { (mark.map { Text(Image(systemName: $0)) + Text(" ") + Text(subtitle) } ?? Text(subtitle)).font(.subheadline).foregroundStyle(.secondary).lineLimit(tall ? 3 : 1) }
            }
            if !tall { Spacer(minLength: 8); amount }
        }
        .contentShape(.rect)
        .alignmentGuide(.listRowSeparatorLeading) { $0[.leading] + (icon == nil ? 0 : slot ? wide + 12 : 48) }
        .accessibilityElement(children: .combine)
    }

    @ViewBuilder private var amount: some View {
        if let value { Text(value).font(.subheadline).foregroundStyle(.secondary).monospacedDigit().lineLimit(1).layoutPriority(1) }
    }
}

/// Gezilen payın yazılışı ve çubuğu.
extension Explored.Share {
    /// Az da olsa gezilen yer %0 görünmez.
    var percent: String { max(part, 0.001).formatted(.percent.precision(.fractionLength(part < 0.0995 ? 1 : 0)).locale(Locale(identifier: "tr"))) }
    static func km2(_ a: Double) -> String { a.formatted(.number.precision(.fractionLength(a < 10 ? 1 : 0))) + " km²" }
}

/// Altında ilerleme çubuğu olan satır.
struct ShareRow: View {
    var icon: String?
    var color = Color.teal
    let title: String
    var subtitle: String?
    let share: Explored.Share?

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            ItemRow(icon: icon, color: color, title: title, subtitle: subtitle, value: share?.percent)
            ProgressView(value: share?.part ?? 0).tint(color).accessibilityHidden(true)
        }
        .padding(.vertical, 2)
    }
}

extension EnvironmentValues {
    /// Paylaşılan resim çizilirken: canlandırma beklenmez.
    @Entry var still = false
    /// Ekran Bugün sekmesinin içinde: başlığı ve geçişi sekme verir.
    @Entry var embedded = false
}

/// Açılan ekranın küçük başlığı; Bugün sekmesinin içindeyken yazılmaz.
private struct ScreenTitle: ViewModifier {
    let title: String
    @Environment(\.embedded) private var embedded

    func body(content: Content) -> some View {
        if embedded { content } else { content.navigationTitle(title).navigationBarTitleDisplayMode(.inline) }
    }
}

extension View {
    func screenTitle(_ t: String) -> some View { modifier(ScreenTitle(title: t)) }
}

/// Rakamları açılışta sıfırdan, sonra eskisinden yenisine dönerek gelen yazı.
struct Rolling: View {
    let text: String
    @State private var on = false
    @Environment(\.still) private var still
    @Environment(\.accessibilityReduceMotion) private var calm
    init(_ t: String) { text = t }

    var body: some View {
        Text(on || still || calm ? text : String(text.map { $0.isNumber ? "0" : $0 }))
            .monospacedDigit()
            .contentTransition(.numericText())
            .animation(calm ? nil : .smooth(duration: 0.8), value: on)
            .animation(calm ? nil : .smooth(duration: 0.5), value: text)
            .task {
                try? await Task.sleep(for: .milliseconds(150))
                on = true
            }
            .accessibilityLabel(text)
    }
}

/// Çizimi bir kez 0'dan 1'e ilerletir; bitince hiçbir şey çalışmaz.
struct Drawn<Content: View>: View {
    var delay = 0.15
    @ViewBuilder let content: (Double) -> Content
    @State private var on = false
    @Environment(\.still) private var still
    @Environment(\.accessibilityReduceMotion) private var calm

    private struct Step: View, Animatable {
        var animatableData: Double
        let content: (Double) -> Content
        var body: some View { content(animatableData) }
    }

    var body: some View {
        Step(animatableData: on || still || calm ? 1 : 0, content: content)
            .onAppear { withAnimation(.easeInOut(duration: 0.9).delay(delay)) { on = true } }
    }
}

/// Kart açılırken aşağıdan hafifçe yerine oturur.
private struct Arrive: ViewModifier {
    let order: Int
    @State private var on = false
    @Environment(\.accessibilityReduceMotion) private var calm

    func body(content: Content) -> some View {
        content
            .opacity(on || calm ? 1 : 0)
            .offset(y: on || calm ? 0 : 24)
            .onAppear { withAnimation(.smooth(duration: 0.5).delay(Double(min(order, 4)) * 0.07)) { on = true } }
    }
}

extension View {
    func arrives(_ order: Int = 0) -> some View { modifier(Arrive(order: order)) }
}

/// Bölüm başlığı; sağında ayrıntı ya da "Tümünü Gör".
struct SectionHead: View {
    let title: String
    var detail: String?
    var all: Route?
    var allTitle = "Tümünü Gör"

    var body: some View {
        HStack(alignment: .firstTextBaseline) {
            Text(title)
            Spacer()
            if let detail { Text(detail).font(.subheadline).fontWeight(.regular).foregroundStyle(.secondary).monospacedDigit() }
            if let all { NavigationLink(allTitle, value: all).font(.subheadline).fontWeight(.regular).foregroundStyle(.blue) }
        }
    }
}

/// Dönem ya da tür seçici: sistemin parçalı düğmesi.
struct Segments<T: Hashable>: View {
    let title: String
    @Binding var selection: T
    let options: [(T, String)]

    var body: some View {
        Picker(title, selection: $selection) { ForEach(options, id: \.0) { Text($0.1).tag($0.0) } }
            .pickerStyle(.segmented)
            .labelsHidden()
    }
}
