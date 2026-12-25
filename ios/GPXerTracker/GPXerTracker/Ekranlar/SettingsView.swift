import SwiftUI
import TrackerCore

struct SettingsView: View {
    @AppStorage(Lock.key) private var lock = false
    @State private var alerts = Alerts.enabled
    @State private var districts = Alerts.districtsEnabled
    @State private var live = LiveTrip.enabled
    @State private var picking = false
    @State private var place: NamedPlace?
    @State private var backup: BackupSheet.Purpose?
    @Environment(\.dismiss) private var dismiss
    private var transfer: Transfer { .shared }
    private var vault: Backup { .shared }
    private var archive: Archive { .shared }

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    Button { picking = true } label: { LabeledContent("Klasör", value: transfer.folderName ?? "Seç…") }.tint(.primary)
                    if transfer.folderName != nil {
                        Toggle("Bilgisayardaki Kayıtları Göster", isOn: .init(get: { archive.folderName != nil && !archive.hidden }, set: {
                            archive.hidden = !$0
                            if $0, archive.folderName == nil { archive.useMain() }
                        }))
                        if !archive.usesMain, !archive.hidden, let n = archive.folderName { LabeledContent("İzlerin Ayrı Klasörü", value: n) }
                        Button("GPXer Klasörünü Bırak", role: .destructive) { transfer.turnOff() }
                    }
                    if let e = transfer.error { Text(e).font(.footnote).foregroundStyle(.orange) }
                } header: { Text("GPXer Klasörü") } footer: {
                    Text(transfer.folderName == nil
                        ? "iCloud Drive'da tek bir klasör seçin; bilgisayardaki GPXer'da da Ayarlar → GPXer klasörü'nde aynısını seçin. Günleriniz oraya yazılır; yerler, notlar ve ulaşım türleri iki yönlü eşitlenir."
                        : "\(transfer.sent.count) gün aktarıldı. \(today) " + sync)
                }
                Section {
                    if vault.isOn {
                        LabeledContent("Klasör", value: vault.folderName ?? "")
                        LabeledContent("Son Yedek", value: vault.last?.formatted(date: .abbreviated, time: .shortened) ?? "–")
                        Button("Şimdi Yedekle") { vault.now() }.disabled(vault.busy)
                        Button("Yedeklemeyi Kapat", role: .destructive) { vault.turnOff() }
                    } else { Button("Şifreli Yedeği Aç…") { backup = .enable } }
                    Button("Yedekten Geri Yükle…") { backup = .restore }
                    if let s = vault.status { HStack { ProgressView(); Text(s) } }
                    if let e = vault.error { Text(e).font(.footnote).foregroundStyle(.orange) }
                } header: { Text("Yedek") } footer: {
                    Text("Bütün kayıtlarınız, yalnızca sizin bildiğiniz parolayla şifrelenip seçtiğiniz klasöre yazılır. Yeni telefonda aynı klasör ve parolayla geri gelir.")
                }
                Section {
                    Toggle("Kayıt Durursa Uyar", isOn: $alerts)
                    Toggle("Yeni İlçeye Girince Bildir", isOn: $districts)
                } header: { Text("Bildirimler") } footer: { Text("Kayıt 45 dakika kesilirse ya da kapalı unutulursa bildirim gelir.") }
                Section {
                    Toggle("Yolculuğu Kilit Ekranında Göster", isOn: $live)
                } footer: {
                    Text("Yolculuğun mesafesi ve süresi kilit ekranında ve Dynamic Island'da görünür. iOS bunu yalnızca uygulama açıkken başlatır; evden çıkmadan uygulamayı bir kez açın ya da Kısayollar'dan başlatın.")
                }
                Section {
                    Toggle("Face ID ile Kilitle", isOn: .init(get: { lock }, set: { on in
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
                    if AppData.shared.places.isEmpty { Text("Henüz yok").foregroundStyle(.secondary) }
                } header: { Text("Ad Verilen Yerler") } footer: { Text("Bir günün akışında duruşa dokunup ad verebilirsiniz.") }
                Section {
                    LabeledContent("Arka Planda", value: LoadMeter.shared.summary)
                    LabeledContent("Telefonun Isısı", value: LoadMeter.shared.heat)
                } header: { Text("Telefona Yükü, Son 24 Saat") } footer: { Text("Arka planda işlemci %5'in altındaysa telefondaki yavaşlamanın nedeni büyük olasılıkla bu uygulama değildir.") }
                Section { LabeledContent("Sürüm", value: version) }
            }
            .navigationTitle("Ayarlar")
            .toolbar { ToolbarItem(placement: .confirmationAction) { Button("Bitti") { dismiss() } } }
            .onChange(of: alerts) { _, v in Alerts.enabled = v; if v { Alerts.ask() } }
            .onChange(of: districts) { _, v in Alerts.districtsEnabled = v; if v { Alerts.ask() } }
            .onChange(of: live) { _, v in LiveTrip.enabled = v; if v { Recorder.shared.live(start: true) } else { LiveTrip.end() } }
            .fileImporter(isPresented: $picking, allowedContentTypes: [.folder]) { if case .success(let u) = $0 { transfer.choose(u) } }
            .sheet(item: $place) { PlaceSheet(place: $0) }
            .sheet(item: $backup) { BackupSheet(purpose: $0) }
        }
    }

    private var today: String {
        if let d = transfer.todaySent { return "Bugünün son gönderimi: \(d.formatted(date: .omitted, time: .shortened))." }
        return PhoneSync.shared.desktopLive ? "Süren gün yolda birkaç dakikada bir gönderilir." : "Süren günün de gitmesi için bilgisayardaki GPXer'ı güncelleyin."
    }

    private var sync: String {
        if let e = PhoneSync.shared.error { return "Eşitlenemedi: \(e)" }
        return PhoneSync.shared.desktopReplaces
            ? "Yerler, notlar ve ulaşım türleri bilgisayarla iki yönlü eşitleniyor."
            : "Bilgisayardaki GPXer'da Ayarlar → GPXer klasörü'nde aynı klasörü seçip “iPhone ile eşitle”yi açınca yerler, notlar ve ulaşım türleri de iki yönlü eşitlenir."
    }

    private var version: String {
        let i = Bundle.main.infoDictionary
        return "\(i?["CFBundleShortVersionString"] ?? "") (\(i?["CFBundleVersion"] ?? ""))"
    }
}

