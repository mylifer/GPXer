import Foundation
import Testing
@testable import TrackerCore

/// Yolun ortasında kaba konum gelince çizginin gerçek yoldan ne kadar saptığı.
struct PrecisionTests {
    enum Kind: String, CaseIterable { case clean, coarse, coarseMost, canyon, asleep }

    static func ride(_ seed: UInt64, v: Double, _ k: Kind, _ m: MotionKind) -> (max: Double, p95: Double, ratio: Double) {
        var r = Rng(s: seed), e = Engine(), t = 1_700_000_000.0, x = 0.0, y = 0.0, path = [(0.0, 0.0)], truth = 0.0
        func fix(_ px: Double, _ py: Double, _ acc: Double, _ sp: Double?) -> Fix {
            Fix(t: t, lat: 41 + py / Simulator.ky, lon: 29 + px / Simulator.kx, acc: acc, alt: nil, altAcc: nil, speed: sp, speedAcc: sp == nil ? nil : 0.5)
        }
        e.handle(.motion(t: t, kind: .stationary, since: t))
        for _ in 0..<300 { t += 1; e.handle(.fix(fix(r.normal() * 2, r.normal() * 2, 5, 0))) }
        e.handle(.motion(t: t, kind: m, since: t))
        var held: [Fix] = []
        for i in 0..<900 {
            t += 1
            let turn = (i / 90) % 2 == 0; x += turn ? v : 0; y += turn ? 0 : v; truth += v
            path.append((x, y))
            let good = fix(x + r.normal() * 3, y + r.normal() * 3, Double.random(in: 4...8, using: &r), v)
            switch k {
            case .clean: e.handle(.fix(good))
            case .coarse, .coarseMost:
                let bad = Double.random(in: 0..<1, using: &r) < (k == .coarse ? 0.08 : 0.8)
                let a = Double.random(in: 25...65, using: &r)
                e.handle(.fix(bad ? fix(x + r.normal() * a * 0.7, y + r.normal() * a * 0.7, a, nil) : good))
            case .canyon:
                // Yüksek binalar arasında: hızlı ama kaba uydu konumu.
                let bad = (i / 20) % 3 == 0, a = Double.random(in: 25...60, using: &r)
                e.handle(.fix(bad ? fix(x + r.normal() * a * 0.6, y + r.normal() * a * 0.6, a, v) : good))
            case .asleep:
                if (300..<540).contains(i) { held.append(good); if i % 60 == 0 { e.handle(.tick(t: t, battery: nil)) } } else {
                    for h in held { e.handle(.fix(h)) }
                    held = []; e.handle(.fix(good))
                }
            }
        }
        let segs = e.snapshot()
        var off: [Double] = []
        for s in segs { for (a, b) in zip(s.points, s.points.dropFirst()) {
            for u in stride(from: 0.0, to: 1, by: 0.25) {
                let px = ((a.lon + (b.lon - a.lon) * u) - 29) * Simulator.kx, py = ((a.lat + (b.lat - a.lat) * u) - 41) * Simulator.ky
                off.append(zip(path, path.dropFirst()).map { p, q -> Double in
                    let dx = q.0 - p.0, dy = q.1 - p.1, l = dx * dx + dy * dy
                    let w = l == 0 ? 0 : min(1, max(0, ((px - p.0) * dx + (py - p.1) * dy) / l))
                    return hypot(px - p.0 - w * dx, py - p.1 - w * dy)
                }.min()!)
            }
        } }
        off.sort()
        return (off.last ?? 0, off.isEmpty ? 0 : off[Int(Double(off.count - 1) * 0.95)], segs.distance / truth)
    }

    /// Kaba konumlar çizgiyi yana atmaz, yolu şişirmez.
    @Test func coarseFixesDoNotBendTheLine() {
        for (n, v, m) in [("araç", 14.0, MotionKind.automotive), ("yürüyüş", 1.4, .walking)] {
            for k in Kind.allCases {
                let a = (1...5).map { Self.ride($0, v: v, k, m) }, far = a.map(\.max).max()!, most = a.map(\.p95).max()!, ratio = a.map(\.ratio).max()!
                print(String(format: "ÖLÇÜM \(n) \(k.rawValue): en çok %.0f m, %%95 %.0f m, yol oranı %.2f", far, most, ratio))
                #expect(most < 20, "\(n) \(k)")
                #expect(ratio < 1.25, "\(n) \(k)")
                if k == .clean || k == .coarse || k == .asleep { #expect(far < 15, "\(n) \(k)") }
            }
        }
    }

    /// Sinyal kesilip gelince ilk kaba konum çizgiye yanlış bir kuyruk eklemez.
    @Test func noTailAfterLostSignal() {
        var e = Engine(), t = 1_700_000_000.0, x = 0.0
        func fix(_ y: Double, _ acc: Double, _ v: Double?) { e.handle(.fix(Fix(t: t, lat: 41 + y / Simulator.ky, lon: 29 + x / Simulator.kx, acc: acc, alt: nil, altAcc: nil, speed: v, speedAcc: v == nil ? nil : 0.5))) }
        e.handle(.motion(t: t, kind: .automotive, since: t))
        for _ in 0..<300 { t += 1; x += 10; fix(0, 5, 10) }
        t += 100; x += 1000
        fix(60, 53, nil)
        for _ in 0..<20 { t += 1; x += 10 }
        for _ in 0..<200 { t += 1; x += 10; fix(0, 5, 10) }
        let s = e.snapshot()
        #expect(s.count == 2)
        #expect(s.flatMap(\.points).allSatisfy { abs($0.lat - 41) * Simulator.ky < 5 })
    }
}
