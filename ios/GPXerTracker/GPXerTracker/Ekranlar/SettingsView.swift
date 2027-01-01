import SwiftUI
import TrackerCore

/// Uygulamanın bütün ayarları: kayıt, görünüm, bildirimler, veriler, gizlilik.
struct SettingsView: View {
    @AppStorage(Lock.key) private var lock = false
    @AppStorage(Theme.key) private var theme = Theme.system
    @AppStorage(Recorder.markKey) private var hidesMark = true
    @State private var alerts = Alerts.enabled
    @State private var districts = Alerts.districtsEnabled
    @State private var denied = false
    @State private var live = LiveTrip.enabled
    @State private var confirmStop = false
    /// Benzetici denemesi: `-ac cizgiler`.
    @State private var lines = UserDefaults.standard.string(forKey: "ac") == "cizgiler"
    @Bindable private var stage = MapStage.shared
    @Bindable private var recorder = Recorder.shared
    @Bindable private var archive = Archive.shared
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    Toggle(isOn: .init(get: { recorder.recording }, set: { $0 ? recorder.start() : (confirmStop = true) })) { SettingLabel("Konum Kaydı", "location.fill", .green) }
                    Toggle(isOn: $live) { SettingLabel("Kilit Ekranında Göster", "lock.iphone", .blue) }
                    link("Kayıt Durumu", "checkmark.shield.fill", .green, recorder.recording ? "Hazır" : "", !recorder.warnings.isEmpty) { StatusView() }
                } header: { Text("Kayıt") } footer: {
                    Text("Bugünün yolu ve saatleri kilit ekranında ve Dynamic Island'da görünür; Island'ı büyütmek için basılı tutun. iOS bunu yalnızca uygulama açıkken başlatır, sekiz saat sonra kaldırır.\(live && recorder.recording ? "\n\nŞu an: \(LiveTrip.status)" : "")")
                }
                Section {
                    Toggle(isOn: $hidesMark) { SettingLabel("Konum İşaretini Gizle", "location.slash.fill", .blue) }
                } footer: { Text("iPhone'un konum işareti Island'ın ortasını kaplar ve kartın büyümesini engeller. Arka planda kayıt kesilirse bunu kapatın.") }
                Section("Görünüm") {
                    Picker(selection: $theme) { ForEach(Theme.allCases, id: \.self) { Text($0.title).tag($0) } } label: { SettingLabel("Tema", "circle.lefthalf.filled", .indigo) }
                    Picker(selection: $stage.look) { ForEach(MapLook.allCases, id: \.self) { Text($0.title).tag($0) } } label: { SettingLabel("Harita", "map.fill", .teal) }
                    link("Harita Çizgileri", "scribble.variable", .blue, stage.lineLook.style.title) { LineSettings() }
                    Toggle(isOn: $recorder.showsRaw) { SettingLabel("Ham GPS Ölçümleri", "circle.dotted", .red) }
                }
                Section {
                    Toggle(isOn: $archive.inPassport) { SettingLabel("Bilgisayardakileri de Say", "desktopcomputer", .indigo) }
                        .disabled(!archive.showing)
                } header: { Text("Pasaport") } footer: {
                    Text(!archive.showing
                        ? "Bilgisayardaki kayıtlar şu an hiç gösterilmiyor; önce aşağıda, GPXer Klasörü'nden açın."
                        : "Kapalıyken Pasaport yalnızca iPhone ile kaydedilen günleri sayar. Harita ve Geçmiş değişmez.")
                }
                Section {
                    Toggle(isOn: $alerts) { SettingLabel("Kayıt Durursa Uyar", "exclamationmark.triangle.fill", .orange) }
                    Toggle(isOn: $districts) { SettingLabel("Yeni İlçeye Girince Bildir", "mappin.and.ellipse", .pink) }
                } header: { Text("Bildirimler") } footer: {
                    Text(denied
                        ? "iPhone'un Ayarlar uygulamasında bu uygulamanın bildirimleri kapalı; ikisi de gelmez."
                        : "Kayıt 45 dakika kesilirse ya da kapalı unutulursa, bir de telefonla bir ilçeye ilk girişinizde bildirim gelir.")
                }
                Section("Veriler") {
                    link("GPXer Klasörü", "folder.fill", .blue, Transfer.shared.folderName ?? "Seçilmedi", Transfer.shared.error != nil) { FolderSettings() }
                    link("Yedek", "externaldrive.fill", .gray, Backup.shared.isOn ? "Açık" : "Kapalı", Backup.shared.error != nil) { BackupSettings() }
                    link("Ad Verilen Yerler", "mappin", .orange, AppData.shared.places.count.formatted()) { PlaceSettings() }
                    link("Sağlık'taki Rotalar", "heart.fill", .red, HealthRoutes.shared.enabled ? "Açık" : "Kapalı") { HealthSettings() }
                    Toggle(isOn: .init(get: { PhotoLife.shared.enabled }, set: { on in Task { await PhotoLife.shared.turn(on) } })) { SettingLabel("Fotoğraflardan Geçmiş", "photo.fill", .pink) }
                }
                Section {
                    Toggle(isOn: .init(get: { lock }, set: { on in
                        // Açmak da kapatmak da telefon sahibini ister.
                        Task { if await Lock.ask(on ? "Kilidi etkinleştirmek için" : "Kilidi kaldırmak için") { lock = on } }
                    })) { SettingLabel("Face ID ile Kilitle", "faceid", .green) }
                } header: { Text("Gizlilik") } footer: { Text("Kilit yalnızca ekranı örter; kayıt sürer.") }
                Section {
                    LabeledContent("Ekran Açıkken", value: LoadMeter.shared.frontSummary)
                    LabeledContent("Arka Planda", value: LoadMeter.shared.summary)
                    LabeledContent("Telefonun Isısı", value: LoadMeter.shared.heat)
                } header: { Text("Telefona Yükü, Son 24 Saat") } footer: { Text("Arka planda işlemci %5'in altındaysa telefondaki yavaşlamanın nedeni büyük olasılıkla bu uygulama değildir.") }
                Section { LabeledContent("Sürüm", value: version) } footer: { Text("Yol verisi: © OpenStreetMap katkıcıları, Overture Maps.") }
            }
            .navigationTitle("Ayarlar")
            .navigationDestination(isPresented: $lines) { LineSettings() }
            .toolbar { ToolbarItem(placement: .confirmationAction) { Button("Bitti") { dismiss() } } }
            .task { denied = await Alerts.denied() }
            .onChange(of: hidesMark) { recorder.markChanged() }
            .onChange(of: theme) { _, t in t.apply() }
            .onChange(of: alerts) { _, v in Alerts.enabled = v; if v { Alerts.ask() } }
            .onChange(of: districts) { _, v in Alerts.districtsEnabled = v; if v { Alerts.ask() } }
            .onChange(of: live) { _, v in LiveTrip.enabled = v; if v { Recorder.shared.live(start: true) } else { LiveTrip.end() } }
            .confirmationDialog("Konum kaydı kapatılsın mı?", isPresented: $confirmStop, titleVisibility: .visible) {
                Button("Kaydı Kapat", role: .destructive) { recorder.stop() }
            } message: { Text("Yeniden açana kadar gittiğiniz yerler kaydedilmez.") }
        }
    }

    private func link(_ title: String, _ icon: String, _ color: Color, _ value: String, _ problem: Bool = false, @ViewBuilder to screen: () -> some View) -> some View {
        NavigationLink(destination: screen) {
            LabeledContent {
                if problem { Image(systemName: "exclamationmark.triangle.fill").foregroundStyle(.orange).accessibilityLabel("Sorun var") } else { Text(value).lineLimit(1) }
            } label: { SettingLabel(title, icon, color) }
        }
    }

    private var version: String {
        let i = Bundle.main.infoDictionary
        return "\(i?["CFBundleShortVersionString"] ?? "") (\(i?["CFBundleVersion"] ?? ""))"
    }
}

