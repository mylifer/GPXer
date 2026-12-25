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

    var body: some View {
        HStack(spacing: 12) {
            if let icon { RowIcon(name: icon, color: color) }
            VStack(alignment: .leading, spacing: 2) {
                Text(title).font(.headline).lineLimit(1)
                if let subtitle { Text(subtitle).font(.subheadline).foregroundStyle(.secondary).lineLimit(1) }
            }
            Spacer(minLength: 8)
            if let value { Text(value).font(.subheadline).foregroundStyle(.secondary).monospacedDigit().lineLimit(1).layoutPriority(1) }
        }
        .contentShape(.rect)
        .alignmentGuide(.listRowSeparatorLeading) { $0[.leading] + (icon == nil ? 0 : 48) }
        .accessibilityElement(children: .combine)
    }
}

/// Yan yana en çok üç ölçü: "Yol 12,4 km | Yolda 48 dk".
struct MetricRow: View {
    let items: [(label: String, value: String)]
    init(_ i: [(label: String, value: String)]) { items = i }

    var body: some View {
        HStack(alignment: .top, spacing: 12) {
            ForEach(items, id: \.label) { i in
                VStack(alignment: .leading, spacing: 2) {
                    Text(i.label).font(.subheadline).foregroundStyle(.secondary)
                    Text(i.value).font(.title3.weight(.semibold)).monospacedDigit()
                }
                .lineLimit(1)
                .minimumScaleFactor(0.7)
                .frame(maxWidth: .infinity, alignment: .leading)
                .accessibilityElement(children: .combine)
            }
        }
        .padding(.vertical, 2)
    }
}

/// Bölüm başlığı; sağında ayrıntı ya da "Tümünü Gör".
struct SectionHead: View {
    let title: String
    var detail: String?
    var all: Route?

    var body: some View {
        HStack(alignment: .firstTextBaseline) {
            Text(title)
            Spacer()
            if let detail { Text(detail).font(.subheadline).fontWeight(.regular).foregroundStyle(.secondary).monospacedDigit() }
            if let all { NavigationLink("Tümünü Gör", value: all).font(.subheadline).fontWeight(.regular).foregroundStyle(.blue) }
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
