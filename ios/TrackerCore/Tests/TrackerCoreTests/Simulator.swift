import Foundation
@testable import TrackerCore

struct Rng: RandomNumberGenerator {
    var s: UInt64
    mutating func next() -> UInt64 {
        s &+= 0x9E37_79B9_7F4A_7C15
        var z = s
        z = (z ^ (z >> 30)) &* 0xBF58_476D_1CE4_E5B9
        z = (z ^ (z >> 27)) &* 0x94D0_49BB_1331_11EB
        return z ^ (z >> 31)
    }
    mutating func normal() -> Double {
        let u = Double.random(in: 1e-12..<1, using: &self), v = Double.random(in: 0..<1, using: &self)
        return (-2 * log(u)).squareRoot() * cos(2 * .pi * v)
    }
}

/// Telefonun yerine geçer: gerçek konumu bilir, GPS'i motorun istediği güçte
/// çalıştırır ve gerçekçi (zamanda ilişkili, sıçrayan) hatayla ölçüm verir.
struct Simulator {
    enum Sky { case open, indoor, none }

    var engine = Engine()
    var rng: Rng
    var t = 1_700_000_000.0
    /// Gerçek konum, başlangıca göre metre (doğu, kuzey).
    var x = 0.0, y = 0.0
    var alt = 100.0
    var truth = 0.0
    var gpsOn = 0.0
    /// Karşılaştırma: titremeyi süzmeyen sıradan izleyici (GPS hep açık).
    var naive = 0.0
    var log: [RawEvent] = []
    /// Garajdan çıkarken görülen durum: hız çok düşük ve doğruluğu kötü bildirilir.
    var badSpeed = false

    /// Uykuda da konum gelir (konum işareti gizliyken): yirmi saniyede bir,
    /// Wi-Fi'dan, hızsız; komşu ağlara göre yer yer değiştirir.
    var wifi = false
    /// Sistem konumu sıçratmaz, kaydırır: ilerleme gibi görünür.
    private var spot = (x: 0.0, y: 0.0), goal = (x: 0.0, y: 0.0), nextWifi = 0.0

    private var ex = 0.0, ey = 0.0
    private var spike: (x: Double, y: Double, until: Double)?
    private var onSince: Double?
    private var naiveLast: (Double, Double)?
    private var nextTick = 0.0

    init(seed: UInt64) { rng = Rng(s: seed) }

    static let lat0 = 41.0, lon0 = 29.0
    static let kx = 111_194.93 * cos(41.0 * .pi / 180), ky = 111_194.93

    mutating func send(_ e: RawEvent) { log.append(e); engine.handle(e) }

    mutating func motion(_ k: MotionKind, delay: Double = 0) { send(.motion(t: t, kind: k, since: t - delay)) }