/// Yedek klasörü ve parolası.
struct BackupSheet: View {
    enum Purpose: String, Identifiable { case enable, restore; var id: String { rawValue } }

    let purpose: Purpose
    @State private var folder: URL?
    @State private var password = ""
    @State private var again = ""
    @State private var picking = false
    @State private var done = false
    @Environment(\.dismiss) private var dismiss
    private var vault: Backup { .shared }

    private var ready: Bool { folder != nil && password.count >= 8 && (purpose == .restore || password == again) && !vault.busy }

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    Button { picking = true } label: { LabeledContent("Klasör", value: folder?.lastPathComponent ?? "Seç…") }.tint(.primary)
                } footer: { Text(purpose == .enable ? "iCloud Drive'da bir klasör önerilir." : "İçinde GPXer-yedek bulunan klasörü seçin.") }
                Section {
                    SecureField("Parola (en az 8 karakter)", text: $password).textContentType(purpose == .enable ? .newPassword : .password)
                    if purpose == .enable { SecureField("Parola, yeniden", text: $again).textContentType(.newPassword) }
                } footer: {
                    if purpose == .enable { Text("Parola hiçbir yere gönderilmez. Unutursanız yedek açılamaz; bir yere not edin.") }
                    else { Text("Bu telefondaki kayıtlar silinmez, eksikler eklenir.") }
                }
                if let s = vault.status { HStack { ProgressView(); Text(s) } }
                if let e = vault.error { Text(e).foregroundStyle(.orange) }
                if done { Label("Geri yüklendi", systemImage: "checkmark.circle.fill").foregroundStyle(.green) }
            }
            .navigationTitle(purpose == .enable ? "Şifreli Yedek" : "Geri Yükle")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button(done ? "Kapat" : "Vazgeç") { dismiss() } }
                ToolbarItem(placement: .confirmationAction) { Button(purpose == .enable ? "Yedekle" : "Geri Yükle") { run() }.disabled(!ready) }
            }
            .interactiveDismissDisabled(vault.busy)
            .fileImporter(isPresented: $picking, allowedContentTypes: [.folder]) { if case .success(let u) = $0 { folder = u } }
        }
    }

    private func run() {
        guard let u = folder else { return }
        Task {
            if purpose == .enable { if await vault.enable(folder: u, password: password) { dismiss() } } else { done = await vault.restore(folder: u, password: password) }
        }
    }
}
