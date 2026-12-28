import Foundation
import Observation
import Photos
import TrackerCore

/// Fotoğraflardan geçmiş: kaydı olmayan günlerde nerede olunduğu. Yalnızca
/// çekildiği yer ve saat okunur, resmin kendisi açılmaz; hiçbir şey telefondan
/// çıkmaz. Kullanıcı açmadıkça çalışmaz.
@MainActor @Observable
final class PhotoLife {
    static let shared = PhotoLife()

    private(set) var enabled = UserDefaults.standard.bool(forKey: "fotografGecmis")
    /// Bütün fotoğraf günleri (kaydı olanlar dahil), yeniden eskiye; çıkarılanlar yok.
    private(set) var days: [PhotoDay] = []
    private(set) var names: Set<String> = []
    private(set) var busy = false
    /// Günler değiştikçe artar.
    private(set) var edition = 0
    /// Kullanıcının "burada ben yoktum" dediği günler.
    private(set) var removed = Set(UserDefaults.standard.stringArray(forKey: "fotografCikarilan") ?? [])
    @ObservationIgnored private var saved: Saved?
    @ObservationIgnored private var last: Date?

    private struct Saved: Codable, Sendable { var key: String; var days: [PhotoDay] }
    /// Yeniden üretilebilir: yedeğe girmez.
    private nonisolated static let file = URL.cachesDirectory.appending(path: "fotograflar.json")

    private init() {}

    var denied: Bool { !DayPhotos.allowed && !DayPhotos.canAsk }

    func turn(_ on: Bool) async {
        if on, DayPhotos.canAsk { await DayPhotos.ask() }
        enabled = on
        UserDefaults.standard.set(on, forKey: "fotografGecmis")
        if on { last = nil; refreshIfOld() } else {
            saved = nil
            show()
            try? FileManager.default.removeItem(at: Self.file)
        }
    }

    func day(_ d: String) -> PhotoDay? { names.contains(d) ? days.first { $0.day == d } : nil }

    func remove(_ d: String) { set(removed.union([d])) }
    func restore() { set([]) }

    private func set(_ s: Set<String>) {
        removed = s
        UserDefaults.standard.set(s.sorted(), forKey: "fotografCikarilan")
        show()
    }

    private func show() {
        let list = (saved?.days ?? []).filter { !removed.contains($0.day) && !$0.stops.isEmpty }
        guard list != days else { return }
        days = list
        names = Set(list.map(\.day))
        edition += 1
    }

    /// Kaydı olmayan fotoğraf günleri.
    func gaps() async -> [PhotoDay] {
        let all = days, phone = Set(History.shared.days.map(\.day)), byDay = Archive.shared.byDay
        guard !all.isEmpty else { return [] }
        return await Task.detached { PhotoDay.gaps(all, phone: phone, byDay: byDay) }.value
    }

    /// Gidilen yerlere katılanlar (bkz. `PhotoDay.proven`).
    func proven() async -> [PhotoDay] {
        let g = await gaps()
        return g.isEmpty ? [] : await Task.detached { PhotoDay.proven(g) }.value
    }

    /// Yalnızca onu gösteren bir ekran açılınca çağrılır; açılışta iş yapılmaz.
    /// Fotoğraf arşivi değişmediyse yeniden taranmaz.
    func refreshIfOld() {
        guard enabled, !busy, DayPhotos.allowed, last.map({ Date().timeIntervalSince($0) > 600 }) ?? true else { return }
        busy = true
        Regions.shared.load()
        Task {
            if saved == nil {
                saved = await Task.detached { (try? Data(contentsOf: Self.file)).flatMap { try? JSONDecoder().decode(Saved.self, from: $0) } }.value
                show()
            }
            // Bölge sınırları arka planda okunur; onlarsız yer adları boş kalırdı.
            for _ in 0..<100 where AppData.shared.districts == nil || Regions.shared.countries == nil { try? await Task.sleep(for: .milliseconds(200)) }
            let districts = AppData.shared.districts, countries = Regions.shared.countries, old = saved?.key
            let new = await Task.detached(priority: .utility) { Self.scan(old, districts, countries) }.value
            busy = false
            last = Date()
            guard enabled else { return }
            if let new { saved = new; show() }
        }
    }

    /// Değişen yoksa nil.
    private nonisolated static func scan(_ old: String?, _ districts: Districts?, _ countries: Districts?) -> Saved? {
        let token = (try? NSKeyedArchiver.archivedData(withRootObject: PHPhotoLibrary.shared().currentChangeToken, requiringSecureCoding: true))?.base64EncodedString() ?? UUID().uuidString
        let key = "1|\(TimeZone.current.identifier)|\(districts != nil)|\(countries != nil)|\(PHPhotoLibrary.authorizationStatus(for: .readWrite).rawValue)|\(token)"
        guard key != old else { return nil }
        let o = PHFetchOptions()
        // Paylaşılan albümlerdekiler başkalarının fotoğrafıdır.
        o.includeAssetSourceTypes = .typeUserLibrary
        let all = PHAsset.fetchAssets(with: o)
        var points: [PhotoPoint] = []
        for start in stride(from: 0, to: all.count, by: 500) {
            autoreleasepool {
                all.enumerateObjects(at: IndexSet(integersIn: start..<min(all.count, start + 500)), options: []) { a, _, _ in
                    if let c = a.location?.coordinate, let t = a.creationDate?.timeIntervalSince1970 { points.append(PhotoPoint(t: t, lat: c.latitude, lon: c.longitude)) }
                }
            }
        }
        let s = Saved(key: key, days: PhotoDay.build(points, districts: districts, countries: countries))
        if let d = try? JSONEncoder().encode(s) { try? d.write(to: file, options: [.atomic, .completeFileProtectionUntilFirstUserAuthentication]) }
        return s
    }
}