    /// `seconds` boyunca (vx, vy) hızıyla ilerler.
    mutating func go(_ seconds: Double, vx: Double = 0, vy: Double = 0, sky: Sky = .open, climb: Double = 0) {
        for _ in 0..<Int(seconds) {
            t += 1; x += vx; y += vy; alt += climb
            let v = hypot(vx, vy)
            truth += v
            if t >= nextTick { nextTick = t + 60; send(.tick(t: t, battery: nil)) }
            let sigma = sky == .indoor ? 14.0 : 3.0
            ex = 0.96 * ex + 0.28 * sigma * rng.normal()
            ey = 0.96 * ey + 0.28 * sigma * rng.normal()
            // Bina içinde yansıma: konum bir süre başka yere sıçrar, üstelik
            // doğruluğu iyi sanılır.
            if let s = spike, t > s.until { spike = nil }
            if spike == nil, sky == .indoor, Double.random(in: 0..<1, using: &rng) < 0.01 {
                let r = Double.random(in: 40...220, using: &rng), a = Double.random(in: 0..<(2 * .pi), using: &rng)
                spike = (r * cos(a), r * sin(a), t + Double.random(in: 2...90, using: &rng))
            }
            if sky == .open { spike = nil }
            if wifi {
                if Double.random(in: 0..<1, using: &rng) < 0.015 { goal = (rng.normal() * 30, rng.normal() * 30) }
                let dx = goal.x - spot.x, dy = goal.y - spot.y, k = min(1, 2.5 / max(hypot(dx, dy), 0.1))
                spot = (spot.x + dx * k, spot.y + dy * k)
            }
            guard sky != .none else { onSince = nil; continue }
            let px = x + ex + (spike?.x ?? 0), py = y + ey + (spike?.y ?? 0)
            let acc = max(4, sky == .indoor ? Double.random(in: 10...35, using: &rng) : Double.random(in: 4...8, using: &rng))
            if let n = naiveLast {
                let d = hypot(px - n.0, py - n.1)
                if d >= 5 { naive += d; naiveLast = (px, py) }
            } else { naiveLast = (px, py) }
            if engine.mode(at: t) == .sleep {
                onSince = nil
                if wifi, t >= nextWifi { nextWifi = t + 20; send(.fix(network(x, y))) }
                continue
            }
            gpsOn += 1
            if onSince == nil { onSince = t }
            // Uyanan GPS'in ilk konumu birkaç saniye sürer.
            guard t - onSince! >= 4 else { continue }
            // Bina içinde GPS çoğu zaman uydu bulamaz, yine ağ konumu gelir.
            if wifi, sky == .indoor, Double.random(in: 0..<1, using: &rng) < 0.7 { send(.fix(network(x, y))); continue }
            let speed = max(0, (badSpeed ? 0.2 : 1) * v + rng.normal() * (sky == .indoor ? 0.35 : 0.15))
            send(.fix(Fix(t: t, lat: Self.lat0 + py / Self.ky, lon: Self.lon0 + px / Self.kx, acc: acc,
                          alt: alt + rng.normal() * 3, altAcc: 5, speed: speed, speedAcc: badSpeed ? 3.7 : 0.5)))
        }
    }

    /// Telefon evde dururken GPS'in konumu (vx, vy) hızıyla kayar; kaymayı hız
    /// olarak da bildirir, sıçramadığı için yürüyüş gibi görünür.
    mutating func drift(_ seconds: Double, vx: Double, vy: Double = 0, acc: ClosedRange<Double> = 6...18) {
        for _ in 0..<Int(seconds) {
            t += 1; slid = (slid.x + vx, slid.y + vy)
            if t >= nextTick { nextTick = t + 60; send(.tick(t: t, battery: nil)) }
            if engine.mode(at: t) == .sleep {
                if wifi, t >= nextWifi { nextWifi = t + 20; send(.fix(network(x, y))) }
                continue
            }
            gpsOn += 1
            let px = x + slid.x + rng.normal() * 1.5, py = y + slid.y + rng.normal() * 1.5
            send(.fix(Fix(t: t, lat: Self.lat0 + py / Self.ky, lon: Self.lon0 + px / Self.kx, acc: Double.random(in: acc, using: &rng),
                          alt: alt, altAcc: 9, speed: max(0, hypot(vx, vy) + rng.normal() * 0.2), speedAcc: 0.9)))
        }
    }
    private var slid = (x: 0.0, y: 0.0)

    private mutating func network(_ x: Double, _ y: Double) -> Fix {
        let px = x + spot.x + rng.normal(), py = y + spot.y + rng.normal()
        return Fix(t: t, lat: Self.lat0 + py / Self.ky, lon: Self.lon0 + px / Self.kx, acc: Double.random(in: 10...40, using: &rng), alt: nil, altAcc: nil, speed: nil, speedAcc: nil)
    }

    var track: [Segment] { engine.snapshot() }
    /// Gerçek yere göre metre.
    func off(_ p: TrackPoint, _ x: Double, _ y: Double) -> Double {
        hypot((p.lon - Self.lon0) * Self.kx - x, (p.lat - Self.lat0) * Self.ky - y)
    }
}
