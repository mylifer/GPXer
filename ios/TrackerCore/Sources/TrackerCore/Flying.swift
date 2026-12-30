import Foundation

/// Uydu olmadan uçuşu tanır. Kalkışta kabin basıncı birkaç dakikada, karada
/// görülmeyecek kadar düşer; inince de uçağın içinde yalnızca ağdan kaba konum
/// gelir. Kesin konum beklenmeden "uçuyor" ve "indi" denebilsin diye ikisine bakılır.
struct FlightSense: Sendable {
    /// Kalkış anı.
    private(set) var takeoff: Double?
    /// İnilen yerin ilk kaba konumu.
    private(set) var landing: Fix?
    /// Kalkılan yerin çevresinden gelen son konum.
    private(set) var lastNear: Double?
    private var air: [(t: Double, hPa: Double)] = []
    private var far: [Fix] = []
    /// Yerde olunduğunu gösteren son kesin ölçüm.
    private var ground = -Double.infinity

    /// Bu kadar düşüş (hPa, yaklaşık 400 m) bu sürede (sn) olmalı. Gerçek araç
    /// kayıtlarında yirmi dakikadaki en büyük düşüş 21.
    private static let drop = 45.0, within = 600.0
    static let away = 100_000.0

    var flying: Bool { takeoff != nil && landing == nil }
    /// Kalkış biliniyorsa o, yoksa oradan gelen son konumun anı.
    var left: Double? { takeoff ?? lastNear }

    mutating func baro(t: Double, hPa: Double) {
        guard hPa > 300, takeoff == nil, t - (air.last?.t ?? -.infinity) >= 10 else { return }
        air.append((t, hPa))
        air.removeAll { $0.t < t - Self.within }
        // Dağ yolunda, teleferikte uydu görülür; kabinde görülmez.
        guard t - ground > 120, let top = air.map(\.hPa).max(), top - hPa >= Self.drop else { return }
        takeoff = air.last { $0.hPa >= top - 3 }?.t
        landing = nil
        far = []
    }

    /// - Parameter from: kalkılan yer (durulan yer ya da son konum)
    mutating func fix(_ f: Fix, from: (lat: Double, lon: Double)?) {
        guard let from, f.acc > 0, f.acc <= 5000 else { return }
        let d = meters(from.lat, from.lon, f.lat, f.lon), slow = (f.speed ?? 0) < 60
        if f.acc <= 65, slow { ground = f.t }
        if d <= f.acc + 3000 {
            lastNear = max(lastNear ?? f.t, f.t)
            far = []
            landing = nil
            // Kalktıktan epey sonra hâlâ buradaysa kalkmamıştır.
            if let t = takeoff, f.acc <= 65 && slow && f.t > t || f.t > t + 600 { takeoff = nil; air = [] }
            return
        }
        if let t = takeoff, f.acc <= 65, slow, d < 50_000, f.t > t { takeoff = nil; air = []; return }
        guard landing == nil, slow, d - f.acc > Self.away, let left, f.t > left, takeoff != nil || (d - f.acc) / (f.t - left) > 83 else { return }
        // Tek konum yanılabilir: aynı yerden birkaç kez gelmeli.
        if let l = far.last, meters(l, f) > l.acc + f.acc + 3000 { far = [] }
        far.append(f)
        if far.count >= 3, f.t - far[0].t >= 20 { landing = far[0]; far = [] }
    }
}
