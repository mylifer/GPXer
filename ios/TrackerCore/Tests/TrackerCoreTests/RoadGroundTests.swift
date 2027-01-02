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

    /// Otoparkın kısa aralığı boşlukta çizgicik gibi durmaz; yola bağlanan kısa sokak ise görünür.
    @Test func looseStubsStayOut() {
        let g = RoadGround(net: FakeRoads.net([([(0, 100), (500, 100), (900, 100)], false), ([(300, 90), (300, 60)], false), ([(500, 100), (500, 140)], false)]))
        let w = Self.ways(g, [Self.line([(100, 100), (800, 100)])]).map { Self.xy($0) }
        #expect(Self.has(w, y: 100) && Self.has(w, x: 500) && !Self.has(w, x: 300))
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

    /// Saat, x, y (m) ve belirsizlikten iz.
    static func track(_ p: [(t: Double, x: Double, y: Double)], acc: Double) -> [TrackPoint] {
        p.map { q in
            let la = 41 + q.y / Simulator.ky, lo = 29 + q.x / Simulator.kx
            return TrackPoint(t: q.t, lat: la, lon: lo, ele: 50, acc: acc, motion: .automotive, role: .move, hr: nil)
        }
    }
    typealias Mark = (t: Double, x: Double, y: Double)
    /// Saniyede `step` m, y sabit.
    static func straight(_ n: ClosedRange<Int>, step: Double, most: Double = 1e9, t0: Double = 0, x0: Double = 0) -> [Mark] {
        var out: [Mark] = []
        for i in n { out.append((t: t0 + Double(i), x: x0 + min(Double(i) * step, most), y: 100)) }
        return out
    }
    static func flat(_ p: [TrackPoint]) -> [(x: Double, y: Double)] { RoadMatchTests.xy([Segment(gap: nil, points: p)]) }

    /// Ölçüm yerinde sayarken çizgi köşeye kadar uzanıp dönmüş: o sokağa girilmemiştir.
    @Test func noExcursionWhileStandingStill() {
        let spur: [Mark] = [(12.3, 100, 117), (12.5, 93, 117), (12.7, 100, 117)]
        let raw = Self.track(Self.straight(0...20, step: 10, most: 100), acc: 9)
        let fit = Self.track(Self.straight(0...12, step: 10, most: 100) + spur + Self.straight(13...20, step: 10, most: 100), acc: 9)
        #expect(Self.flat(RoadMatcher.trusted(fit, raw)).allSatisfy { abs($0.y - 100) < 1 })
        // Köşeyi dönen yol uzundur ama geri gelmez: ona dokunulmaz.
        let corner = Self.track([(0, 0, 100), (2, 40, 100), (5, 90, 101), (6, 99, 108), (8, 100, 150), (10, 100, 180)], acc: 5)
        let road = Self.track([(0, 0, 100), (2, 40, 100), (5, 90, 100), (5.6, 100, 100), (6, 100, 108), (8, 100, 150), (10, 100, 180)], acc: 5)
        #expect(RoadMatcher.trusted(road, corner) == road)
    }

    /// Uydu yokken tamamlanan yol yonca kavşakta dönüp kendini kesmez: düz giden araç düz çizilir.
    @Test func noLoopWhileTheSatelliteIsGone() {
        let before = Self.straight(0...10, step: 25), after = Self.straight(0...10, step: 25, t0: 42, x0: 1050)
        let raw = Self.track(before + after, acc: 8)
        let loop: [Mark] = [(15, 400, 100), (18, 520, 100), (21, 600, 60), (24, 520, 20), (27, 460, 60), (30, 460, 140), (36, 800, 140)]
        let out = Self.flat(RoadMatcher.trusted(Self.track(before + loop + after, acc: 8), raw))
        #expect(out.allSatisfy { abs($0.y - 100) < 1 })
        // Kendini kesmeyen virajlı yol gerçek olabilir: kalır.
        let bend: [Mark] = [(15, 400, 100), (20, 520, 380), (25, 640, 100), (30, 760, 380), (36, 900, 100)]
        let road = Self.track(before + bend + after, acc: 8)
        #expect(RoadMatcher.trusted(road, raw) == road)
    }
}
