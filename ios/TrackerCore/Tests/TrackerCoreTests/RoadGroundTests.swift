import Foundation
import Testing
@testable import TrackerCore

/// Haritaya eklenen yollar ve park edilen yere yanaşma. Yollar ve izler uydurmadır.
struct RoadGroundTests {
    static func line(_ p: [(Double, Double)]) -> [Double] {
        var out: [Double] = []
        for (x, y) in p { out.append(41 + y / Simulator.ky); out.append(29 + x / Simulator.kx) }
        return out
    }
    static func xy(_ l: [Double]) -> [(x: Double, y: Double)] {
        var out: [(x: Double, y: Double)] = []
        for i in stride(from: 0, to: l.count, by: 2) { out.append((x: (l[i + 1] - 29) * Simulator.kx, y: (l[i] - 41) * Simulator.ky)) }
        return out
    }
    /// Yatay bir sokak (y sabit) eklenmiş mi?
    static func has(_ w: [[(x: Double, y: Double)]], y: Double) -> Bool { w.contains { p in p.allSatisfy { abs($0.y - y) < 1 } } }
    static func has(_ w: [[(x: Double, y: Double)]], x: Double) -> Bool { w.contains { p in p.allSatisfy { abs($0.x - x) < 1 } } }
    /// Bakılan yer (m).
    static func ways(_ g: RoadGround, _ lines: [[Double]], _ x0: Double = 0, _ y0: Double = 0, _ x1: Double = 1000, _ y1: Double = 1000) -> [[Double]] {
        g.ways(near: lines, south: 41 + y0 / Simulator.ky, west: 29 + x0 / Simulator.kx, north: 41 + y1 / Simulator.ky, east: 29 + x1 / Simulator.kx)
    }

    /// Yalnızca üstünden geçilen sokak ve onu kesenler; öteki sokaklar eklenmez.
    @Test func onlyTheStreetsAlongTheLine() {
        let g = RoadGround(net: FakeRoads.net(FakeRoads.grid))
        let w = Self.ways(g, [Self.line([(210, 305), (390, 305)])]).map { Self.xy($0) }
        #expect(Self.has(w, y: 300) && Self.has(w, x: 300))
        #expect(!Self.has(w, y: 200) && !Self.has(w, y: 400) && !Self.has(w, x: 500))
    }

    @Test func emptyWhereThereIsNothing() {
        let g = RoadGround(net: FakeRoads.net(FakeRoads.grid))
        #expect(Self.ways(g, []).isEmpty)
        // İz bakılan yerin dışında; yol verisi olmayan yer; fazla geniş bakış.
        #expect(Self.ways(g, [Self.line([(600, 600), (900, 600)])], 0, 0, 400, 400).isEmpty)
        #expect(Self.ways(g, [Self.line([(50_000, 50_000), (50_400, 50_000)])], 49_000, 49_000, 51_000, 51_000).isEmpty)
        #expect(Self.ways(g, [Self.line([(100, 100), (900, 100)])], 0, 0, 20_000, 1000).isEmpty)
        #expect(Self.ways(g, [Self.line([(100, 100), (900, 100)])], 500, 500, 500, 500).isEmpty)
    }

    /// Uzun iz bakılan yerin içinden geçip gider: içeride kalan yerin yolları bulunur.
    @Test func lineCrossingTheView() {
        let g = RoadGround(net: FakeRoads.net(FakeRoads.grid))
        let w = Self.ways(g, [Self.line([(-90_000, 500), (90_000, 500)])], 300, 300, 700, 700).map { Self.xy($0) }
        #expect(Self.has(w, y: 500) && !Self.has(w, y: 600))
    }

    /// Yaya yolu eklenmez: park içi yürüyüş yolun üstünde görünmesin.
    @Test func footpathsStayOut() {
        let g = RoadGround(net: FakeRoads.net([([(0, 100), (900, 100)], false), ([(0, 110), (900, 110)], false)], foot: [1]))
        #expect(Self.ways(g, [Self.line([(100, 105), (800, 105)])]).count == 1)
    }

