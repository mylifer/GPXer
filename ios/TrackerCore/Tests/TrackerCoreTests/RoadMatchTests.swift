import Foundation
import Testing
@testable import TrackerCore

/// Uydurma yollar: 100 m aralıklı ızgara (41°K, 29°D çevresi).
enum FakeRoads {
    static let x0 = 2_900_000, y0 = 4_100_000

    static func num(_ b: inout [UInt8], _ v: Int) {
        var n = v
        while n > 127 { b.append(UInt8(n & 127 | 128)); n >>= 7 }
        b.append(UInt8(n))
    }
    static func zig(_ n: Int) -> Int { n >= 0 ? n * 2 : -n * 2 - 1 }

    /// Yollar m cinsinden; her nokta düğümdür.
    static func net(_ ways: [(points: [(Double, Double)], oneWay: Bool)]) -> RoadNet {
        var body: [UInt8] = []
        for w in ways {
            num(&body, w.points.count * 2 + (w.oneWay ? 1 : 0))
            var px = x0, py = y0
            for p in w.points {
                let x = x0 + Int((p.0 / Simulator.kx * 1e5).rounded()), y = y0 + Int((p.1 / Simulator.ky * 1e5).rounded())
                num(&body, zig(x - px) * 2 + 1); num(&body, zig(y - py))
                (px, py) = (x, y)
            }
        }
        var d = Data("YOL1".utf8)
        for v in [x0, y0, 2000, 1, 1, 0, body.count] { withUnsafeBytes(of: Int32(v).littleEndian) { d.append(contentsOf: $0) } }
        return RoadNet(d + Data(body))!
    }

    static var grid: [(points: [(Double, Double)], oneWay: Bool)] {
        (0...10).flatMap { i -> [(points: [(Double, Double)], oneWay: Bool)] in
            let c = Double(i) * 100
            return [((0...10).map { (Double($0) * 100, c) }, false), ((0...10).map { (c, Double($0) * 100) }, false)]
        }
    }
}

struct RoadMatchTests {
    /// Köşelerden geçen yolculuk; ölçümler verilen kadar kayık ve titrek.
    static func ride(_ corners: [(Double, Double)], shift: (Double, Double) = (3, -4), noise: Double = 1, acc: Double = 5, seed: UInt64 = 1, motion: MotionKind = .automotive) -> [Segment] {
        var r = Rng(s: seed), t = 1_700_000_000.0, p: [TrackPoint] = []
        func add(_ x: Double, _ y: Double, _ role: TrackPoint.Role) {
            p.append(TrackPoint(t: t, lat: 41 + y / Simulator.ky, lon: 29 + x / Simulator.kx, ele: 50, acc: acc, motion: motion, role: role, hr: nil))
        }
        add(corners[0].0, corners[0].1, .depart)
        for (a, b) in zip(corners, corners.dropFirst()) {
            let l = hypot(b.0 - a.0, b.1 - a.1)
            for s in stride(from: 8.0, through: l, by: 8) {
                t += 1
                add(a.0 + (b.0 - a.0) * s / l + shift.0 + r.normal() * noise, a.1 + (b.1 - a.1) * s / l + shift.1 + r.normal() * noise, .move)
            }
        }
        t += 1
        add(corners.last!.0, corners.last!.1, .arrive)
        return [Segment(gap: nil, points: p)]
    }

    static func xy(_ s: [Segment]) -> [(x: Double, y: Double)] { s.flatMap(\.points).map { (($0.lon - 29) * Simulator.kx, ($0.lat - 41) * Simulator.ky) } }

    /// Izgaranın en yakın çizgisine uzaklık.
    static func off(_ p: (x: Double, y: Double)) -> Double {
        min(abs(p.x - (p.x / 100).rounded() * 100), abs(p.y - (p.y / 100).rounded() * 100))
    }

    static let path = [(50.0, 100.0), (300.0, 100.0), (300.0, 400.0), (700.0, 400.0), (700.0, 250.0)]