/// Renkli simgeli ayar adı.
private struct SettingLabel: View {
    let title: String, icon: String, color: Color
    @ScaledMetric(relativeTo: .body) private var side = 28
    init(_ t: String, _ i: String, _ c: Color) { title = t; icon = i; color = c }

    var body: some View {
        HStack(spacing: 12) {
            Image(systemName: icon).font(.footnote.weight(.semibold)).foregroundStyle(.white).frame(width: side, height: side).background(color, in: .circle).accessibilityHidden(true)
            Text(title)
        }
    }
}

/// Bilgisayarla ortak klasör.
private struct FolderSettings: View {
    @State private var picking = false
    private var transfer: Transfer { .shared }
    private var archive: Archive { .shared }

    var body: some View {
        Form {
            Section {
                Button { picking = true } label: { LabeledContent("Klasör", value: transfer.folderName ?? "Seç…") }.tint(.primary)
                if transfer.folderName != nil || archive.showing {
                    Toggle("Bilgisayardaki Kayıtları Göster", isOn: .init(get: { archive.showing }, set: {
                        archive.hidden = !$0
                        if $0, archive.folderName == nil, archive.empty { archive.useMain() }
                    }))
                    if !archive.usesMain, !archive.hidden, let n = archive.folderName { LabeledContent("İzlerin Ayrı Klasörü", value: n) }
                }
                if let e = transfer.error { Text(e).font(.footnote).foregroundStyle(.orange) }
            } footer: {
                Text(transfer.folderName == nil
                    ? "iCloud Drive'da tek bir klasör seçin; bilgisayardaki GPXer'da da Ayarlar → GPXer klasörü'nde aynısını seçin. Günleriniz oraya yazılır; yerler, notlar ve ulaşım türleri iki yönlü eşitlenir."
                    : "\(transfer.sent.count) gün aktarıldı. \(today) " + sync)
            }
            if transfer.folderName != nil { Section { Button("GPXer Klasörünü Bırak", role: .destructive) { transfer.turnOff() } } }
        }
        .navigationTitle("GPXer Klasörü")
        .navigationBarTitleDisplayMode(.inline)
        .fileImporter(isPresented: $picking, allowedContentTypes: [.folder]) { if case .success(let u) = $0 { transfer.choose(u) } }
    }