    /// Yolun 11 m kenarına park eden araç: çizgi durağa dik inmez, yana kayarak yanaşır.
    @Test func carPullsOverWithoutAStep() {
        let net = FakeRoads.net([((0...10).map { (Double($0) * 100, 100.0) }, false)])
        for back in [false, true] {
            var raw = RoadMatchTests.ride([(50, 100), (900, 100)], shift: (0, 0), noise: 0.2, acc: 5)
            let i = back ? 0 : raw[0].points.count - 1
            raw[0].points[i].lat -= 11 / Simulator.ky
            let out = RoadMatcher(net: net).apply(raw), p = RoadMatchTests.xy(out)
            #expect(out[0].points[back ? 0 : out[0].points.count - 1] == raw[0].points[i])
            for (a, b) in zip(p, p.dropFirst()) where hypot(b.x - a.x, b.y - a.y) > 0.5 { #expect(abs(b.y - a.y) <= 0.5 * abs(b.x - a.x)) }
            // Yanaşma dışında yolun üstündedir, saat geri gitmez.
            #expect(p.filter { $0.x > 110 && $0.x < 840 }.allSatisfy { abs($0.y - 100) < 1 })
            #expect(zip(out[0].points, out[0].points.dropFirst()).allSatisfy { $0.t <= $1.t })
        }
        // Yolun 40 m içerisindeki otopark olduğu gibi kalır.
        var far = RoadMatchTests.ride([(50, 100), (900, 100)], shift: (0, 0), noise: 0.2, acc: 5)
        far[0].points[far[0].points.count - 1].lat -= 40 / Simulator.ky
        #expect(RoadMatchTests.xy(RoadMatcher(net: net).apply(far)).dropLast().allSatisfy { abs($0.y - 100) < 1 })
    }

    /// Ölçümler yerinde sayarken çizgi köşeye kadar uzanıp dönmez.
    @Test func noExcursionWhileStandingStill() {
        let net = FakeRoads.net([([(0, 100), (500, 100), (530, 100)], false), ([(530, 100), (530, 108), (0, 108)], false)])
        var raw = RoadMatchTests.ride([(50, 100), (504, 100)], shift: (0, 0), noise: 0.1, acc: 7)
        var t = raw[0].points.last!.t
        raw[0].points.removeLast()
        let la = 41 + 108 / Simulator.ky
        for x in stride(from: 500.0, to: 200, by: -8) {
            t += 1
            raw[0].points.append(TrackPoint(t: t, lat: la, lon: 29 + x / Simulator.kx, ele: 50, acc: 7, motion: .automotive, role: .move, hr: nil))
        }
        let out = RoadMatcher(net: net).apply(raw)
        #expect(RoadMatchTests.xy(out).map(\.x).max()! < 520)
    }

    /// Uydu yokken tamamlanan yol yonca kavşakta dönüp kendini kesmez: düz giden araç düz çizilir.
    @Test func noLoopWhileTheSatelliteIsGone() {
        // Yol 400'de kopuk; veriye göre ancak halkadan geçilerek sürülebiliyor.
        let loop = [(400.0, 100.0), (520, 100), (560, 60), (520, 20), (480, 60), (480, 140), (600, 140), (640, 100), (1000, 100)]
        let net = FakeRoads.net([([(0, 100), (200, 100), (400, 100)], true), (loop, true)])
        var raw = RoadMatchTests.ride([(20, 100), (980, 100)], shift: (0, 0), noise: 0.1, acc: 5)
        let t0 = raw[0].points[0].t
        raw[0].points.removeAll { $0.t > t0 + 46 && $0.t < t0 + 78 }
        let p = RoadMatchTests.xy(RoadMatcher(net: net).apply(raw))
        #expect(p.allSatisfy { abs($0.y - 100) < 15 })
        #expect(zip(p, p.dropFirst()).allSatisfy { $1.x >= $0.x - 1 })
    }
}
