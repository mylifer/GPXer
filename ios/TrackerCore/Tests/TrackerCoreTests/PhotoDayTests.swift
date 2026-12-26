import Foundation
import Testing
@testable import TrackerCore

@Suite struct PhotoDayTests {
    private let utc = TimeZone(identifier: "UTC")!
    private func t(_ s: String) -> Double { ISO8601DateFormatter().date(from: s)!.timeIntervalSince1970 }
    private func square(_ name: String, _ w: Double, _ s: Double) -> String {
        "{\"type\":\"Feature\",\"properties\":\(name),\"geometry\":{\"type\":\"MultiPolygon\",\"coordinates\":[[[[\(w),\(s)],[\(w + 1),\(s)],[\(w + 1),\(s + 1)],[\(w),\(s + 1)],[\(w),\(s)]]]]}}"
    }

    @Test func daysAndStops() throws {
        let d = try Districts(geojson: Data("{\"features\":[\(square("{\"name\":\"Deneme\",\"il\":\"Örnek\"}", 30, 40))]}".utf8))
        let c = try Districts(geojson: Data("{\"features\":[\(square("{\"cc\":\"TR\"}", 30, 40)),\(square("{\"cc\":\"GR\"}", 23, 37))]}".utf8))
        let p = [PhotoPoint(t: t("2015-07-02T09:00:00Z"), lat: 37.5, lon: 23.5), PhotoPoint(t: t("2015-07-01T10:30:00Z"), lat: 40.501, lon: 30.5),
                 PhotoPoint(t: t("2015-07-01T10:00:00Z"), lat: 40.5, lon: 30.5), PhotoPoint(t: t("2015-07-01T15:00:00Z"), lat: 40.6, lon: 30.5),
                 PhotoPoint(t: t("2015-07-03T10:00:00Z"), lat: 0, lon: 0)]
        let r = PhotoDay.build(p, districts: d, countries: c, timeZone: utc)
        #expect(r.map(\.day) == ["2015-07-02", "2015-07-01"])
        #expect(r[0].countries == ["GR"] && r[0].districts.isEmpty)
        #expect(r[1].stops.map(\.count) == [2, 1] && r[1].count == 3 && r[1].districts == ["Deneme, Örnek"] && r[1].countries.isEmpty)
    }

    @Test func sentPhotoIsDropped() {
        // Gönderilen fotoğraf aynı dakikada bin km ötede.
        var p = (0..<4).map { PhotoPoint(t: t("2015-07-01T10:00:00Z") + Double($0) * 600, lat: 40.5, lon: 30.5) }
        p.append(PhotoPoint(t: t("2015-07-01T10:12:00Z"), lat: 48.0, lon: 11.0))
        let r = PhotoDay.build(p, districts: nil, countries: nil, timeZone: utc)
        #expect(r[0].count == 4 && r[0].stops.allSatisfy { $0.lat == 40.5 })
        // Uçakla gidilebilen yer kalır.
        p[4].t = t("2015-07-01T16:00:00Z")
        #expect(PhotoDay.build(p, districts: nil, countries: nil, timeZone: utc)[0].stops.count == 2)
    }

    @Test func onlyGapsAndUses() {
        let days = PhotoDay.build((1...4).map { PhotoPoint(t: t("2015-07-0\($0)T10:00:00Z"), lat: 40.5, lon: 30.5) }, districts: nil, countries: nil, timeZone: utc)
        let one = ArchiveRecord(id: "a", name: "a", start: t("2015-07-02T08:00:00Z"), end: t("2015-07-02T09:00:00Z"), distance: 1, lines: [], districts: [], days: nil)
        let long = ArchiveRecord(id: "b", name: "b", start: t("2015-07-03T08:00:00Z"), end: t("2015-07-05T09:00:00Z"), distance: 1, lines: [], districts: [], days: ["2015-07-03": 1, "2015-07-05": 1])
        let byDay = ["2015-07-02": [one], "2015-07-03": [long], "2015-07-04": [long], "2015-07-05": [long]]
        let g = PhotoDay.gaps(days, phone: [], byDay: byDay)
        #expect(g.map(\.day) == ["2015-07-04", "2015-07-01"])
        #expect(PhotoDay.gaps(days, phone: ["2015-07-01"], byDay: byDay).map(\.day) == ["2015-07-04"])
        let v = SpotVisit.list(Spot(lat: 40.5, lon: 30.5), days: [], lines: [:], records: [], photos: g, timeZone: utc)
        #expect(v.count == 2 && v.allSatisfy { $0.origin == .photo })
        var named = g
        named[1].stops[0].district = "Deneme, Örnek"
        #expect(First.districts(days: [], records: [one], photos: named, timeZone: utc) == [First(name: "Deneme, Örnek", day: "2015-07-01", origin: .photo)])
    }
}
