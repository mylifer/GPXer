import SwiftUI
import TrackerCore

/// Kaydın denetimi: telefon, çizdiği yolu kendi ölçümleriyle karşılaştırır. Biten gün
/// arka planda bir kez denetlenir; süren gün yalnızca istenince (günlüğün tamamı okunur).
struct AuditSection: View {
    let day: String
    let live: Bool
    let show: (TrackAudit.Issue) -> Void
    @State private var fresh: TrackAudit?
    @State private var busy = false
    /// Benzetici denemesi: `-in denetim -denetim YES` listeyi açık gösterir.
    @State private var open = UserDefaults.standard.bool(forKey: "denetim") || Nav.shared.seek == "denetim"

    private var audit: TrackAudit? { live ? fresh : History.shared.audits[day] }

    var body: some View {
        if live || (audit?.fixes ?? 0) > 0 {
            Section {
                if let a = audit {
                    if a.issues.isEmpty { head(a).id("denetim") } else {
                        DisclosureGroup(isExpanded: $open) {
                            ForEach(a.issues.indices, id: \.self) { i in
                                Button { show(a.issues[i]) } label: { row(a.issues[i]) }.buttonStyle(.plain).accessibilityHint("Haritada gösterir")
                            }
                        } label: { head(a) }.id("denetim")
                    }
                    ShareLink(item: a.summary(title: day + " · " + Self.version)) { Label("Özeti Gönder", systemImage: "square.and.arrow.up") }
                }
                // Benzetici denemesi: `-in denetim -denetimGoster YES` ilk satırın haritadaki yerini açar.
                if let first = audit?.issues.first, UserDefaults.standard.bool(forKey: "denetimGoster") {
                    Color.clear.frame(height: 1).task { try? await Task.sleep(for: .seconds(3)); show(first) }
                }
                if live { Button(audit == nil ? "Kaydı Denetle" : "Yeniden Denetle", systemImage: "checkmark.shield") { Task { await check() } }.disabled(busy) }
            } header: { Text("Kayıt Denetimi") } footer: { Text((audit?.count(.guessed) ?? 0) > 0 ? "Haritada soluk çizilen yerlerde uydu yoktu; yol tahmindir. " + Self.about : Self.about) }
        }
    }

    private static let about = "Çizilen yol, telefonun kesin ölçümleriyle karşılaştırılır. Özette konum yoktur; yalnızca saat ve metre vardır."

    private func check() async {
        guard !busy, let d = LogStore.date(day) else { return }
        busy = true
        fresh = await Task.detached(priority: .userInitiated) { LogStore.audit(localDay: d) }.value
        busy = false
    }

    private func head(_ a: TrackAudit) -> some View {
        let near = "Çizgi ölçümlerin \(a.median.formatted(.number.precision(.fractionLength(1)))) m yakınında"
        return ItemRow(icon: a.faults == 0 ? "checkmark" : "exclamationmark", color: a.faults == 0 ? .green : .orange,
                       title: a.fixes == 0 ? "Kesin Ölçüm Yok" : a.faults == 0 ? "Kayıt Düzgün" : "\(a.faults) Yere Bakılmalı", subtitle: a.fixes == 0 ? nil : near)
    }

    private func row(_ i: TrackAudit.Issue) -> some View {
        let (title, detail) = switch i.kind {
        case .off: ("Çizgi Kaymış", "en çok \(Fmt.distance(i.meters))")
        case .spur: ("Fazladan Uç", Fmt.distance(i.meters))
        case .cut: ("Kayıt Kopuk", Fmt.distance(i.meters))
        case .guessed: ("Uydu Yok, Yol Tahmini", Fmt.distance(i.meters))
        case .jump: ("Sıçrama", Fmt.distance(i.meters))
        }
        let a = Fmt.clock(i.from), b = Fmt.clock(i.to)
        return ItemRow(title: title, subtitle: a == b ? a : "\(a) – \(b)", value: detail)
    }

    private static var version: String { Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String ?? "" }
}
