import Testing
@testable import TrackerCore

/// Araçta en üst GPS gücü istenir; yürürken ve uzun duruşta istenmez.
struct DrivingTests {
    struct Ride {
        var e = Engine(), t = 1_700_000_000.0, x = 0.0
        mutating func go(_ n: Int, _ v: Double, va: Double = 0.8) {
            for _ in 0..<n { t += 1; x += v; e.handle(.fix(Fix(t: t, lat: 41, lon: 29 + x / Simulator.kx, acc: 10, speed: v, speedAcc: va))) }
        }
        mutating func motion(_ k: MotionKind) { e.handle(.motion(t: t, kind: k, since: t)) }
    }

    /// Algılayıcı susarken de saniyeler içinde anlaşılır.
    @Test func speedIsEnough() {
        var r = Ride(); r.motion(.walking); r.go(120, 1.4)
        #expect(!r.e.isDriving)
        r.motion(.unknown); r.go(3, 6)
        #expect(r.e.isDriving)
    }

    @Test func redLightKeepsIt() {
        var r = Ride(); r.motion(.unknown); r.go(30, 10); r.go(120, 0)
        #expect(r.e.isDriving)
        r.go(200, 0)
        #expect(!r.e.isDriving)
    }

    @Test func walkingRunningCyclingDoNot() {
        for (k, v) in [(MotionKind.walking, 1.5), (.running, 4), (.cycling, 7)] {
            var r = Ride(); r.motion(k); r.go(300, v)
            #expect(!r.e.isDriving, "\(k)")
        }
        // Arabadan inip yürüyünce hemen biter; hatalı hız araç saydırmaz.
        var r = Ride(); r.motion(.automotive); r.go(60, 12); r.motion(.walking); r.go(5, 1.4)
        #expect(!r.e.isDriving)
        r.motion(.unknown); r.go(20, 9, va: 4)
        #expect(!r.e.isDriving)
    }

    /// Kapalı otoparkta inilir: hız hiç gelmez, algılayıcı yürüyor der.
    @Test func walkingIndoorsEndsIt() {
        var r = Ride(); r.motion(.automotive); r.go(60, 0); r.motion(.walking)
        #expect(r.e.isDriving)
        for _ in 0..<5 { r.t += 5; r.e.handle(.fix(Fix(t: r.t, lat: 41, lon: 29 + r.x / Simulator.kx, acc: 30))) }
        #expect(!r.e.isDriving)
    }
}
