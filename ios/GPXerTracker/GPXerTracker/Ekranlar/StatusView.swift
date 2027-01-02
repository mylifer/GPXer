import SwiftUI
import TrackerCore

/// Kayıt Durumu: yola çıkmadan telefon kayda hazır mı, geçen günlerin kaydı düzgün mü.
struct StatusView: View {
    @State private var checks: [ReadyCheck] = []
    @State private var all = false
    @Environment(\.scenePhase) private var phase
    @Environment(\.openURL) private var openURL
    private var recorder: Recorder { .shared }

    var body: some View {
        let report = AuditReport(History.shared.audits), bad = checks.filter { $0.advice != nil }
        List {
            if !checks.isEmpty {
                Section {
                    ItemRow(icon: bad.isEmpty ? "checkmark" : "exclamationmark", color: bad.isEmpty ? .green : .orange, title: bad.isEmpty ? "Kayda Hazır" : "\(bad.count) Şey Düzeltilmeli", subtitle: bad.isEmpty ? "Telefon yola çıkmaya uygun" : nil)
                    ForEach(bad + checks.filter { $0.advice == nil }) { c in
                        LabeledContent {
                            Text(c.value).foregroundStyle(c.advice == nil ? AnyShapeStyle(.secondary) : AnyShapeStyle(.orange)).monospacedDigit()
                        } label: {
                            Text(c.title)
                            if let a = c.advice { Text(a) }
                        }
                    }
                    if bad.contains(where: { $0.fix == .recording }) { Button("Kaydı Başlat") { recorder.start(); look() } }
                    if bad.contains(where: { $0.fix == .settings }) { Button("iPhone Ayarları'nı Aç") { if let u = URL(string: UIApplication.openSettingsURLString) { openURL(u) } } }
                } header: { Text("Yola Çıkış Kontrolü") }
            }
            card(report)
        }
        .screenList()
        .navigationTitle("Kayıt Durumu")
        .navigationBarTitleDisplayMode(.inline)
        // Ayarlar'dan dönünce yeniden bakılır.
        .task(id: phase) { if phase == .active { look() } }
    }

    private func look() { checks = ReadyCheck.all() }

    @ViewBuilder private func card(_ r: AuditReport) -> some View {
        if r.days.isEmpty {
            Section("Kayıt Karnesi") { Text(History.shared.loading ? "Okunuyor…" : "Yola çıkılan ilk gün bitince burada görünür.").foregroundStyle(.secondary) }
        } else {
            Section {
                FactGrid(facts: [Fact(label: "Düzgün Gün", value: "\(r.clean) / \(r.days.count)")] + (r.median.map { [Fact(label: "Çizginin Uzaklığı", value: Self.meters($0))] } ?? []))
                ShareLink(item: r.summary(title: Self.version, notes: notes)) { Label("Özeti Gönder", systemImage: "square.and.arrow.up") }
            } header: { SectionHead(title: "Kayıt Karnesi", detail: "Son \(r.days.count) gün") } footer: {
                Text("Çizilen yol, telefonun kesin ölçümleriyle karşılaştırılır. Özette konum yoktur; yalnızca saat, metre ve telefonun durumu vardır.")
            }
            let shown = all ? r.days : Array(r.faulty.prefix(10))
            Section {
                ForEach(shown) { d in Button { open(d.day) } label: { row(d) }.buttonStyle(.plain).accessibilityHint("Günü açar") }
                if all || r.days.count > shown.count { Button(all ? "Yalnızca Bakılacakları Göster" : "Bütün Günleri Göster") { all.toggle() } }
            } header: { Text(all ? "Günler" : r.faulty.isEmpty ? "Bakılacak Gün Yok" : "Bakılacak Günler") }
        }
    }

    private func row(_ d: AuditReport.Day) -> some View {
        let n = d.audit.faults, guessed = d.audit.count(.guessed)
        return ItemRow(icon: n == 0 ? "checkmark" : "exclamationmark", color: n == 0 ? .green : .orange, title: LogStore.date(d.day).map(Fmt.day) ?? d.day,
                       subtitle: n > 0 ? "\(n) yere bakılmalı" : guessed > 0 ? "\(guessed) yerde uydu yoktu" : "Düzgün", value: d.audit.fixes > 0 ? Self.meters(d.audit.median) : nil)
    }

    /// Günün ekranı, altındaki denetim bölümüne kaymış olarak açılır.
    private func open(_ day: String) {
        let nav = Nav.shared
        nav.settings = false
        nav.seek = "denetim"
        nav.push(.day(day))
    }

    /// Telefonun o anki durumu ve belleğin neye gittiği: hatanın nedeni çoğu kez buradan anlaşılır.
    private var notes: [String] {
        (checks.isEmpty ? [] : [checks.map { "\($0.title): \($0.value)" }.joined(separator: " · ")]) + (LoadMeter.shared.peak.map { [$0] } ?? []) + [Self.size]
    }

    /// Bellekte duran izlerin boyu.
    private static var size: String {
        func text(_ l: [PackedLines]) -> String { "\(l.count), \(l.reduce(0) { $0 + $1.values } / 2) nokta, \(l.reduce(0) { $0 + $1.bytes } / 1024) KB" }
        return "arşiv \(text(Archive.shared.records.map(\.packed))); gün \(text(Array(History.shared.lines.values)))"
    }

    private static func meters(_ m: Double) -> String { m.formatted(.number.precision(.fractionLength(1))) + " m" }
    private static var version: String { Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String ?? "" }
}
