import Foundation
import Observation
import TrackerCore

/// İllerin ve ilçelerin ne kadarı gezildi. Yalnızca bunu gösteren bir ekran
/// açılınca, arka planda ve aynı anda bir kez hesaplanır; kayıtlar değişmedikçe
/// yinelenmez. Son yüzdeler saklanır, ekran beklemeden onlarla açılır.
@MainActor @Observable
final class Exploring {
    static let shared = Exploring()

    struct Shares: Codable, Equatable, Sendable {
        var provinces: [Explored.Share] = []
        var districts: [Explored.Share] = []
        /// İl → ilçe sayısı
        var wards: [String: Int] = [:]
    }

    private(set) var shares: Shares?
    /// Sisli haritanın kareleri; bu açılışta hesaplanınca gelir.
    private(set) var map: (key: String, cells: Explored)?
    @ObservationIgnored private var running: Task<Void, Never>?
    @ObservationIgnored private var restored = false
    /// Yeniden üretilebilir: yedeğe girmez.
    private nonisolated static let file = URL.cachesDirectory.appending(path: "ilerleme.json")

    private init() {}

    private static var reading: Bool { History.shared.loading || Archive.shared.progress != nil }
    /// Bunlardan biri değişince yüzdeler eskir.
    static var key: String { "\(Archive.shared.edition)|\(PhotoLife.shared.edition)|\(History.shared.past)|\(AppData.shared.districts != nil)|\(reading)" }

    func province(_ n: String) -> Explored.Share? { shares?.provinces.first { $0.name == n } }

    /// Ekranlar `.task(id: Exploring.key)` ile çağırır.
    func load() async {
        if !restored {
            restored = true
            let old = await Task.detached { (try? Data(contentsOf: Self.file)).flatMap { try? JSONDecoder().decode(Shares.self, from: $0) } }.value
            if shares == nil { shares = old }
        }
        while let r = running { await r.value }
        guard !Task.isCancelled, map?.key != Self.key else { return }
        let t = Task { await collect(); running = nil }
        running = t
        await t.value
    }

    private func collect() async {
        let key = Self.key, reading = Self.reading, phone = History.shared.ground, records = Archive.shared.records, districts = AppData.shared.districts, old = shares
        let photos = await PhotoLife.shared.proven()
        let r = await Task.detached(priority: .utility) { () -> (map: Explored, shares: Shares?) in
            // Açılan çizgiler biriktirilmez: biri işlenir, sonra öteki açılır.
            var lines = Tracks()
            for l in phone.values { lines += l }
            for r in records where r.proves { lines += r.ground }
            let map = Explored(lines: lines, points: photos.flatMap(\.stops).map { ($0.lat, $0.lon) })
            // Kayıtlar daha okunurken eski yüzdeler kalır: sayılar düşüp yeniden çıkmasın.
            guard let districts, !reading || old == nil else { return (map, nil) }
            var s = Shares(districts: map.shares(districts))
            s.provinces = Explored.provinces(s.districts, districts)
            s.wards = Dictionary(grouping: Set(districts.all.map(\.key))) { $0.components(separatedBy: ", ").last ?? $0 }.mapValues(\.count)
            if !reading, s != old, let d = try? JSONEncoder().encode(s) { try? d.write(to: Self.file, options: .atomic) }
            return (map, s)
        }.value
        map = (key, r.map)
        if let s = r.shares, s != shares { shares = s }
    }
}