    private var today: String {
        if let d = transfer.todaySent { return "Bugünün son gönderimi: \(d.formatted(date: .omitted, time: .shortened))." }
        return PhoneSync.shared.desktopLive ? "Süren gün yolda 15 dakikada bir, bir yere varınca hemen gönderilir." : "Süren günün de gitmesi için bilgisayardaki GPXer'ı güncelleyin."
    }

    private var sync: String {
        if let e = PhoneSync.shared.error { return "Eşitlenemedi: \(e)" }
        return PhoneSync.shared.desktopReplaces
            ? "Yerler, notlar ve ulaşım türleri bilgisayarla iki yönlü eşitleniyor."
            : "Bilgisayardaki GPXer'da Ayarlar → GPXer klasörü'nde aynı klasörü seçip “iPhone ile eşitle”yi açınca yerler, notlar ve ulaşım türleri de iki yönlü eşitlenir."
    }
}

private struct BackupSettings: View {
    @State private var backup: BackupSheet.Purpose?
    @State private var asking = false
    @State private var done = false
    private var vault: Backup { .shared }
    private var shared: Bool { Transfer.shared.folderName != nil }

    var body: some View {
        Form {
            Section {
                if vault.isOn {
                    LabeledContent("Klasör", value: vault.place ?? "")
                    LabeledContent("Son Yedek", value: vault.last?.formatted(date: .abbreviated, time: .shortened) ?? "–")
                    Button("Şimdi Yedekle") { vault.now() }.disabled(vault.busy)
                } else if shared { Button("Yedeklemeyi Aç") { vault.turnOn() } } else { NavigationLink("GPXer Klasörünü Seç") { FolderSettings() } }
                if shared { Button("Yedekten Geri Yükle") { asking = true }.disabled(vault.busy) }
                if let s = vault.status { HStack { ProgressView(); Text(s) } }
                if let e = vault.error { Text(e).font(.footnote).foregroundStyle(.orange) }
                if done { Label("Geri yüklendi", systemImage: "checkmark.circle.fill").foregroundStyle(.green) }
            } footer: {
                Text(vault.sealed
                    ? "Bütün kayıtlarınız parolanızla şifrelenip seçtiğiniz klasöre yazılır."
                    : "Bütün kayıtlarınız günde birkaç kez kendiliğinden GPXer klasörüne yazılır. Yeni telefonda aynı klasörü seçip buradan geri yükleyin. Dosyalar şifreli değildir: klasörü başkasıyla paylaşmayın.")
            }
            Section {
                if vault.sealed { Button("Parolayı Kaldır") { vault.unseal() }.disabled(vault.busy) } else { Button("Parola Koy…") { backup = .enable }.disabled(vault.busy) }
                Button("Parolalı Yedekten Geri Yükle…") { backup = .restore }.disabled(vault.busy)
            } footer: { Text("Parolalı yedek ayrı bir klasöre yazılır. Parola unutulursa açılamaz.") }
            if vault.isOn { Section { Button("Yedeklemeyi Kapat", role: .destructive) { vault.turnOff() }.disabled(vault.busy) } }
        }
        .navigationTitle("Yedek")
        .navigationBarTitleDisplayMode(.inline)
        .sheet(item: $backup) { BackupSheet(purpose: $0) }
        .confirmationDialog("Yedek geri yüklensin mi?", isPresented: $asking, titleVisibility: .visible) {
            Button("Geri Yükle") { Task { done = await vault.restoreOpen() } }
        } message: { Text("Bu telefondaki kayıtlar silinmez, eksikler eklenir.") }
    }
}

