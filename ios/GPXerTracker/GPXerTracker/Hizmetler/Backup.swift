import CommonCrypto
import CryptoKit
import Foundation
import Observation
import Security
import TrackerCore

/// Yedek: ham günlükler, kullanıcının verdiği bilgiler ve sesler.
///
/// GPXer klasörü seçiliyse kendiliğinden, parolasız yazılır: `OpenVault`.
/// İstenirse bunun yerine seçilen başka klasörde `GPXer-yedek/` altında şifreli
/// tutulur (`Vault`). Anahtar paroladan üretilir; parola hiçbir yere yazılmaz,
/// unutulursa o yedek açılamaz.
@MainActor @Observable
final class Backup {
    static let shared = Backup()
    nonisolated static let folder = PickedFolder(key: "yedekKlasoru")

    /// Şifreli yedeğin klasörü.
    private(set) var folderName: String?
    /// Kullanıcı yedeklemeyi kapattı.
    private(set) var off = UserDefaults.standard.bool(forKey: "yedekKapali") {
        didSet { UserDefaults.standard.set(off, forKey: "yedekKapali") }
    }
    private(set) var last = UserDefaults.standard.object(forKey: "sonYedek") as? Date
    private(set) var status: String?
    private(set) var error: String?
    private(set) var busy = false
    @ObservationIgnored private var store = JSONStore<[String: String]>("yedeklenen")
    @ObservationIgnored private var done: [String: String] = [:]
    @ObservationIgnored private var openStore = JSONStore<OpenVault.State>("yedeklenen-acik")
    /// GPXer klasörü değişince artar: eskisine süren yazmanın sonucu sayılmaz.
    @ObservationIgnored private var generation = 0

    private init() { folderName = Self.folder.url?.lastPathComponent }

    /// Bu telefonun yazdığı kasanın kimliği.
    private static var known: String? {
        get { UserDefaults.standard.string(forKey: "yedekKasa") }
        set { UserDefaults.standard.set(newValue, forKey: "yedekKasa") }
    }

    /// Parolalı yedek açık.
    var sealed: Bool { folderName != nil && Vault.key != nil }
    var isOn: Bool { sealed || !off && Transfer.shared.folderName != nil }
    /// Yedeğin yazıldığı klasör.
    var place: String? { sealed ? folderName : Transfer.shared.folderName }

    /// Yedeklemeyi açar. Klasörde yedek varsa aynı parola gerekir.
    @discardableResult
    func enable(folder u: URL, password: String) async -> Bool {
        guard !busy else { return false }
        busy = true
        error = nil
        status = "Hazırlanıyor…"
        defer { busy = false; status = nil }
        // Seçilen klasör izin alınmadan okunamaz: içindeki eski yedek açılamazdı.
        let open = u.startAccessingSecurityScopedResource()
        defer { if open { u.stopAccessingSecurityScopedResource() } }
        do {
            try Self.folder.set(u)
            let (key, id, names) = try await Task.detached {
                try Self.folder.use { (try Vault.open(in: $0, password: password, create: true), Vault.id(in: $0), Vault.names(in: $0)) }
            }.value
            // Bu telefonun yazmadığı bir yedek (eski telefon, uygulama silinip
            // kuruldu): üzerine yazılmadan önce içindekiler buraya eklenir.
            if !names.isEmpty, id != Self.known {
                guard AppData.shared.ready, await load(u, names, key) == 0 else { throw Vault.Failure.partial }
            }
            try Vault.save(key)
            Self.known = id
            folderName = u.lastPathComponent
            done = [:]
            _ = store.load()
            store.save(done)
            off = false
        } catch {
            Self.folder.clear()
            folderName = nil
            self.error = error.localizedDescription
            return false
        }
        await write()
        return true
    }

    /// Parolalı yedek bırakılır, parolasız olan sürer. Yazılmış dosyalar silinmez.
    func unseal() {
        guard !busy else { return }
        Self.folder.clear()
        Vault.forget()
        folderName = nil
        error = nil
        setLast(nil)
        now()
    }

    func turnOff() {
        guard !busy else { return }
        off = true
        Self.folder.clear()
        Vault.forget()
        folderName = nil
        error = nil
    }

    func turnOn() { off = false; now() }

