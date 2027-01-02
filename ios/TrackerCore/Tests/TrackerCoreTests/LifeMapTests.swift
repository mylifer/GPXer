import Foundation
import Testing
@testable import TrackerCore

/// Keşif haritası, uçuşlar ve şehirler (uydurma yerler).
@Suite struct LifeMapTests {
    private let utc = TimeZone(identifier: "UTC")!
    private func t(_ s: String) -> Double { ISO8601DateFormatter().date(from: s)!.timeIntervalSince1970 }
    private func square(_ name: String, _ il: String, _ w: Double, _ s: Double) -> String {
        "{\"properties\":{\"name\":\"\(name)\",\"il\":\"\(il)\"},\"geometry\":{\"coordinates\":[[[[\(w),\(s)],[\(w + 0.1),\(s)],[\(w + 0.1),\(s + 0.1)],[\(w),\(s + 0.1)],[\(w),\(s)]]]]}}"
    }
    private func districts() throws -> Districts {
        try Districts(geojson: Data("{\"features\":[\(square("A", "X", 30, 40)),\(square("B", "X", 30.1, 40)),\(square("C", "Y", 35, 38))]}".utf8))
    }
    private func record(_ id: String, _ a: String, _ b: String, _ lines: [[Double]] = [], _ d: [String] = [], air: Double? = nil) -> ArchiveRecord {
        ArchiveRecord(id: id, name: id, start: t(a), end: t(b), distance: 1000, lines: lines, districts: d, days: nil, air: air)
    }
    private func day(_ d: String, _ districts: [String]) -> DaySummary {
        var s = DaySummary(day: d, items: [], track: [], districts: nil)
        s.districts = districts
        return s
    }

    // MARK: Keşif

    @Test func exploredShares() throws {
        let d = try districts()
        // A'yı batıdan doğuya bir kez geçen yol.
        let e = Explored(lines: [[40.05, 30.0005, 40.05, 30.0995]]), s = e.shares(d)
        #expect(s.map(\.name) == ["A, X"])
        // 0,1° boylam 18-19 kare, 0,1° enlem 23-24 kare.
        #expect((17...20).contains(s[0].seen) && (400...460).contains(s[0].total))
        #expect(abs(s[0].area / Double(s[0].seen) - 0.219) < 0.01)
        // 0,1° × 0,1°: 11,1 km × 8,5 km.
        #expect(abs(s[0].whole - 94.8) < 4)
        let p = Explored.provinces(s, d)
        #expect(p.map(\.name) == ["X"] && p[0].seen == s[0].seen && abs(p[0].total - 2 * s[0].total) <= 2)
        // Uçuş yalnızca iki ucunu açar, fotoğraf bir kareyi.
        #expect(Explored(lines: [[40, 30, 41, 35]]).count == 2 && Explored(lines: [], points: [(lat: 40, lon: 30)]).count == 1)
    }

    @Test func exploredCells() {
        let e = Explored(lines: [[40.05, 30.0005, 40.05, 30.0995]]), a = TrackIndex.project(lat: 40.05, lon: 30.05)
        func look(_ size: Double, _ least: Double) -> (side: Double, at: [(x: Double, y: Double)]) { e.cells(x: Double(a.x) - size / 2, y: Double(a.y) - size / 2, width: size, height: size, least: least) }
        #expect(look(8192, 1).side == 4096 && (3...6).contains(look(8192, 1).at.count))
        // Uzaktan büyük kareler: yol yine görünür, iş artmaz.
        let far = look(268_000_000, 3_000_000)
        #expect(far.side == 4_194_304 && far.at.count == 1)
        #expect(e.cells(x: 0, y: 0, width: 4096, height: 4096, least: 1).at.isEmpty)
    }

    @Test func exploringIsQuick() throws {
        // 2.500 kayıt, 1,5 milyon nokta; 973 ilçe kadar bölge.
        let boxes = (0..<973).map { i in square("i\(i)", "p\(i % 81)", 27 + Double(i % 40) * 0.1, 38 + Double(i / 40) * 0.1) }
        let d = try Districts(geojson: Data("{\"features\":[\(boxes.joined(separator: ","))]}".utf8))
        var lines: [[Double]] = []
        for i in 0..<2500 {
            var l: [Double] = []
            for k in 0..<600 { l.append(38 + Double(i % 50) * 0.04 + Double(k) * 0.0005); l.append(27 + Double(i / 50) * 0.05 + Double(k) * 0.002) }
            lines.append(l)
        }
        let t0 = Date(), e = Explored(lines: lines), t1 = Date(), s = e.shares(d), t2 = Date()
        print("keşif: \(e.count) kare, \(t1.timeIntervalSince(t0)) sn; paylar \(t2.timeIntervalSince(t1)) sn")
        let p = TrackIndex.project(lat: 39, lon: 28), t3 = Date()
        var n = 0
        for _ in 0..<20 { n = e.cells(x: Double(p.x), y: Double(p.y), width: 1_048_576, height: 1_048_576, least: 8192).at.count }
        print("harita karesi: \(n) yer, \(Date().timeIntervalSince(t3) / 20) sn")
        #expect(!s.isEmpty && e.count > 10_000)
    }

    // MARK: Uçuşlar

    private var airports: Airports { Airports(tsv: "AAA\tBir\tTR\t40.0\t30.0\nBBB\tİki\tTR\t38.0\t35.0\nCCC\tÜç\tTR\t37.0\t28.0") }

