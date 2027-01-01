import Foundation
import Testing
@testable import TrackerCore

/// Uzun zamandır gidilmeyen yerler ve "en son ne zaman gittim". Kayıtlar uydurmadır.
struct LastVisitTests {
    static let utc = TimeZone(identifier: "UTC")!

    private func record(_ id: String, _ from: String, hours: Double, _ districts: [String]) throws -> ArchiveRecord {
        let t = try #require(ISO8601DateFormatter().date(from: from + "T08:00:00Z")).timeIntervalSince1970
        return ArchiveRecord(id: id, name: id, start: t, end: t + hours * 3600, distance: 20_000, lines: [[40, 30, 40.1, 30.1]], districts: districts)
    }

    @Test func counts() throws {
        let records = [
            try record("a", "2019-05-01", hours: 2, ["Çankaya, Ankara"]),
            try record("b", "2019-05-02", hours: 2, ["Çankaya, Ankara", "Mamak, Ankara"]),
            try record("c", "2021-07-10", hours: 3, ["Mamak, Ankara"]),
            // Aynı gün iki kayıt tek gündür.
            try record("d", "2021-07-10", hours: 1, ["Mamak, Ankara"]),
            // Günü bilinmeyen uzun kayıt.
            try record("e", "2022-01-01", hours: 24 * 9, ["Konak, İzmir"]),
            // Dosyası okunmuş uzun kayıt: gün kesindir.
            try record("f", "2023-03-01", hours: 24 * 5, ["Çeşme, İzmir", "Konak, İzmir"]),
        ]
        let long = ["f": RecordDays(districts: ["2023-03-02": ["Çeşme, İzmir"]], hops: [])]
        let all = LastVisit.all(days: [], records: records, long: long, timeZone: Self.utc)
        #expect(all.provinces == [LastVisit(name: "İzmir", days: 2, day: "2023-03-02"), LastVisit(name: "Ankara", days: 3, day: "2021-07-10")])
        #expect(all.districts.first { $0.name == "Çankaya, Ankara" } == LastVisit(name: "Çankaya, Ankara", days: 2, day: "2019-05-02"))
        #expect(all.districts.first { $0.name == "Konak, İzmir" } == LastVisit(name: "Konak, İzmir", days: 1, day: "2022-01-01", until: "2022-01-10"))
    }

    @Test func longUnvisited() {
        func v(_ n: String, _ days: Int, _ day: String, until: String? = nil) -> LastVisit { LastVisit(name: n, days: days, day: day, until: until) }
        let all = [v("A", 9, "2026-12-01"), v("B", 3, "2021-02-01"), v("C", 2, "2018-01-01"), v("D", 8, "2021-01-05"), v("E", 4, "2019-01-01"), v("F", 5, "2025-12-01", until: "2026-02-01")]
        // Yeni gidilen, seyrek gidilen ve sonu yeni olan uzun kayıt sayılmaz.
        #expect(LastVisit.missed(all, before: "2026-01-01").map(\.name) == ["E", "D", "B"])
    }

    @Test func spokenNames() {
        let names = ["Ev", "Ankara", "İzmir", "Ağrı", "Bursa", "Çankaya, Ankara", "Ortaköy, Aksaray", "Aksaray", "Bursa Merkez, Bursa"]
        #expect(LastVisit.find("Ankara'ya", in: names).first == "Ankara")
        #expect(LastVisit.find("ankaraya", in: names).first == "Ankara")
        #expect(LastVisit.find("İzmir’e", in: names) == ["İzmir"])
        #expect(LastVisit.find("izmire", in: names) == ["İzmir"])
        #expect(LastVisit.find("Ağrı'ya", in: names) == ["Ağrı"])
        #expect(LastVisit.find("AKSARAY", in: names).first == "Aksaray")
        #expect(LastVisit.find("çankaya", in: names) == ["Çankaya, Ankara"])
        #expect(LastVisit.find("eve", in: names) == ["Ev"])
        #expect(LastVisit.find("Paris'e", in: names).isEmpty)
        #expect(LastVisit.find("", in: names).isEmpty)
    }
}