private struct HealthSettings: View {
    private var health: HealthRoutes { .shared }

    var body: some View {
        Form {
            Section {
                Toggle("Geçmişe Ekle", isOn: .init(get: { health.enabled }, set: { on in Task { await health.turn(on) } })).disabled(health.progress != nil)
                if health.enabled {
                    LabeledContent("Bulunan Rota", value: health.records.count.formatted())
                    if let p = health.progress { LabeledContent("Okunuyor", value: p.total > 0 ? "\(p.done) / \(p.total)" : "…") }
                }
                if let e = health.error { Text(e).font(.footnote).foregroundStyle(.orange) }
            } footer: {
                Text("Apple Watch'un ya da başka bir uygulamanın Sağlık'a yazdığı yürüyüş, koşu ve bisiklet rotaları geçmişinize eklenir. Bu uygulamanın kaydettiği günler ve bilgisayarda kaydı olan saatler atlanır. Konum telefonunuzdan çıkmaz."
                    + (health.enabled && health.progress == nil && health.records.isEmpty ? "\n\nRota bulunamadı. İzin vermediyseniz iPhone'un Ayarlar'ında Uygulamalar → Sağlık → Veri Erişimi ve Aygıtlar → GPXer Tracker'ı açın." : ""))
            }
        }
        .navigationTitle("Sağlık'taki Rotalar")
        .navigationBarTitleDisplayMode(.inline)
    }
}

private struct PlaceSettings: View {
    @State private var place: NamedPlace?

    var body: some View {
        Form {
            Section {
                ForEach(AppData.shared.places) { p in
                    Button { place = p } label: {
                        HStack { Text(p.name); Spacer(); if p.private { Image(systemName: "eye.slash").foregroundStyle(.secondary) } }
                    }
                    .tint(.primary)
                }
                if AppData.shared.places.isEmpty { Text("Henüz yok").foregroundStyle(.secondary) }
            } footer: { Text("Bir günün akışında duruşa dokunup ad verebilirsiniz.") }
        }
        .navigationTitle("Ad Verilen Yerler")
        .navigationBarTitleDisplayMode(.inline)
        .sheet(item: $place) { PlaceSheet(place: $0) }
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
