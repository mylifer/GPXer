import Foundation
import Testing
@testable import TrackerCore

/// Tünelde telefonun tahminleri: hız yok, belirsizlik büyür, yol geride kalır.
struct TunnelTests {
    /// Yay biçiminde yol, `s` metre sonra (doğu, kuzey).
    static func road(_ s: Double) -> (x: Double, y: Double) { let r = 6000.0; return (r * sin(s / r), r * (1 - cos(s / r))) }

    struct Drive {
        var e = Engine(), t = 1_700_000_000.0, s = 0.0
        mutating func fix(_ s: Double, _ acc: Double, _ v: Double?) {
            let p = TunnelTests.road(s)
            e.handle(.fix(Fix(t: t, lat: 41 + p.y / Simulator.ky, lon: 29 + p.x / Simulator.kx, acc: acc, alt: nil, altAcc: nil, speed: v, speedAcc: v == nil ? nil : 0.6)))
        }
        mutating func open(_ n: Int) { for _ in 0..<n { t += 1; s += 14; fix(s, 5, 14) } }
        /// Gerçek hız 14, tahmin edilen `guess`.
        mutating func tunnel(_ n: Int, guess: Double) {
            var g = s, acc = 5.0
            for i in 0..<n { t += 1; s += 14; g += guess; acc = min(149, acc + 0.5); fix(g, acc, nil); if i % 60 == 0 { e.handle(.tick(t: t, battery: nil)) } }
        }
        init() { e.handle(.motion(t: t, kind: .automotive, since: t)); open(200) }
    }

    @Test(arguments: [11.0, 14, 17]) func tunnelIsDrawn(guess: Double) {
        var d = Drive()
        d.tunnel(345, guess: guess)
        #expect(d.e.mode(at: d.t) != .sleep)
        // Daha içerideyken de ilerler.
        #expect(d.e.snapshot().distance > 6200.0)
        d.open(200)
        let s = d.e.snapshot()
        #expect(s.count == 1)
        let wrong: Double = abs(s.distance - 10_416.0)
        #expect(wrong < 100, "\(wrong)")
        for p in s[0].points {
            let x = (p.lon - 29) * Simulator.kx, y = (p.lat - 41) * Simulator.ky, off = abs(hypot(x, y - 6000) - 6000)
            #expect(off < 40, "\(off)")
        }
        // Bitince yalnızca bir yolculuk vardır.
        let kinds: [DayItem.Kind] = DayFlow.items(s).map(\.kind).filter { $0 != .stay }
        #expect(kinds == [DayItem.Kind.trip(.vehicle)])
    }

    /// Uzun tünelde GPS uyutulmaz; çıkış hemen yakalanır.
    @Test func longTunnelStaysAwake() {
        var d = Drive()
        for _ in 0..<9 { d.tunnel(1, guess: 13) }
        var asleep = false, g = d.s, acc = 14.0
        for _ in 0..<800 { d.t += 1; d.s += 14; g += 13; acc = min(149, acc + 0.5); d.fix(g, acc, nil); if d.e.mode(at: d.t) == .sleep { asleep = true } }
        #expect(!asleep)
        d.open(60)
        #expect(d.e.snapshot().count == 1)
    }

    /// Tahmin çıkışla uyuşmazsa (başka yola sapılmış) uydurma çizgi çizilmez.
    @Test func wrongGuessStaysAGap() {
        var d = Drive()
        d.tunnel(200, guess: 14)
        for _ in 0..<60 {
            d.t += 1
            d.e.handle(.fix(Fix(t: d.t, lat: 41 + 4000 / Simulator.ky, lon: 29 + 2800 / Simulator.kx, acc: 5, alt: nil, altAcc: nil, speed: 0, speedAcc: 0.5)))
        }
        #expect(d.e.snapshot().count == 2)
    }

    /// Aynı günlük aynı izi verir ve ekrana bakmak izi değiştirmez.
    @Test func lookingDoesNotChange() {
        var a = Drive(), b = Drive()
        for _ in 0..<30 { a.tunnel(10, guess: 12); b.tunnel(10, guess: 12); _ = b.e.snapshot() }
        a.open(100); b.open(100)
        #expect(a.e.snapshot() == b.e.snapshot())
    }
}
