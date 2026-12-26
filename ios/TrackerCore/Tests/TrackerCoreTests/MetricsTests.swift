import Foundation
import Testing
@testable import TrackerCore

@Suite struct MetricsTests {
    private let utc = TimeZone(identifier: "UTC")!
    private typealias P = (t: Double?, x: Double, ele: Double?)

    /// x: doğuya metre.
    private func gpx(_ p: [P], hr: Int? = nil) -> GPXReader {
        let k = 111_195.0 * cos(41 * Double.pi / 180)
        let pts = p.map { q -> String in
            var s = "<trkpt lat=\"41.0\" lon=\"\(29 + q.x / k)\">"
            if let e = q.ele { s += "<ele>\(e)</ele>" }
            if let t = q.t { s += "<time>\(Date(timeIntervalSince1970: t).formatted(.iso8601))</time>" }
            if let hr { s += "<extensions><gpxtpx:TrackPointExtension><gpxtpx:hr>\(hr)</gpxtpx:hr></gpxtpx:TrackPointExtension></extensions>" }
            return s + "</trkpt>"
        }
        return GPXReader(data: Data("<gpx xmlns:gpxtpx=\"http://x\"><trk><trkseg>\(pts.joined())</trkseg></trk></gpx>".utf8))!
    }

    /// `r` saniyelerinde, `x0`dan başlayıp `v` hızıyla giden noktalar.
    private func run(_ r: ClosedRange<Int>, v: Double, x0: Double = 0, t0: Double = 0, ele: (Double) -> Double? = { _ in nil }) -> [P] {
        var out: [P] = []
        for i in r {
            let k = Double(i - r.lowerBound)
            out.append((t0 + Double(i), x0 + k * v, ele(k)))
        }
        return out
    }

    private func near(_ a: Double?, _ b: Double, _ tol: Double) -> Bool { a.map { abs($0 - b) <= tol } ?? false }

    @Test func speedIgnoresWaiting() {
        // 10 m/sn ile 300 sn, 200 sn kırmızı ışık, 300 sn 20 m/sn.
        var p = run(0...300, v: 10)
        p += run(301...500, v: 0.01, x0: 3000)
        p += run(501...800, v: 20, x0: 3020)
        let m = gpx(p, hr: 120).detail(timeZone: utc).total
        #expect(near(m.meters, 9000, 60))
        #expect(near(m.moving, 600, 15))
        #expect(near(m.averageSpeed, 15, 0.4))
        #expect(near(m.maxSpeed, 20, 0.3))
        #expect(m.maxSpeedAt! >= 495)
        #expect(near(m.paused, 200, 15))
        #expect(m.averageHeart == 120 && m.hrMax == 120)
        #expect(m.points == 801)
    }

    @Test func jumpIsNotMaxSpeed() {
        var p = run(0...600, v: 1.4)
        p[300].x += 120
        for i in 450...600 { p[i].x += 90 }
        let m = gpx(p).detail(timeZone: utc).total
        #expect(near(m.maxSpeed, 1.4, 0.4))
        #expect(m.maxEle == nil)
    }

    @Test func climbIgnoresNoise() {
        let p = run(0...1000, v: 5) { k in
            let up = k <= 500 ? k : 1000 - k, noise = Int(k) % 2 == 0 ? 1.0 : -1.0
            return 100 + up * 0.4 + noise
        }
        let m = gpx(p).detail(timeZone: utc).total
        #expect(near(m.gain, 200, 8) && near(m.loss, 200, 8))
        #expect(near(m.maxEle, 300, 2) && near(m.minEle, 100, 2))
        // Hep 0 yazan cihazda rakım yoktur.
        #expect(gpx(p.map { ($0.t, $0.x, 0) }).detail(timeZone: utc).total.maxEle == nil)
    }

    @Test func daysAreSeparateAndAdd() {
        // Gece yarısını aşan yol.
        let p = run(0...1200, v: 10, t0: 85_800) { _ in 10 }
        let d = gpx(p).detail(timeZone: utc)
        #expect(Set(d.days.keys) == ["1970-01-01", "1970-01-02"])
        #expect(near(d.days["1970-01-01"]?.meters, 6000, 40))
        #expect(near(d.days["1970-01-02"]?.maxSpeed, 10, 0.2))
        #expect(near(d.total.meters, 12_000, 40))
        #expect(d.total.start == 85_800 && d.total.end == 87_000)
    }

