import Foundation
import Testing
@testable import TrackerCore

/// Uydurma noktalar: 40° enlem çevresinde, metreyle verilir.
struct CleanTests {
    private let utc = TimeZone(identifier: "UTC")!
    /// 2020-06-01 00:00 UTC
    private let base = 1_590_969_600.0

    private func gpx(_ p: [(t: Double?, x: Double, y: Double)]) -> GPXReader {
        let pts = p.map { q in
            let time = q.t.map { "<time>\(Date(timeIntervalSince1970: base + $0).formatted(.iso8601))</time>" } ?? ""
            return "<trkpt lat=\"\(40 + q.y / 111_195)\" lon=\"\(30 + q.x / 85_180)\">\(time)</trkpt>"
        }
        return GPXReader(data: Data("<gpx><trk><trkseg>\(pts.joined())</trkseg></trk></gpx>".utf8))!
    }

    private func record(_ p: [(t: Double?, x: Double, y: Double)]) -> ArchiveRecord { gpx(p).record(id: "a.gpx", districts: nil, timeZone: utc) }

    /// 10 saniyede bir, 15 m/s.
    private func drive(_ n: Int, from t: Double = 0) -> [(t: Double?, x: Double, y: Double)] { (0..<n).map { (t + Double($0) * 10, Double($0) * 150, 0) } }

    @Test func plainDriveIsUntouched() {
        let r = record(drive(200))
        #expect(abs(r.distance - 199 * 150) < 60)
        #expect(r.lines.count == 1)
        #expect(r.air == nil)
        #expect(r.days?.count == 1)
    }

    /// Her birkaç noktada bir 18 km öteye sıçrayan dosya on binlerce km görünüyordu.
    @Test func repeatedJumpsAreDropped() {
        var p = drive(3000)
        for i in stride(from: 5, to: p.count, by: 7) { p[i].y += 18_000 }
        let r = record(p)
        #expect(abs(r.distance - 2999 * 150) < 3000)
    }

    @Test func longStayAtWrongPlaceIsDropped() {
        var p = drive(400)
        for i in 100..<200 { p[i].x += 400_000 }
        let r = record(p)
        #expect(r.distance < 400 * 150)
        #expect(r.distance > 290 * 150)
        // Yanlış yerdeki parça haritada da görünmez.
        #expect(r.lines.joined().allSatisfy { $0 < 41 })
    }

    @Test func alternatingFarPlacesNeverReachImpossibleDistance() {
        // İki cihazın birbirine karışmış izi: 5 saniyede bir 9 km gidip gelir.
        let p = (0..<17_000).map { (t: Double?(Double($0) * 5), x: Double($0 % 2) * 9000, y: Double($0)) }
        #expect(record(p).distance < 200_000)
    }

    @Test func flightIsNotGround() {
        var p = drive(50)
        let t = 500.0, x = 49 * 150.0
        for i in 1...60 { p.append((t + Double(i) * 60, x + Double(i) * 13_000, 0)) }
        let end = p.last!
        for i in 1...50 { p.append((end.t! + Double(i) * 10, end.x + Double(i) * 150, 0)) }
        let r = record(p)
        #expect(abs((r.air ?? 0) - 780_000) < 8000)
        #expect(abs(r.distance - 99 * 150) < 400)
        #expect(r.lines.count == 3)
    }

    /// Aylar süren tek dosyanın yolu ilk güne yazılmaz.
    @Test func longFileIsSplitIntoDays() {
        let p = (0..<30).flatMap { d in drive(200, from: Double(d) * 86_400 + 36_000) }
        let r = record(p)
        #expect(r.days?.count == 30)
        let one = r.days?["2020-06-01"] ?? 0
        #expect(abs(one - 199 * 150) < 200)
        let s = Passport(days: [DaySummary](), records: [r], timeZone: utc)
        #expect(s.days == 30)
        #expect(abs((s.best?.meters ?? 0) - 199 * 150) < 200)
        #expect(Passport(days: [DaySummary](), records: [r], from: "2020-06-10", to: "2020-06-12", timeZone: utc).days == 2)
    }