    /// Başka GPXer klasörü seçildi: orada hiçbir şey yok sayılır.
    func folderChanged() {
        generation += 1
        _ = openStore.load()
        openStore.save(OpenVault.State())
        guard !sealed else { return }
        error = nil
        setLast(nil)
        now()
    }

    private func setLast(_ d: Date?) {
        last = d
        UserDefaults.standard.set(d, forKey: "sonYedek")
    }

    /// Kendiliğinden: en çok altı saatte bir.
    func auto() {
        guard isOn, !busy, last.map({ Date().timeIntervalSince($0) > 21_600 }) ?? true else { return }
        now()
    }

    func now() {
        guard isOn, !busy else { return }
        busy = true
        error = nil
        Task {
            var tried = generation - 1
            // Yazarken klasör değiştiyse yenisine de yazılır.
            while tried != generation, isOn { tried = generation; if sealed { await write() } else { await writeOpen() } }
            busy = false
            status = nil
        }
    }

    /// Parolasız yedek, GPXer klasörüne.
    private func writeOpen() async {
        let started = generation
        let old = openStore.load() ?? OpenVault.State()
        guard openStore.loaded else { return }
        status = "Yedekleniyor…"
        let r = await Task.detached(priority: .utility) { () -> (state: OpenVault.State, error: String?) in
            var out = old
            do {
                try Transfer.folder.use { root in
                    let dir = root.appending(path: OpenVault.name, directoryHint: .isDirectory).appending(path: old.box, directoryHint: .isDirectory)
                    // Klasör silinmişse her şey baştan yazılır.
                    if !FileManager.default.fileExists(atPath: dir.path) { out.done = [:] }
                    try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
                    try Self.copy(&out.done) { name, d in try Coordinated.write(OpenVault.pack(d), to: dir.appending(path: name + OpenVault.ext)) }
                }
                return (out, nil)
            } catch { return (out, error.localizedDescription) }
        }.value
        guard started == generation else { return }
        openStore.save(r.state)
        error = r.error
        if r.error == nil { setLast(Date()) }
    }

    /// Son yedekten beri değişen dosyaları yazar.
    private nonisolated static func copy(_ done: inout [String: String], _ write: (String, Data) throws -> Void) throws {
        for (name, url) in sources() {
            guard let a = try? FileManager.default.attributesOfItem(atPath: url.path), let size = a[.size] as? Int else { continue }
            let stamp = "\(size)|\((a[.modificationDate] as? Date)?.timeIntervalSince1970 ?? 0)"
            if done[name] == stamp { continue }
            try autoreleasepool { try write(name, Data(contentsOf: url)) }
            done[name] = stamp
        }
    }

    private func write() async {
        if !store.loaded { done = store.load() ?? [:] }
        guard store.loaded, let key = Vault.key else { return }
        status = "Yedekleniyor…"
        let old = done
        let r = await Task.detached(priority: .utility) { () -> (done: [String: String], id: String?, error: String?) in
            var out = old, id: String?
            do {
                try Self.folder.use { root in
                    let dir = try Vault.folder(in: root)
                    id = Vault.id(in: root)
                    try Self.copy(&out) { name, d in try Coordinated.write(Vault.seal(d, name: name, key: key), to: dir.appending(path: name + Vault.ext)) }
                }
                return (out, id, nil)
            } catch { return (out, id, error.localizedDescription) }
        }.value
        done = r.done
        store.save(done)
        error = r.error
        if r.error == nil {
            if let id = r.id { Self.known = id }
            setLast(Date())
        }
    }

    /// Yedeklenecek dosyalar: yedekteki adı → telefondaki yeri.
    private nonisolated static func sources() -> [(String, URL)] {
        let fm = FileManager.default
        var out: [(String, URL)] = LogStore.days().map { ("ham-\($0)", LogStore.file(day: $0)) }
        for n in ["yerler", "notlar", "turler", "duzeltmeler", "geziler", "ilceler"] { out.append(("veri-\(n)", LogStore.documents.appending(path: "veri/\(n).json"))) }
        for n in (try? fm.contentsOfDirectory(atPath: AppData.audioFolder.path)) ?? [] { out.append(("ses-\(n)", AppData.audioFolder.appending(path: n))) }
        return out.filter { fm.fileExists(atPath: $0.1.path) }
    }