    @Test(arguments: [1, 2, 3, 4]) func driftedDriveSitsOnTheRoad(seed: UInt64) {
        let raw = Self.ride(Self.path, seed: seed), out = RoadMatcher(net: FakeRoads.net(FakeRoads.grid)).apply(raw)
        let p = Self.xy(out)
        #expect(p.map(Self.off).max()! < 1)
        // Dönüş, kavşağın kendisinden geçer.
        for c in Self.path[1...3] { #expect(p.map { hypot($0.x - c.0, $0.y - c.1) }.min()! < 1) }
        #expect(abs(out.distance - 1100) < 25)
        // Saat geri gitmez, uçlar ve ölçümlerin saatleri yerinde kalır.
        let t = out[0].points.map(\.t)
        #expect(zip(t, t.dropFirst()).allSatisfy { $0 <= $1 })
        #expect(out[0].points.first == raw[0].points.first && out[0].points.last == raw[0].points.last)
        #expect(Set(raw[0].points.map(\.t)).isSubset(of: Set(t)))
    }

    /// Konum birkaç saniye 50 m yana sıçrarsa yol üstünden sürer.
    @Test func jumpIsPassedOnTheRoad() {
        var raw = Self.ride([(50, 100), (900, 100)])
        for i in 40..<44 { raw[0].points[i].lat += 50 / Simulator.ky; raw[0].points[i].acc = 25 }
        let p = Self.xy(RoadMatcher(net: FakeRoads.net(FakeRoads.grid)).apply(raw))
        #expect(p.map { abs($0.y - 100) }.max()! < 1)
    }

    /// Yolu olmayan yerde ve yürürken çizgiye dokunulmaz.
    @Test func leavesTheRestAlone() {
        let m = RoadMatcher(net: FakeRoads.net(FakeRoads.grid))
        let field = Self.ride([(20, 1100), (500, 1400), (900, 1150)]), walk = Self.ride(Self.path.map { ($0.0, $0.1 + 6) }, motion: .walking)
        #expect(m.apply(field) == field)
        var slow = walk
        for i in slow[0].points.indices { slow[0].points[i].t = 1_700_000_000 + Double(i) * 6 }
        #expect(m.apply(slow) == slow)
        // Yolları çapraz kesen (tren gibi) gidiş de olduğu gibi kalır.
        let train = Self.ride([(20, 30), (900, 760)], shift: (0, 0))
        #expect(m.apply(train).distance < train.distance * 1.1)
    }

    /// Ters şeridin tek yönlü yolu ölçüme daha yakın olsa da seçilmez.
    @Test func picksTheRightCarriageway() {
        let net = FakeRoads.net([([(0, 100), (450, 100), (900, 100)], true), ([(900, 112), (450, 112), (0, 112)], true)])
        let p = Self.xy(RoadMatcher(net: net).apply(Self.ride([(50, 107), (850, 107)], shift: (0, 0))))
        #expect(p.dropFirst().dropLast().allSatisfy { abs($0.y - 100) < 1 })
    }

    /// Süren yolda parça parça hesap, tek seferdekiyle aynı çıkar; bitmiş kısım yeniden hesaplanmaz.
    @Test func growingDriveGivesTheSameLine() {
        let raw = Self.ride([(50, 100), (900, 100), (900, 600), (100, 600), (100, 900)]), net = FakeRoads.net(FakeRoads.grid)
        let whole = RoadMatcher(net: net).apply(raw), m = RoadMatcher(net: net)
        for n in stride(from: 20, to: raw[0].points.count, by: 25) { _ = m.apply([Segment(gap: nil, points: Array(raw[0].points[..<n]))]) }
        #expect(m.apply(raw) == whole)
    }

    @Test func brokenFileIsRefused() {
        #expect(RoadNet(Data("YOL".utf8)) == nil)
        #expect(RoadNet(Data("YOL1".utf8) + Data(repeating: 0xFF, count: 60)) == nil)
    }
}
