import Foundation
import Testing
@testable import TrackerCore

/// Ara sokaklarda köşe: 60-90 m'lik adalar, dönüşte yavaşlayan araç. Çizgi
/// ölçümlerin üstünden geçmeli, köşeyi iki noktayla kesmemeli.
struct CornerTests {
    static func ride(_ seed: UInt64, acc: Double) -> (raw: [(x: Double, y: Double)], track: [Segment]) {
        var r = Rng(s: seed), e = Engine(), t = 1_700_000_000.0, x = 0.0, y = 0.0, raw: [(x: Double, y: Double)] = []
        e.handle(.motion(t: t, kind: .automotive, since: t))
        for b in 0..<40 {
            // Köşe 8 m yarıçaplı çeyrek dairedir.
            let len = Double.random(in: 60...90, using: &r), east = b % 2 == 0
            var s = 0.0
            while s < len + 12.6 {
                let left = min(s, len + 12.6 - s), v = min(9, 3 + left * 0.35), a = max(0, s - len) / 8
                s += v; t += 1
                x += v * (east ? cos(a) : sin(a)); y += v * (east ? sin(a) : cos(a))
                let p = (x: x + r.normal() * 0.3, y: y + r.normal() * 0.3)
                raw.append(p)
                e.handle(.fix(Fix(t: t, lat: 41 + p.y / Simulator.ky, lon: 29 + p.x / Simulator.kx, acc: acc, alt: nil, altAcc: nil, speed: v, speedAcc: 0.5)))
            }
        }
        // Kaydın ilk ölçümü kabaysa çizgi ondan başlamaz; köşeyle ilgisi yoktur.
        return (Array(raw.dropFirst()), e.snapshot())
    }

    static func far(_ raw: [(x: Double, y: Double)], _ lines: [[(x: Double, y: Double)]]) -> [Double] {
        raw.map { p in
            lines.flatMap { zip($0, $0.dropFirst()) }.map { a, b -> Double in
                let dx = b.x - a.x, dy = b.y - a.y, l = dx * dx + dy * dy
                let u = l == 0 ? 0 : min(1, max(0, ((p.x - a.x) * dx + (p.y - a.y) * dy) / l))
                return hypot(p.x - a.x - u * dx, p.y - a.y - u * dy)
            }.min() ?? .infinity
        }.sorted()
    }

    /// Belirsizliği yüksek yazılan ama düzgün ilerleyen ölçümde de köşe kesilmez.
    @Test(arguments: [4.0, 8, 16, 25, 35]) func lineFollowsTheCorner(acc: Double) {
        for seed in 1...3 {
            let (raw, track) = Self.ride(UInt64(seed), acc: acc)
            let d = Self.far(raw, track.map { $0.points.map { (($0.lon - 29) * Simulator.kx, ($0.lat - 41) * Simulator.ky) } })
            #expect(d[d.count * 95 / 100] < 1.5, "±\(acc) m")
            #expect(d[d.count - 1] < 4, "±\(acc) m")
        }
    }

    /// Bütün günlerin haritasındaki sade çizgi ve kaydın kendi ekranındaki.
    @Test func mapLinesFollowTheCorner() throws {
        let (raw, track) = Self.ride(1, acc: 8)
        func point(_ a: [Double], _ i: Int) -> (x: Double, y: Double) { (x: (a[i + 1] - 29) * Simulator.kx, y: (a[i] - 41) * Simulator.ky) }
        func xy(_ l: [[Double]]) -> [[(x: Double, y: Double)]] {
            l.map { a in (0..<(a.count / 2)).map { point(a, $0 * 2) } }
        }
        #expect(Self.far(raw, xy(track.simpleLines())).last! < 7)
        let g = try #require(GPXReader(data: Data(GPX.write(track, name: "Deneme").utf8)))
        #expect(Self.far(raw, xy(try #require(g.detail().lines))).last! < 5)
    }
}