    // MARK: Geri yükleme

    /// Yedeği bu telefona yükler: buradakiler silinmez, eksikler eklenir.
    func restore(folder u: URL, password: String) async -> Bool {
        guard !busy, AppData.shared.ready else { return false }
        busy = true
        error = nil
        status = "Yedek açılıyor…"
        defer { busy = false; status = nil }
        do {
            let ok = u.startAccessingSecurityScopedResource()
            defer { if ok { u.stopAccessingSecurityScopedResource() } }
            let (key, names) = try await Task.detached { (try Vault.open(in: u, password: password, create: false), Vault.names(in: u)) }.value
            let bad = await load(u, names, key)
            if bad > 0 { error = Self.unread(bad) }
            return bad == 0
        } catch {
            self.error = error.localizedDescription
            return false
        }
    }

    /// GPXer klasöründeki parolasız yedekler, eski telefonlarınkiler dahil.
    func restoreOpen() async -> Bool {
        guard !busy, AppData.shared.ready, let u = Transfer.folder.url else { return false }
        busy = true
        error = nil
        status = "Yedek açılıyor…"
        defer { busy = false; status = nil }
        let ok = u.startAccessingSecurityScopedResource()
        defer { if ok { u.stopAccessingSecurityScopedResource() } }
        let all = await Task.detached { OpenVault.all(in: u) }.value
        guard !all.isEmpty else { error = Vault.Failure.missing.localizedDescription; return false }
        var bad = 0
        for b in all { bad += await load(b.names) { n in try OpenVault.unpack(Coordinated.read(b.dir.appending(path: n + OpenVault.ext))) } }
        if bad > 0 { error = Self.unread(bad) }
        return bad == 0
    }

    private static func unread(_ n: Int) -> String { "\(n) dosya okunamadı; internet varken yeniden deneyin." }

    private func load(_ u: URL, _ names: [String], _ key: SymmetricKey) async -> Int {
        await load(names) { n in try Vault.unseal(Coordinated.read(Vault.folder(in: u).appending(path: n + Vault.ext)), name: n, key: key) }
    }

    /// Yedekteki dosyaları buradakilere ekler; okunamayanların sayısını döner.
    private func load(_ names: [String], _ read: @escaping @Sendable (String) throws -> Data) async -> Int {
        var bad = 0, edits = true
        // Önce kullanıcının bilgileri: günler düzeltmeleri olmadan aktarılmasın.
        let order = names.filter { $0.hasPrefix("veri-") } + names.filter { !$0.hasPrefix("veri-") }
        Transfer.shared.hold = true
        Recorder.shared.flush()
        for (i, n) in order.enumerated() {
            status = "Geri yükleniyor: \(i + 1) / \(order.count)"
            let d = await Task.detached { try? read(n) }.value
            guard let d, place(n, d) else {
                bad += 1
                if n == "veri-duzeltmeler" { edits = false }
                continue
            }
        }
        History.shared.refresh()
        PhoneSync.shared.soon()
        if edits {
            Transfer.shared.hold = false
            Transfer.shared.sendFinishedDays()
        }
        return bad
    }

    /// Ana iş parçacığında: kaydedici aynı günlüğe bu sırada yazamaz.
    private func place(_ name: String, _ d: Data) -> Bool {
        let fm = FileManager.default, protection = Data.WritingOptions.completeFileProtectionUntilFirstUserAuthentication
        do {
            if name.hasPrefix("ham-") {
                let day = String(name.dropFirst(4)), to = LogStore.file(day: day)
                guard !day.contains("/") else { return false }
                guard fm.fileExists(atPath: to.path) else {
                    try fm.createDirectory(at: LogStore.raw, withIntermediateDirectories: true)
                    try d.write(to: to, options: [.atomic, protection])
                    touched(day)
                    return true
                }
                Recorder.shared.flush()
                let mine = try String(contentsOf: to, encoding: .utf8), theirs = String(decoding: d, as: UTF8.self)
                let merged = BackupMerge.raw(mine, theirs)
                if merged != mine {
                    try Data(merged.utf8).write(to: to, options: [.atomic, protection])
                    touched(day)
                }
            } else if name.hasPrefix("veri-") {
                return AppData.shared.restore(String(name.dropFirst(5)), d)
            } else if name.hasPrefix("ses-") {
                let n = String(name.dropFirst(4)), to = AppData.audioFolder.appending(path: n)
                guard !n.contains("/"), !fm.fileExists(atPath: to.path) else { return true }
                try fm.createDirectory(at: AppData.audioFolder, withIntermediateDirectories: true)
                try d.write(to: to, options: [.atomic, protection])
            }
            return true
        } catch { return false }
    }

