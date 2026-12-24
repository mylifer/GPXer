import SwiftUI
import TrackerCore

/// Ortak görünüm: renkler, cam düğmeler, kartlar.
enum Design {
    static let accent = Color(red: 0.18, green: 0.45, blue: 1)
    static let good = Color(UIColor { $0.userInterfaceStyle == .dark ? UIColor(red: 0.30, green: 0.85, blue: 0.47, alpha: 1) : UIColor(red: 0.05, green: 0.58, blue: 0.27, alpha: 1) })
    /// Haritanın üstünde yüzen kart.
    static let panel = Color(UIColor { $0.userInterfaceStyle == .dark ? UIColor(red: 0.085, green: 0.09, blue: 0.105, alpha: 1) : .systemBackground })
    static let line = Color.primary.opacity(0.13)

    static let passport = LinearGradient(colors: [Color(red: 0.12, green: 0.30, blue: 0.93), Color(red: 0.36, green: 0.22, blue: 0.86), Color(red: 0.55, green: 0.20, blue: 0.78)], startPoint: .topLeading, endPoint: .bottomTrailing)
    static let ember = LinearGradient(colors: [Color(red: 0.93, green: 0.33, blue: 0.26), Color(red: 0.74, green: 0.12, blue: 0.27)], startPoint: .topLeading, endPoint: .bottomTrailing)
    static let sea = LinearGradient(colors: [Color(red: 0.02, green: 0.50, blue: 0.56), Color(red: 0.02, green: 0.32, blue: 0.52)], startPoint: .topLeading, endPoint: .bottomTrailing)
    static let forest = LinearGradient(colors: [Color(red: 0.10, green: 0.52, blue: 0.33), Color(red: 0.04, green: 0.33, blue: 0.30)], startPoint: .topLeading, endPoint: .bottomTrailing)
    static let dusk = LinearGradient(colors: [Color(red: 0.72, green: 0.38, blue: 0.10), Color(red: 0.55, green: 0.20, blue: 0.24)], startPoint: .topLeading, endPoint: .bottomTrailing)
}

extension String {
    /// Türkçe büyük harf: "istanbul" → "İSTANBUL".
    var caps: String { uppercased(with: Locale(identifier: "tr")) }
}

extension View {
    /// iOS 26'da sıvı cam, öncesinde buzlu zemin.
    @ViewBuilder func glass(_ shape: some Shape = Capsule()) -> some View {
        if #available(iOS 26, *) {
            glassEffect(.regular.interactive(), in: shape)
        } else {
            background(.regularMaterial, in: shape).overlay { shape.stroke(Design.line, lineWidth: 0.5) }
        }
    }

    /// İnce çerçeveli kart.
    func outlined(_ radius: CGFloat = 20) -> some View {
        background(Color.primary.opacity(0.035), in: .rect(cornerRadius: radius)).overlay { RoundedRectangle(cornerRadius: radius).stroke(Design.line, lineWidth: 1) }
    }

    /// Kart içindeki liste satırı: zeminsiz, kenardan 20 punto.
    func panelRow(_ v: CGFloat = 6) -> some View {
        listRowBackground(Color.clear).listRowSeparator(.hidden).listRowInsets(.init(top: v, leading: 20, bottom: v, trailing: 20))
    }

    /// Yüzen kartın içindeki liste.
    func panelList() -> some View {
        listStyle(.plain).scrollContentBackground(.hidden).background(Design.panel).environment(\.defaultMinListRowHeight, 10)
    }
}

/// Küçük, aralıklı büyük harf başlık: "PER, 24 ARALIK".
struct Overline: View {
    let text: String
    init(_ t: String) { text = t }
    var body: some View { Text(text.caps).font(.footnote.weight(.semibold)).foregroundStyle(.secondary).kerning(0.3) }
}

/// Renkli yuvarlak içinde simge.
struct RoundIcon: View {
    let name: String
    let color: Color
    var side: CGFloat = 34
    var body: some View {
        Image(systemName: name).font(.system(size: side * 0.44, weight: .bold)).foregroundStyle(.white).frame(width: side, height: side).background(color.gradient, in: .circle)
    }
}