    private func files(_ p: [[(t: Double?, x: Double, y: Double)]]) -> GPXReader {
        let seg = p.map { s in "<trkseg>" + s.map { "<trkpt lat=\"\(40 + $0.y / 111_195)\" lon=\"\(30 + $0.x / 85_180)\"><time>\(Date(timeIntervalSince1970: base + $0.t!).formatted(.iso8601))</time></trkpt>" }.joined() + "</trkseg>" }
        return GPXReader(data: Data("<gpx><trk>\(seg.joined())</trk></gpx>".utf8))!
    }

    /// Telefon bir süre okyanusun ötesinde görünür: noktalar ayrı parçadadır.
    @Test func farDotBetweenSegmentsIsDropped() {
        let far = [(t: Double?(12_000), x: -7_000_000.0, y: 0.0), (t: Double?(15_000), x: -7_000_100.0, y: 0.0)]
        let r = files([drive(200), far, drive(200, from: 40_000)]).record(id: "a", districts: nil, timeZone: utc)
        #expect(r.lines.count == 2)
        // Bir günde uçakla gidip gelinen şehir kalır.
        let city = drive(300, from: 9000).map { (t: $0.t, x: $0.x + 400_000, y: $0.y) }
        #expect(files([drive(200), city, drive(200, from: 40_000)]).record(id: "a", districts: nil, timeZone: utc).lines.count == 3)
    }

    @Test func farFileIsDropped() {
        func r(_ id: String, _ a: Double, _ b: Double, _ lat: Double, _ lon: Double, _ m: Double) -> ArchiveRecord {
            ArchiveRecord(id: id, name: id, start: base + a, end: base + b, distance: m, lines: [[lat, lon, lat, lon + 0.01]], districts: [])
        }
        let home = [r("a", 0, 3600, 41, 29, 9000), r("c", 50_000, 53_000, 41, 29, 9000)]
        #expect(ArchiveRecord.sane(home + [r("b", 20_000, 20_100, 40, -170, 100)]).map(\.id) == ["a", "c"])
        // Haftalar süren gerçek yolculuk.
        #expect(ArchiveRecord.sane([home[0], r("b", 500_000, 900_000, 42, -71, 100), r("c", 2_000_000, 2_003_000, 41, 29, 9000)]).count == 3)
    }

    @Test func scatteredOldRecordIsReadOnce() {
        var r = ArchiveRecord(id: "a", name: "a", start: base, end: base + 3600, distance: 5000, lines: [[41, 29, 41, 29.1], [40, -170, 40, -170]], districts: [], days: ["2020-06-01": 5000])
        #expect(r.suspect)
        r.rule = ArchiveRecord.rule
        #expect(!r.suspect)
    }

    @Test func minuteResolutionIsNotAJump() {
        let p = (0..<600).map { (t: Double?((Double($0) * 10 / 60).rounded(.down) * 60), x: Double($0) * 350, y: 0.0) }
        #expect(abs(record(p).distance - 599 * 350) < 500)
    }

    @Test func untimedRouteKeepsItsLength() {
        let r = record((0..<50).map { (nil, Double($0) * 800, 0) })
        #expect(abs(r.distance - 49 * 800) < 200)
        #expect(r.days == [:])
    }

    @Test func impossibleDayIsNotCounted() {
        // Eski sürümün okuduğu kayıt: gün gün yolu yok.
        let old = ArchiveRecord(id: "a", name: "a", start: base, end: base + 80_000, distance: 33_000_000, lines: [], districts: [])
        #expect(old.suspect)
        let good = ArchiveRecord(id: "b", name: "b", start: base + 86_400, end: base + 90_000, distance: 40_000, lines: [], districts: [])
        #expect(!good.suspect)
        let s = Passport(days: [DaySummary](), records: [old, good], timeZone: utc)
        #expect(s.ground == 40_000)
        #expect(s.best?.day == "2020-06-02")
        #expect(!record(drive(20)).suspect)
    }

    @Test func overlappingCopiesCountOnce() {
        func r(_ id: String, _ a: Double, _ b: Double, _ m: Double) -> ArchiveRecord { ArchiveRecord(id: id, name: id, start: base + a, end: base + b, distance: m, lines: [], districts: []) }
        let s = Passport(days: [DaySummary](), records: [r("saat", 0, 3600, 10_000), r("telefon", 60, 3700, 10_300), r("aksam", 40_000, 43_000, 5000)], timeZone: utc)
        #expect(s.ground == 15_300)
    }
}