    /// Günlüğü değişen (UTC) gün aktarılmışsa yeniden yazılır.
    private func touched(_ day: String) {
        guard let t = try? Date(day, strategy: Date.ISO8601FormatStyle(timeZone: .gmt).year().month().day()).timeIntervalSince1970 else { return }
        Transfer.shared.changed(from: t, to: t + 86_400)
    }
}

/// Parolasız yedek: GPXer klasöründe `GPXer-telefon-yedek/<kutu>/`. Kutunun adı
/// telefondaki kayıtların yanında durur: uygulama silinip kurulur, telefon değişir
/// ya da kayıtlar kaybolursa yeni kutu açılır, eskisinin üzerine yazılmaz.
enum OpenVault {
    static let name = "GPXer-telefon-yedek", ext = ".yedek"

    struct State: Codable, Sendable {
        /// "2026-12-27-3F9A2C"
        var box = "\(LogStore.dayName(Date()))-\(UUID().uuidString.prefix(6))"
        /// Yazılan dosya → boyutu ve değişme zamanı.
        var done: [String: String] = [:]
    }

    /// Klasördeki yedekler, yeniden eskiye: aynı öğede yeni olan geçerlidir.
    static func all(in root: URL) -> [(dir: URL, names: [String])] {
        let top = root.appending(path: name, directoryHint: .isDirectory)
        return ((try? FileManager.default.contentsOfDirectory(atPath: top.path)) ?? []).sorted(by: >).map { n in
            let dir = top.appending(path: n, directoryHint: .isDirectory)
            return (dir, Vault.names(at: dir, ext))
        }.filter { !$0.names.isEmpty }
    }

    static func pack(_ d: Data) throws -> Data { d.isEmpty ? d : try (d as NSData).compressed(using: .zlib) as Data }
    static func unpack(_ d: Data) throws -> Data { d.isEmpty ? d : try (d as NSData).decompressed(using: .zlib) as Data }
}

/// Yedeğin şifrelemesi: paroladan PBKDF2 ile anahtar, dosya başına AES-GCM.
enum Vault {
    static let ext = ".gpxyedek"
    private static let header = "kasa.json"

    private struct Header: Codable { var version = 1; var salt: Data; var rounds: Int; var check: Data }

    enum Failure: LocalizedError {
        case password, missing, broken, orphan, partial
        var errorDescription: String? {
            switch self {
            case .password: "Parola bu yedeğin parolası değil."
            case .missing: "Bu klasörde yedek bulunamadı."
            case .broken: "Yedek okunamadı."
            case .orphan: "Klasörde parola bilgisi eksik bir yedek var. iCloud indirmesi bitince yeniden deneyin ya da başka bir klasör seçin."
            case .partial: "Klasördeki önceki yedek bütünüyle okunamadı; üzerine yazılmadı. İnternet varken yeniden deneyin."
            }
        }
    }

    /// Kullanıcı üst klasörü de, `GPXer-yedek`in kendisini de seçmiş olabilir.
    static func folder(in root: URL) throws -> URL {
        if root.lastPathComponent == "GPXer-yedek" { return root }
        return root.appending(path: "GPXer-yedek", directoryHint: .isDirectory)
    }

    /// Yedekteki dosyaların adları.
    static func names(in root: URL) -> [String] {
        (try? folder(in: root)).map { names(at: $0, ext) } ?? []
    }

    static func names(at dir: URL, _ ext: String) -> [String] {
        guard let all = try? FileManager.default.contentsOfDirectory(atPath: dir.path) else { return [] }
        // Henüz inmemiş iCloud dosyası: ".ad.gpxyedek.icloud"
        return all.map { $0.hasPrefix(".") && $0.hasSuffix(".icloud") ? String($0.dropFirst().dropLast(7)) : $0 }
            .filter { $0.hasSuffix(ext) }.map { String($0.dropLast(ext.count)) }.sorted()
    }

