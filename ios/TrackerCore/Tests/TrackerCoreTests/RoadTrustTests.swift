import Foundation
import Testing
@testable import TrackerCore

/// Yola oturtma kesin GPS'i ezmez; kaydın denetimi de ezildiğinde bunu söyler.
struct RoadTrustTests {
    typealias XY = (x: Double, y: Double)

    /// Her ölçümün çizgiye uzaklığının en büyüğü (m).
    static func worst(_ raw: [Segment], _ out: [Segment]) -> Double {
        let p = RoadMatchTests.xy(raw).dropFirst().dropLast().map { (x: $0.x, y: $0.y) }
        return CornerTests.far(p, [RoadMatchTests.xy(out)]).last ?? 0
    }

    static func events(_ s: [Segment]) -> [RawEvent] {
        s.flatMap(\.points).map { .fix(Fix(t: $0.t, lat: $0.lat, lon: $0.lon, acc: $0.acc, speed: 8)) }
    }

    /// Yoldan çıkıp otoparka giren araç: çizgi girişte donmaz, içeri de izler.
    @Test func carParkFollowsTheMeasurements() {
        let raw = RoadMatchTests.ride([(50, 100), (560, 100), (560, 150), (610, 165), (650, 140)], shift: (1, -1), noise: 0.3, acc: 3)
        let out = RoadMatcher(net: FakeRoads.net(FakeRoads.grid)).apply(raw)
        #expect(Self.worst(raw, out) < 7)
        // Yoldayken yine yolun üstündedir.
        #expect(RoadMatchTests.xy(out).filter { $0.x > 80 && $0.x < 480 }.map { abs($0.y - 100) }.max()! < 1)
        let t = out[0].points.map(\.t)
        #expect(zip(t, t.dropFirst()).allSatisfy { $0 <= $1 })
        #expect(TrackAudit(events: Self.events(raw), track: out).issues.isEmpty)
    }

    /// Yol verisi 14 m kaymış: ölçüm kesinse ölçülen, kabaysa yol çizilir.
    @Test func preciseBeatsAShiftedRoad() {
        let net = FakeRoads.net([((0...10).map { (Double($0) * 100, 114.0) }, false)])
        let sure = RoadMatchTests.ride([(50, 100), (900, 100)], shift: (0, 0), noise: 0.3, acc: 3)
        #expect(Self.worst(sure, RoadMatcher(net: net).apply(sure)) < 1)
        let rough = RoadMatchTests.ride([(50, 100), (900, 100)], shift: (0, 0), noise: 0.3, acc: 14)
        #expect(RoadMatchTests.xy(RoadMatcher(net: net).apply(rough)).dropFirst(3).dropLast(3).map { abs($0.y - 114) }.max()! < 2)
    }

    /// Yol verisi gerçek yoldan yavaşça ayrılıyor: çizgi ölçüme basamak yapmadan döner.
    @Test func leavesTheRoadWithoutAStep() {
        let net = FakeRoads.net([((0...10).map { (Double($0) * 100, 100 + Double($0) * 4) }, false)])
        let raw = RoadMatchTests.ride([(20, 100), (980, 100)], shift: (0, 0), noise: 0.1, acc: 3)
        let out = RoadMatcher(net: net).apply(raw), p = RoadMatchTests.xy(out).dropFirst().dropLast()
        #expect(Self.worst(raw, out) < 7)
        #expect(zip(p, p.dropFirst()).filter { $1.x - $0.x > 1 }.allSatisfy { abs($1.y - $0.y) / ($1.x - $0.x) < 0.25 })
    }

    @Test func auditSeesWhatIsWrong() {
        let raw = RoadMatchTests.ride([(50, 100), (900, 100)], shift: (0, 0), noise: 0.3, acc: 3), e = Self.events(raw)
        let good = TrackAudit(events: e, track: raw)
        #expect(good.issues.isEmpty && good.fixes > 80 && good.median < 1)
        // Bir parça 30 m yana kaymış.
        var off = raw
        for i in 40..<60 { off[0].points[i].lat += 30 / Simulator.ky }
        let a = TrackAudit(events: e, track: off)
        #expect(a.count(.off) == 1 && a.issues.contains { $0.kind == .off && abs($0.meters - 30) < 3 })
        // Gidilmeyen yere girip çıkan uç.
        var spur = raw
        var q = raw[0].points[50]; q.lat += 40 / Simulator.ky
        spur[0].points.insert(contentsOf: [q, raw[0].points[50]], at: 51)
        #expect(TrackAudit(events: e, track: spur).issues.map(\.kind) == [.spur])
        // Uydu 40 sn yok: tamamlandıysa tahmin, tamamlanmadıysa kopukluk.
        let gap = Array(e[..<30] + e[70...])
        #expect(TrackAudit(events: gap, track: raw).issues.map(\.kind) == [.guessed])
        let cut = [Segment(gap: nil, points: Array(raw[0].points[..<30])), Segment(gap: .signal, points: Array(raw[0].points[70...]))]
        #expect(TrackAudit(events: gap, track: cut).issues.map(\.kind) == [.cut])
        #expect(TrackAudit(events: [], track: []).issues.isEmpty)
    }

    /// Gönderilen özet: saat ve metre vardır, yer yoktur.
    @Test func summaryHasNoPlace() {
        let raw = RoadMatchTests.ride([(50, 100), (900, 100)], shift: (0, 0), noise: 0.3, acc: 3)
        var off = raw
        for i in 40..<60 { off[0].points[i].lat += 30 / Simulator.ky }
        let a = TrackAudit(events: Self.events(raw), track: off), s = a.summary(title: "deneme", timeZone: TimeZone(identifier: "UTC")!)
        #expect(a.faults == 1)
        // Kayan 20 noktanın ilk ve sonuncusu, eğik geçiş çizgisine 8 m uzaktadır: sayılmaz.
        #expect(s.contains("22.14.01 kayma 17 sn 30 m"), "\(s)")
        #expect(s.firstMatch(of: /\d+\.\d{3,}/) == nil)
    }
}
