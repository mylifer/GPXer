import Foundation
import Testing
@testable import TrackerCore

/// Sağlık'taki rotaların dosyası ve geçmişe katılması. Rotalar uydurmadır.
struct HealthRouteTests {
    private func walk(_ n: Int, acc: Double = 5) -> [HealthRoute.Point] { (0..<n).map { .init(t: 1_600_000_000 + Double($0), lat: 40 + Double($0) * 0.0000126, lon: 30, ele: 100, acc: acc) } }

    @Test func file() throws {
        let name = HealthRoute.file(day: "2020-09-13", id: "AB12-CD34-EF56-7890")
        #expect(name == "GPXer-2020-09-13-ab12cd34ef56.gpx")
        #expect(ArchiveRecord.phoneDay(HealthRoute.folder + name) == "2020-09-13")
        #expect(HealthRoute.isHealth(HealthRoute.folder + name) && !HealthRoute.isHealth("GPXer-telefon/" + name))
        // Saniyede bir, 1,4 m/sn: 1000 ölçümden 6 metrede biri yazılır.
        let text = try #require(HealthRoute.gpx(walk(1000), name: "Koşu & yürüyüş"))
        let g = try #require(GPXReader(data: Data(text.utf8)))
        #expect(g.name == "Koşu & yürüyüş")
        #expect((180...210).contains(g.segments[0].count))
        let r = g.record(id: HealthRoute.folder + name, districts: nil)
        #expect(abs(r.distance - 1400) < 30)
        #expect(r.start == 1_600_000_000)
        // Kaba ya da birkaç ölçümlük rota çizilmez.
        #expect(HealthRoute.gpx(walk(1000, acc: 80), name: "") == nil)
        #expect(HealthRoute.gpx(walk(10), name: "") == nil)
        #expect(HealthRoute.gpx([], name: "") == nil)
    }

    @Test func standingStill() throws {
        // Dururken 15 saniyede bir nokta: süre kaybolmaz, dosya şişmez.
        let p = (0..<600).map { HealthRoute.Point(t: Double($0), lat: 40, lon: 30, ele: 0, acc: 5) }
        let text = try #require(HealthRoute.gpx(p, name: "x"))
        let g = try #require(GPXReader(data: Data(text.utf8)))
        #expect(g.segments[0].count == 40)
    }

    @Test func noDoubles() {
        func r(_ id: String, _ from: Double, _ to: Double) -> ArchiveRecord { ArchiveRecord(id: id, name: id, start: from, end: to, distance: 1000, lines: [[40, 30, 40.01, 30]], districts: []) }
        func h(_ day: String, _ n: String, _ from: Double, _ to: Double) -> ArchiveRecord { r(HealthRoute.folder + "GPXer-\(day)-\(n).gpx", from, to) }
        let d = 86_400.0
        let routes = [
            h("2026-12-25", "a", 0, 3600),
            h("2020-01-01", "b", 10 * d, 10 * d + 3600),
            h("2020-01-01", "c", 10 * d + 7200, 10 * d + 9000),
            h("2020-01-02", "e", 11 * d, 11 * d + 3600),
            h("2020-01-02", "f", 11 * d + 60, 11 * d + 3500),
            h("2020-02-01", "g", 41 * d, 41 * d + 3600),
        ]
        let others = [r("bisiklet.gpx", 10 * d - 600, 10 * d + 3000), r("yaz.gpx", 30 * d, 90 * d), r("tarihsiz.gpx", 0, 0)]
        // a: telefon o gün zaten kaydetmiş. b: bilgisayarda aynı saatlerin kaydı var. f: e'nin kopyası.
        // c: aynı günün başka yürüyüşü. g: aylar süren dosya onu saymaz.
        let out = HealthRoute.fresh(routes, own: ["2026-12-25"], others: others).map { String($0.id.suffix(5).prefix(1)) }
        #expect(out == ["c", "e", "g"])
    }

    @Test func countedWithoutComputer() {
        func r(_ id: String) -> ArchiveRecord { ArchiveRecord(id: id, name: id, start: 1_600_000_000, end: 1_600_003_600, distance: 5000, lines: [[40, 30, 40.01, 30]], districts: ["Konak, İzmir"]) }
        let all = [r("gezi.gpx"), r(HealthRoute.folder + "GPXer-2020-09-13-a.gpx"), r("GPXer-telefon/GPXer-2020-09-14.gpx")]
        #expect(HealthRoute.counted(all, computer: true).count == 3)
        #expect(HealthRoute.counted(all, computer: false).map(\.id) == [HealthRoute.folder + "GPXer-2020-09-13-a.gpx"])
        // "Buraya en son ne zaman gelmiştin" bildirimi Sağlık'takini de bilir, telefonun gününü saymaz.
        #expect(ArchiveRecord.last(in: "Konak, İzmir", [all[1]]) == 1_600_000_000)
        #expect(ArchiveRecord.last(in: "Konak, İzmir", [all[2]]) == nil)
    }
}