/// İki sütunlu küçük bilgi kartı.
struct FactCard: View {
    let title: String
    let value: String
    var icon: String?
    var color = Color.secondary

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack(spacing: 5) {
                if let icon { Image(systemName: icon).foregroundStyle(color) }
                Text(title).lineLimit(1)
            }
            .font(.subheadline).foregroundStyle(.secondary)
            Text(value).font(.title3.weight(.semibold)).monospacedDigit().lineLimit(1).minimumScaleFactor(0.6)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(14)
        .outlined()
    }
}

/// Seçilebilen hap düğme.
struct Pill: View {
    let title: String
    let on: Bool
    let action: () -> Void
    var body: some View {
        Button(action: action) {
            Text(title).font(.subheadline.weight(.semibold)).padding(.horizontal, 15).padding(.vertical, 9)
                .foregroundStyle(on ? Color(UIColor.systemBackground) : .primary)
                .background(on ? AnyShapeStyle(Color.primary) : AnyShapeStyle(Color.primary.opacity(0.09)), in: .capsule)
        }
        .buttonStyle(.plain)
        .accessibilityAddTraits(on ? .isSelected : [])
    }
}

/// Kart resme çevrilirken düğmeleri çizilmez.
private struct PicturingKey: EnvironmentKey { static let defaultValue = false }
extension EnvironmentValues {
    var picturing: Bool { get { self[PicturingKey.self] } set { self[PicturingKey.self] = newValue } }
}

/// Pasaport'taki renkli kart. Köşesindeki düğme kartı resim olarak paylaşır.
struct ColorCard<Content: View>: View {
    let fill: LinearGradient
    let title: String
    let sub: String
    @ViewBuilder let content: () -> Content
    @Environment(\.picturing) private var picturing
    @State private var shared: Picture?

    private struct Picture: Identifiable { let id = UUID(); let url: URL }

    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            HStack(alignment: .top) {
                VStack(alignment: .leading, spacing: 3) {
                    Text(title.caps).font(.system(.title2, weight: .heavy).width(.condensed))
                    Text(sub.caps).font(.caption.weight(.semibold)).kerning(1.1).opacity(0.72)
                }
                Spacer()
                if picturing {
                    Text("GPXer").font(.caption.bold()).opacity(0.7)
                } else {
                    Button("Resim olarak paylaş", systemImage: "square.and.arrow.up") { share() }
                        .labelStyle(.iconOnly).font(.body.weight(.semibold)).frame(width: 36, height: 36).background(.white.opacity(0.18), in: .circle)
                }
            }
            content()
        }
        .buttonStyle(.plain)
        .foregroundStyle(.white)
        .padding(20)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(fill, in: .rect(cornerRadius: 28))
        .sheet(item: $shared) { ShareSheet(items: [$0.url]) }
    }

    private func share() {
        let r = ImageRenderer(content: ColorCard(fill: fill, title: title, sub: sub, content: content).environment(\.picturing, true).frame(width: 390).environment(\.locale, .current))
        r.scale = 3
        guard let d = r.uiImage?.pngData() else { return }
        let u = URL.temporaryDirectory.appending(path: "GPXer-pasaport.png")
        guard (try? d.write(to: u, options: .atomic)) != nil else { return }
        shared = Picture(url: u)
    }
}

/// Renkli karttaki büyük sayı ve etiketi.
struct BigStat: View {
    let label: String
    let value: String
    var big = false
    var body: some View {
        VStack(alignment: .leading, spacing: 1) {
            Text(label.caps).font(.caption.weight(.semibold)).kerning(0.6).opacity(0.72)
            Text(value).font(.system(size: big ? 46 : 27, weight: .semibold)).monospacedDigit().lineLimit(1).minimumScaleFactor(0.5)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }
}

/// Kartın altındaki yarı saydam düğme görünümü.
struct CardButton: View {
    let title: String
    @Environment(\.picturing) private var picturing
    var body: some View {
        if !picturing {
            HStack { Text(title).font(.body.weight(.semibold)); Spacer(); Image(systemName: "chevron.right").font(.footnote.bold()).opacity(0.7) }
                .padding(.horizontal, 16).padding(.vertical, 13).background(.white.opacity(0.17), in: .rect(cornerRadius: 15)).contentShape(.rect)
        }
    }
}
