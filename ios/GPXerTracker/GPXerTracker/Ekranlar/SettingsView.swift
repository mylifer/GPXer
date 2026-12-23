import SwiftUI
import TrackerCore

struct SettingsView: View {
    @AppStorage(Lock.key) private var lock = false
    @State private var alerts = Alerts.enabled
    @State private var districts = Alerts.districtsEnabled
    @State private var picking = false
    @State private var place: NamedPlace?
    private var transfer: Transfer { .shared }

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    Button { picking = true } label: { LabeledContent("Klasör", value: transfer.folderName ?? "Seç…") }.tint(.primary)
                    if transfer.folderName != nil { Button("Aktarmayı kapat", role: .destructive) { transfer.turnOff() } }
                    if let e = transfer.error { Text(e).font(.footnote).foregroundStyle(.orange) }
                } header: { Text("Masaüstüne aktarma") } footer: {
                    Text(transfer.folderName == nil
                        ? "iCloud Drive'da bir klasör seçin. Biten her günün GPX'i gece oraya yazılır; masaüstü GPXer'da Ayarlar → İzlenen klasörler'e aynı klasörü ekleyin."
                        : "\(transfer.sent.count) gün aktarıldı. Süren gün, bitince yazılır.")
                }
                Section {
                    Toggle("Kayıt durursa uyar", isOn: $alerts)
                    Toggle("Yeni ilçeye girince haber ver", isOn: $districts)
                } header: { Text("Bildirimler") } footer: { Text("Uygulama 45 dakika ses vermezse ya da kayıt kapalı unutulursa bildirim gelir.") }
                Section {
                    Toggle("Face ID ile kilitle", isOn: .init(get: { lock }, set: { on in
                        // Açmak da kapatmak da telefon sahibini ister.
                        Task { if await Lock.ask(on ? "Kilidi etkinleştirmek için" : "Kilidi kaldırmak için") { lock = on } }
                    }))
                } header: { Text("Gizlilik") } footer: { Text("Kilit yalnızca ekranı örter; kayıt sürer.") }
                Section {
                    ForEach(AppData.shared.places) { p in
                        Button { place = p } label: {
                            HStack { Text(p.name); Spacer(); if p.private { Image(systemName: "eye.slash").foregroundStyle(.secondary) } }
                        }
                        .tint(.primary)
                    }
                    if AppData.shared.places.isEmpty { Text("Günler'de bir duruşa dokunup ad verin.").foregroundStyle(.secondary) }
                } header: { Text("Yerler") }
                Section { LabeledContent("Sürüm", value: version) }
            }
            .navigationTitle("Ayarlar")
            .onChange(of: alerts) { _, v in Alerts.enabled = v; if v { Alerts.ask() } }
            .onChange(of: districts) { _, v in Alerts.districtsEnabled = v; if v { Alerts.ask() } }
            .fileImporter(isPresented: $picking, allowedContentTypes: [.folder]) { if case .success(let u) = $0 { transfer.choose(u) } }
            .sheet(item: $place) { PlaceSheet(place: $0) }
        }
    }

    private var version: String {
        let i = Bundle.main.infoDictionary
        return "\(i?["CFBundleShortVersionString"] ?? "") (\(i?["CFBundleVersion"] ?? ""))"
    }
}