    @Test func profileIsShort() {
        let p = run(0...20_000, v: 8) { 100 + $0 / 100 }
        let s = gpx(p).detail(timeZone: utc).profile
        #expect(s.count == TrackDetail.samples)
        #expect(near(s.last?.km, 160, 2) && near(s.last?.ele, 300, 3) && near(s[60].speed, 28.8, 0.5))
        #expect(zip(s, s.dropFirst()).allSatisfy { $0.km < $1.km })
        // Her nokta oradan geçilen anı bilir: saniyede 8 m.
        #expect(s.allSatisfy { near($0.t, $0.km * 1000 / 8, 30) })
        // Tarihsiz izde hız yoktur, rakım vardır.
        let u = gpx(p.map { (nil, $0.x, $0.ele) }).detail(timeZone: utc)
        #expect(u.total.averageSpeed == nil && u.total.maxSpeed == nil && near(u.total.maxEle, 300, 1))
        #expect(u.profile.allSatisfy { $0.speed == nil && $0.t == nil && $0.ele != nil })
    }

    @Test func flightIsLeftOut() {
        var p = run(0...300, v: 10) { _ in 50 }
        p += run(301...3300, v: 230, x0: 3230) { _ in 10_000 }
        let m = gpx(p).detail(timeZone: utc).total
        #expect(near(m.maxSpeed, 10, 1))
        #expect(near(m.maxEle, 50, 1))
        #expect(m.gain < 5)
        // Saniyede bir kaydedilen uçuş yer yolu değildir.
        #expect(gpx(p).record(id: "a", districts: nil, timeZone: utc).distance < 3500)
    }

    @Test func phoneDay() {
        let pts = (0...600).map { TrackPoint(t: Double($0), lat: 41, lon: 29 + Double($0) * 5 / 83_920, ele: 20, acc: 5, motion: .cycling, role: .move, hr: 130) }
        let m = TrackDetail([Segment(gap: nil, points: pts)], timeZone: utc).total
        #expect(near(m.averageSpeed, 5, 0.1) && near(m.maxSpeed, 5, 0.1) && m.hrMax == 130 && m.maxEle == 20)
        #expect(TrackDetail([], timeZone: utc).total == TrackMetrics())
    }

    @Test func monthTakesTheLongerSource() {
        func rec(_ id: String, _ from: Double, _ to: Double, _ m: Double) -> ArchiveRecord { ArchiveRecord(id: id, name: id, start: from, end: to, distance: m, lines: [], districts: []) }
        func day(_ n: String, _ m: Double) -> DaySummary {
            var d = DaySummary(day: n, items: [], track: [], districts: nil)
            d.trips = [.init(mode: .foot, from: 0, to: 60, meters: m)]
            return d
        }
        let s = Passport.sources(days: [day("1970-01-01", 5000), day("1970-01-02", 10)], records: [rec("a", 0, 3600, 900), rec("b", 90_000, 93_600, 4000), rec("saat", 90_100, 93_500, 3900), rec("c", 100_000, 103_600, 100)],
                                 from: "1970-01-01", to: "1970-02-01", timeZone: utc)
        #expect(s == ["1970-01-01": .phone, "1970-01-02": .records(["b", "c"])])
    }

    /// Üç günlük dosya: yalnızca ortadaki gün, toplamlardaki yoluyla aynı.
    @Test func oneDayOfLongFile() {
        let p = run(80_000...86_000, v: 10) { _ in 50 } + run(90_000...93_600, v: 20, x0: 60_000) { _ in 80 } + run(180_000...181_000, v: 5, x0: 132_000) { _ in 20 }
        let g = gpx(p), r = g.record(id: "a", districts: nil, timeZone: utc), one = g.day("1970-01-02", timeZone: utc)
        #expect(r.days?.count == 3)
        #expect(near(one?.detail.total.meters, r.days!["1970-01-02"]!, 200) && near(one?.detail.total.averageSpeed, 20, 0.5))
        #expect(one!.detail.days.keys.sorted() == ["1970-01-02"] && one!.detail.total.start == 90_000)
        // Çizgi de yalnızca o günündür.
        let lon = one!.lines.flatMap { l in stride(from: 1, to: l.count, by: 2).map { l[$0] } }
        #expect(lon.max()! - lon.min()! < 1 && r.lines.flatMap { $0 }.count >= one!.lines.flatMap { $0 }.count)
        #expect(g.day("1970-01-05", timeZone: utc) == nil && g.day("bozuk", timeZone: utc) == nil)
    }

    @Test func largeFileIsQuick() {
        let n = 200_000, k = 83_920.0
        let pts = (0..<n).map { GPXReader.Point(lat: 41, lon: 29 + Double($0) * 10 / k, t: Double($0), ele: Float($0 % 500), hr: nil) }
        let t = Date()
        let d = TrackDetail(pieces: [.init(points: pts)], timeZone: utc)
        print("200 bin nokta: \(Date().timeIntervalSince(t)) sn")
        #expect(d.days.count == 3)
    }
}