    /// Kasayı ötekilerden ayıran kimlik.
    static func id(in root: URL) -> String? {
        guard let dir = try? folder(in: root), let d = try? Coordinated.read(dir.appending(path: header)) else { return nil }
        return (try? JSONDecoder().decode(Header.self, from: d))?.salt.base64EncodedString()
    }

    static func open(in root: URL, password: String, create: Bool) throws -> SymmetricKey {
        let dir = try folder(in: root), file = dir.appending(path: header)
        let waiting = dir.appending(path: ".\(header).icloud")
        if FileManager.default.fileExists(atPath: file.path) || FileManager.default.fileExists(atPath: waiting.path) {
            guard let h = try? JSONDecoder().decode(Header.self, from: Coordinated.read(file)) else { throw Failure.broken }
            let key = try derive(password, salt: h.salt, rounds: h.rounds)
            guard (try? unseal(h.check, name: header, key: key)) != nil else { throw Failure.password }
            return key
        }
        guard names(in: root).isEmpty else { throw Failure.orphan }
        guard create else { throw Failure.missing }
        var salt = Data(count: 16)
        let ok = salt.withUnsafeMutableBytes { SecRandomCopyBytes(kSecRandomDefault, 16, $0.baseAddress!) }
        guard ok == errSecSuccess else { throw Failure.broken }
        let rounds = 600_000, key = try derive(password, salt: salt, rounds: rounds)
        let h = Header(salt: salt, rounds: rounds, check: try seal(Data("GPXer".utf8), name: header, key: key))
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        try Coordinated.write(JSONEncoder().encode(h), to: file)
        return key
    }

    private static func derive(_ password: String, salt: Data, rounds: Int) throws -> SymmetricKey {
        // Aynı parola farklı klavyede farklı baytlara dönüşmesin.
        let pw = Array(password.precomposedStringWithCompatibilityMapping.utf8).map { CChar(bitPattern: $0) }, s = [UInt8](salt)
        var out = [UInt8](repeating: 0, count: 32)
        let r = CCKeyDerivationPBKDF(CCPBKDFAlgorithm(kCCPBKDF2), pw, pw.count, s, s.count, CCPseudoRandomAlgorithm(kCCPRFHmacAlgSHA256), UInt32(rounds), &out, out.count)
        guard r == kCCSuccess else { throw Failure.broken }
        return SymmetricKey(data: out)
    }

    /// Dosyanın adı da doğrulanır: yedekteki dosyalar yer değiştirilemez.
    static func seal(_ d: Data, name: String, key: SymmetricKey) throws -> Data {
        guard let c = try AES.GCM.seal(OpenVault.pack(d), using: key, authenticating: Data(name.utf8)).combined else { throw Failure.broken }
        return c
    }

    static func unseal(_ c: Data, name: String, key: SymmetricKey) throws -> Data {
        try OpenVault.unpack(AES.GCM.open(AES.GCM.SealedBox(combined: c), using: key, authenticating: Data(name.utf8)))
    }

    // MARK: Anahtar zinciri

    private static let query: [CFString: Any] = [kSecClass: kSecClassGenericPassword, kSecAttrService: "yedek", kSecAttrAccount: "anahtar"]

    static var key: SymmetricKey? {
        var q = query
        q[kSecReturnData] = true
        var out: CFTypeRef?
        guard SecItemCopyMatching(q as CFDictionary, &out) == errSecSuccess, let d = out as? Data else { return nil }
        return SymmetricKey(data: d)
    }

    static func save(_ k: SymmetricKey) throws {
        forget()
        var q = query
        q[kSecValueData] = k.withUnsafeBytes { Data($0) }
        // Arka planda da yedeklenebilsin; başka cihaza taşınmaz.
        q[kSecAttrAccessible] = kSecAttrAccessibleAfterFirstUnlockThisDeviceOnly
        guard SecItemAdd(q as CFDictionary, nil) == errSecSuccess else { throw Failure.broken }
    }

    static func forget() { SecItemDelete(query as CFDictionary) }
}
