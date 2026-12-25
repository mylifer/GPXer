import Foundation
import Testing
@testable import TrackerCore

@Suite struct PassportTests {
    private let utc = TimeZone(identifier: "UTC")!

    private func day(_ name: String, _ trips: [(TravelMode, Double)], _ districts: [String] = []) -> DaySummary {
        var d = DaySummary(day: name, items: [], track: [], districts: nil)
        d.trips = trips.map { .init(mode: $0.0, from: 0, to: 600, meters: $0.1) }
        d.districts = districts
        return d
    }

    private func record(_ id: String, _ iso: String?, _ meters: Double, _ districts: [String] = []) -> ArchiveRecord {
        let s = iso.flatMap { try? Date($0, strategy: .iso8601).timeIntervalSince1970 }
        return ArchiveRecord(id: id, name: id, start: s, end: s.map { $0 + 60 }, distance: meters, lines: [], districts: districts)
    }

    @Test func sameDayIsNotCountedTwice() {
        let p = Passport(days: [day("2026-05-01", [(.foot, 1000), (.vehicle, 9000)])],
                         records: [record("a", "2026-05-01T08:00:00Z", 4000), record("b", "2026-05-01T12:00:00Z", 5000)], timeZone: utc)
        #expect(p.ground == 10_000)
        #expect(p.days == 1)
        // Telefon günün ortasında kurulduysa arşivdeki tam gün geçerlidir.
        let q = Passport(days: [day("2026-05-01", [(.foot, 1000)])], records: [record("a", "2026-05-01T08:00:00Z", 4000), record("b", "2026-05-01T12:00:00Z", 5000)], timeZone: utc)
        #expect(q.ground == 9000)
    }

    @Test func flightIsSeparate() {
        let p = Passport(days: [day("2026-05-01", [(.foot, 1000), (.flight, 400_000)])], records: [ArchiveRecord](), timeZone: utc)
        #expect(p.ground == 1000)
        #expect(p.flight == 400_000)
        #expect(p.flights == 1)
        #expect(p.trips == 2)
        #expect(p.seconds == 1200)
    }

    @Test func periodBounds() {
        let days = [day("2025-12-31", [(.foot, 1)]), day("2026-01-01", [(.foot, 10)]), day("2026-12-31", [(.foot, 100)]), day("2027-01-01", [(.foot, 1000)])]
        let r = [record("a", "2025-06-01T08:00:00Z", 5), record("b", "2026-06-01T08:00:00Z", 50), record("c", nil, 7)]
        let y = Passport(days: days, records: r, from: "2026-01-01", to: "2027-01-01", timeZone: utc)
        #expect(y.ground == 160)
        #expect(y.days == 3)
        #expect(Passport(days: days, records: r, timeZone: utc).ground == 1173)
    }

    @Test func placesAndBestDay() {
        let p = Passport(days: [day("2026-05-01", [(.foot, 3000)], ["Kadıköy, İstanbul", "Şişli, İstanbul"]), day("2026-05-02", [(.foot, 3000)])],
                         records: [record("a", "2020-05-01T08:00:00Z", 2000, ["Çankaya, Ankara"])], timeZone: utc)
        #expect(p.districts.count == 3)
        #expect(p.provinces == ["İstanbul", "Ankara"])
        // Eşitlikte ilk gün: her açılışta aynı gün görünsün.
        #expect(p.best == .init(day: "2026-05-01", meters: 3000))
        #expect(Passport(days: [DaySummary](), records: [ArchiveRecord](), timeZone: utc).best == nil)
    }

    /// Dosyalar sırayla okunurken günün yolu azalmamalı.
    @Test func dayNeverShrinks() {
        let h = 3600.0
        func r(_ id: String, _ a: Double, _ b: Double, _ km: Double) -> ArchiveRecord {
            .init(id: id, name: id, start: a * h, end: b * h, distance: km * 1000, lines: [], districts: [], days: ["1970-01-01": km * 1000])
        }
        let all = [r("sabah", 6, 13, 500), r("aksam", 14, 21, 349), r("butun", 6, 21, 810)]
        for list in [all, [all[2], all[0], all[1]], [all[1], all[2], all[0]]] {
            var last = 0.0
            for n in 1...3 {
                let m = Passport(days: [DaySummary](), records: list.prefix(n), timeZone: utc).best!.meters
                #expect(m >= last)
                last = m
            }
            #expect(last == 849_000)
        }
        // Dokununca açılan kayıtlar da karttaki toplamı verir.
        #expect(Passport.sources(days: [DaySummary](), records: all, from: "1970-01-01", to: "1970-01-02", timeZone: utc)["1970-01-01"] == .records(["sabah", "aksam"]))
        // Bütünü daha uzunsa bütünü geçerlidir, parçalar eklenmez.
        #expect(Passport(days: [DaySummary](), records: [all[0], all[1], r("butun", 6, 21, 900)], timeZone: utc).best?.meters == 900_000)
        // Üst üste çok kayıt olan gün de anında biter.
        let many = (0..<60).map { r("k\($0)", Double($0) / 4, Double($0) / 4 + 2, 100 + Double($0 % 7)) }, t = Date()
        #expect(Passport(days: [DaySummary](), records: many, timeZone: utc).best!.meters > 500_000)
        #expect(Date().timeIntervalSince(t) < 1)
    }
}
