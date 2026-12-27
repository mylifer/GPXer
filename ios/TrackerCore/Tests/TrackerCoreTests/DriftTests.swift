import Foundation
import Testing
@testable import TrackerCore

/// Araçta uydunun kaybolup dönmesi: konum önce ve sonra bir saniyede onlarca
/// metre sıçrar, arada yalnızca seyrek ve kaba ağ konumu gelir.
struct DriftTests {
    /// Düz yolda 9 m/sn; 300-420. saniyeler arası uydu yok. (en uzak sapma, geri dönülen yol, toplam oran)
    static func ride(_ seed: UInt64) -> (off: Double, back: Double, ratio: Double) {
        var r = Rng(s: seed), e = Engine(), t = 1_700_000_000.0, x = 0.0, next = 0, slip = (0.0, 0.0)
        e.handle(.motion(t: t, kind: .automotive, since: t))
        for i in 0..<720 {
            t += 1; x += 9
            func fix(_ dx: Double, _ dy: Double, _ acc: Double, _ v: Double?, _ va: Double?) {
                e.handle(.fix(Fix(t: t, lat: 41 + dy / Simulator.ky, lon: 29 + (x + dx) / Simulator.kx, acc: acc, alt: nil, altAcc: nil, speed: v, speedAcc: va)))
            }
            switch i {
            case 285..<300, 420..<430:
                // Uydu zayıf: birkaç saniyede bir yeniden oturur, arada düzgün ilerler.
                if i % 5 == 0 { slip = (r.normal() * 14, r.normal() * 14) }
                fix(slip.0, slip.1, Double.random(in: 22...42, using: &r), 9, 3.5)
            case 300..<420:
                guard i >= next else { continue }
                next = i + Int.random(in: 1...9, using: &r)
                let a = Double.random(in: 30...60, using: &r)
                fix(r.normal() * a * 0.4, r.normal() * a * 0.4, a, nil, nil)
            default: fix(r.normal() * 0.5, r.normal() * 0.5, 8, 9, 0.7)
            }
        }
        let p = e.snapshot().flatMap(\.points).map { (x: ($0.lon - 29) * Simulator.kx, y: ($0.lat - 41) * Simulator.ky) }
        let steps = zip(p, p.dropFirst())
        return (p.map { abs($0.y) }.max() ?? .infinity, steps.reduce(0) { $0 + max(0, $1.0.x - $1.1.x) }, steps.reduce(0) { $0 + hypot($1.1.x - $1.0.x, $1.1.y - $1.0.y) } / (p.last!.x - p[0].x))
    }

    @Test func lostSignalDrawsNoHooks() {
        let all = (1...20).map { Self.ride($0) }
        let off = all.map(\.off).max()!, back = all.map(\.back).max()!, ratio = all.map(\.ratio).max()!
        print(String(format: "ÖLÇÜM kayıp uydu: en çok %.0f m, geri %.0f m, yol oranı %.3f", off, back, ratio))
        #expect(off < 30)
        #expect(back < 15)
        #expect(ratio < 1.02)
    }
}
