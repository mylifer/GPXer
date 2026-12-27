import Foundation
import TrackerCore

/// Kayıtların listede ve ekranda görünen adı: "Bornova → Çeşme". Çevrimdışıdır.
/// Yalnızca ekrana gelen satır için hesaplanır, son görülenler saklanır.
@MainActor enum RouteName {
    private final class Box { let text: String?; init(_ t: String?) { text = t } }
    private static let kept: NSCache<NSString, Box> = { let c = NSCache<NSString, Box>(); c.countLimit = 600; return c }()

    /// Yer adlarının kaynakları; arka plana taşınabilir.
    struct Source: Sendable {
        var places: [NamedPlace]
        let districts: Districts?
        let countries: Districts?

        /// Verilen ad, ilçe, yurt dışında ülke.
        func name(_ lat: Double, _ lon: Double) -> String? {
            place(lat, lon) ?? districts?.nearestName(lat: lat, lon: lon) ?? countries?.nearestName(lat: lat, lon: lon).map(Regions.country)
        }

        private func place(_ lat: Double, _ lon: Double) -> String? {
            places.filter { $0.contains(lat, lon) }.min { meters($0.lat, $0.lon, lat, lon) < meters($1.lat, $1.lon, lat, lon) }?.name
        }

        /// "Bornova → Çeşme", dönüldüyse "Bornova → Foça → Bornova", hep oradaysa
        /// "Bornova içinde". Yer bilinmiyorsa nil.
        func route(_ lines: [[Double]]) -> String? {
            guard districts != nil else { return nil }
            let full = TripName.stops(lines, name: name)
            guard let first = full.first else { return nil }
            // "Merkez, Nevşehir" tek başına "Merkez" olarak anlaşılmaz: il adı yazılır.
            let short = full.map { n -> String in let p = n.components(separatedBy: ", "); return p[0] == "Merkez" && p.count > 1 ? p[1] : p[0] }
            if full.count == 1 {
                guard let l = lines.first(where: { $0.count >= 2 }) else { return nil }
                return place(l[0], l[1]) == nil ? short[0] + " içinde" : first
            }
            // İki ilde aynı adlı ilçe: ili de yazılır.
            return (Set(short).count < Set(full).count ? full : short).joined(separator: " → ")
        }

        /// Kullanıcının verdiği ad kalır; dosya adı ya da tarih yerine yol yazılır.
        func title(_ r: ArchiveRecord) -> String { TripName.given(r.name) ? r.name : route(r.lines) ?? r.name }
    }

    static var source: Source { Source(places: AppData.shared.places, districts: AppData.shared.districts, countries: Regions.shared.countries) }

    static func of(_ id: String, _ lines: [[Double]]) -> String? {
        let s = source
        guard s.districts != nil else { return nil }
        let end = lines.last?.suffix(2).map { "\($0)" }.joined(separator: ",") ?? "", names = s.places.map { "\($0.name)\($0.lat)\($0.lon)\($0.radiusM)" }.joined().hashValue
        let key = NSString(string: "\(id)|\(lines.reduce(0) { $0 + $1.count })|\(end)|\(names)|\(s.countries != nil)")
        if let b = kept.object(forKey: key) { return b.text }
        let t = s.route(lines)
        // Türkiye dışında: ülke sınırları bir kez okunur, satır kendiliğinden yenilenir.
        if t == nil, s.countries == nil { Regions.shared.load() }
        kept.setObject(Box(t), forKey: key)
        return t
    }

    static func title(_ r: ArchiveRecord) -> String { TripName.given(r.name) ? r.name : of(r.id, r.lines) ?? r.name }
}