    @Test func flightsFromRecords() {
        let road = [39.9, 30.0, 39.95, 30.0, 40.0, 30.0], after = [38.0, 35.0, 38.05, 35.0, 38.1, 35.0]
        // Uçuş dosyada: uzun, seyrek noktalı parça.
        let air = [40.0, 30.0, 39.5, 31.2, 39.0, 32.5, 38.0, 35.0]
        let a = record("a", "2020-05-01T08:00:00Z", "2020-05-01T14:00:00Z", [road, air, after], air: 480_000)
        // Uçakta kayıt kesilmiş: iki dosya arasındaki boşluk.
        let b = record("b", "2021-05-01T08:00:00Z", "2021-05-01T09:00:00Z", [road]), c = record("c", "2021-05-01T11:30:00Z", "2021-05-01T12:00:00Z", [after])
        // Üç gün sonra başka yerde açılmış kayıt uçuş değildir.
        let e = record("e", "2021-05-04T11:30:00Z", "2021-05-04T12:00:00Z", [[37.0, 28.0, 37.01, 28.0]])
        let f = Flight.list(days: [], lines: [:], records: [a, b, c, e], airports: airports, timeZone: utc)
        #expect(f.map(\.day) == ["2021-05-01", "2020-05-01"])
        #expect(f.allSatisfy { $0.from.airport?.iata == "AAA" && $0.to.airport?.iata == "BBB" && abs($0.meters - 485_000) < 10_000 })
        #expect(f[0].seconds == 9000 && Array(a.ground) == [road, after] && Array(b.ground) == [road])
    }

    @Test func flightOnceFromPhoneAndFile() {
        var d = day("2020-05-01", [])
        d.trips = [.init(mode: .flight, from: t("2020-05-01T09:00:00Z"), to: t("2020-05-01T10:30:00Z"), meters: 485_000, ends: [40.01, 30, 38.01, 35])]
        let a = record("a", "2020-05-01T08:00:00Z", "2020-05-01T14:00:00Z", [[40.0, 30.0, 39.5, 31.2, 39.0, 32.5, 38.0, 35.0]], air: 480_000)
        let f = Flight.list(days: [d], lines: [:], records: [a], airports: airports, timeZone: utc)
        #expect(f.count == 1 && f[0].origin == .phone && f[0].seconds == 5400)
    }

    @Test func longFileKnowsDays() throws {
        // Birinci gün A'da yürüyüş, üçüncü gün C'de; arada uçuşluk boşluk yok.
        func points(_ la: Double, _ lo: Double, _ from: String) -> String {
            let f = ISO8601DateFormatter(), s = t(from)
            var out = ""
            for i in 0..<200 {
                let when = f.string(from: Date(timeIntervalSince1970: s + Double(i) * 5)), x = la + Double(i) * 0.0001
                out += "<trkpt lat=\"\(x)\" lon=\"\(lo)\"><time>\(when)</time></trkpt>"
            }
            return "<trkseg>\(out)</trkseg>"
        }
        let g = GPXReader(data: Data("<gpx><trk>\(points(40.05, 30.05, "2020-05-01T08:00:00Z"))\(points(38.05, 35.05, "2020-05-03T08:00:00Z"))</trk></gpx>".utf8))!
        let r = g.days(districts: try districts(), airports: airports, timeZone: utc)
        #expect(r.districts == ["2020-05-01": ["A, X"], "2020-05-03": ["C, Y"]] && r.hops.isEmpty)
    }

    // MARK: Şehirler

    @Test func cityVisits() {
        let days = [day("2026-01-01", ["A, X"]), day("2026-01-02", ["A, X", "B, X"]), day("2026-01-03", ["C, Y"]), day("2026-01-04", ["A, X"]), day("2026-03-01", ["A, X"])]
        let long = record("uzun", "2019-05-01T08:00:00Z", "2019-06-01T08:00:00Z", [], ["A, X", "C, Y"]), one = record("tek", "2026-01-02T08:00:00Z", "2026-01-02T09:00:00Z", [], ["A, X"])
        let c = City.all(days: days, records: [long, one], timeZone: utc), x = c.first { $0.name == "X" }!
        #expect(c.map(\.name) == ["X", "Y"])
        // Ocak'ta iki gidiş (arada Y'de), Mart'ta bir, 2019'da günü bilinmeyen bir.
        #expect(x.visits.map(\.from) == ["2026-03-01", "2026-01-04", "2026-01-01", "2019-05-01"] && x.visits[2].to == "2026-01-02")
        #expect(x.districts == ["A, X", "B, X"] && x.first?.until == "2019-06-01" && x.last?.day == "2026-03-01" && x.days == 5)
        #expect(x.visits[2].days.map(\.day) == ["2026-01-02", "2026-01-01"] && x.visits[2].days.allSatisfy { $0.origin == .phone })
        // Dosya okununca günler kesinleşir.
        let read = ["uzun": RecordDays(districts: ["2019-05-02": ["A, X"], "2019-05-03": ["A, X"], "2019-05-20": ["C, Y"]], hops: [])]
        let e = City.all(days: days, records: [long, one], long: read, timeZone: utc).first { $0.name == "X" }!
        #expect(e.first?.day == "2019-05-02" && e.first?.until == nil && e.visits.last?.days.count == 2)
        #expect(First.districts(days: [], records: [long], long: read, timeZone: utc).map(\.day) == ["2019-05-20", "2019-05-02"])
    }
}
