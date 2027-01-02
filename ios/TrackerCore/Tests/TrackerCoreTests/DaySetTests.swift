import Foundation
import Testing
@testable import TrackerCore

/// Hafta, ay ve tek tek seçilen günler. Veriler uydurmadır.
struct DaySetTests {
    private let utc = TimeZone(identifier: "UTC")!
    /// Haftası pazartesi başlayan takvim.
    private var cal: Calendar {
        var c = Calendar(identifier: .gregorian)
        c.timeZone = utc
        c.firstWeekday = 2
        return c
    }

    @Test func weeks() throws {
        // 2027'nin ilk günü cumadır: haftası önceki yılda başlar.
        let w = try #require(DaySet.week(of: "2027-01-01", cal))
        #expect(w == .week("2026-12-28"))
        #expect(w.names(cal) == ["2026-12-28", "2026-12-29", "2026-12-30", "2026-12-31", "2027-01-01", "2027-01-02", "2027-01-03"])
        #expect(w.range(cal)?.to == "2027-01-04")
        #expect(w.moved(1, cal) == .week("2027-01-04"))
        #expect(w.moved(-1, cal) == .week("2026-12-21"))
        var sunday = cal
        sunday.firstWeekday = 1
        #expect(DaySet.week(of: "2027-01-01", sunday) == .week("2026-12-27"))
        #expect(DaySet.week(of: "bozuk", cal) == nil)
    }

    @Test func months() {
        let m = DaySet.month(of: "2024-02-10")
        #expect(m == .month("2024-02"))
        #expect(m.names(cal).count == 29)
        #expect(m.moved(-2, cal) == .month("2023-12"))
        #expect(m.range(cal)?.from == "2024-02-01")
        #expect(m.range(cal)?.to == "2024-03-01")
    }

    /// Saatin değiştiği hafta ve ayda gün atlanmaz, iki kez sayılmaz.
    @Test func clockChange() throws {
        var c = cal
        c.timeZone = try #require(TimeZone(identifier: "Europe/Berlin"))
        #expect(DaySet.month("2024-03").names(c).count == 31)
        #expect(DaySet.month("2024-10").names(c).count == 31)
        #expect(Set(DaySet.week("2024-10-21").names(c)).count == 7)
        #expect(DaySet.week("2024-03-25").moved(1, c) == .week("2024-04-01"))
    }

    @Test func picked() throws {
        #expect(DaySet(picked: [String]()) == nil)
        let d = try #require(DaySet(picked: ["2026-05-09", "2026-05-03", "2026-05-09"]))
        #expect(d == .days(["2026-05-03", "2026-05-09"]))
        #expect(d.range(cal)?.from == "2026-05-03")
        #expect(d.range(cal)?.to == "2026-05-10")
        #expect(d.moved(1, cal) == nil)
        #expect(DaySet.filled(["2026-05-03", "2026-05-06"], cal) == ["2026-05-03", "2026-05-04", "2026-05-05", "2026-05-06"])
        // Arada gün yoksa ya da aralık çok uzunsa doldurulmaz.
        #expect(DaySet.filled(["2026-05-03", "2026-05-04"], cal) == nil)
        #expect(DaySet.filled(["2020-05-03", "2026-05-04"], cal) == nil)
        #expect(DaySet.filled([], cal) == nil)
        #expect(DaySet.filled(["2026-01-01", "2026-12-31"], cal)?.count == 365)
    }

    @Test func names() {
        let tr = Locale(identifier: "tr_TR"), today = Date(timeIntervalSince1970: t("2027-01-02T12:00:00Z"))
        func w(_ d: DaySet) -> DaySet.Words { d.words(cal, locale: tr, today: today) }
        #expect(w(.week("2026-12-28")) == .init(title: "Bu Hafta", detail: "28 Ara – 3 Oca", full: "28 Ara – 3 Oca 2027"))
        #expect(w(.week("2026-12-21")) == .init(title: "Geçen Hafta", detail: "21 – 27 Aralık", full: "21 – 27 Aralık 2026"))
        #expect(w(.week("2026-12-14")) == .init(title: "14 – 20 Aralık", detail: "2026", full: "14 – 20 Aralık 2026"))
        #expect(w(.month("2026-12")) == .init(title: "Aralık", detail: "2026", full: "Aralık 2026"))
        #expect(w(.days(["2026-12-05"])) == .init(title: "5 Aralık", detail: "2026", full: "5 Aralık 2026"))
        #expect(w(.days(["2026-12-05", "2026-12-06"])) == .init(title: "5 – 6 Aralık", detail: "2 gün · 2026", full: "5 – 6 Aralık 2026"))
        #expect(w(.days(["2026-12-03", "2026-12-05", "2026-12-19"])) == .init(title: "3 Gün", detail: "3, 5, 19 Aralık 2026", full: "3, 5, 19 Aralık 2026"))
        #expect(w(.days(["2026-05-03", "2026-08-09"])) == .init(title: "2 Gün", detail: "3 May – 9 Ağu 2026 arasında", full: "3 May – 9 Ağu 2026 arasında"))
    }

    private func t(_ s: String) -> Double { (try? Date(s, strategy: .iso8601))?.timeIntervalSince1970 ?? 0 }
    private func record(_ id: String, _ at: String, _ days: [String: Double]) -> ArchiveRecord {
        var r = ArchiveRecord(id: id, name: id, start: t(at), end: t(at) + 3600, distance: days.values.reduce(0, +), lines: [[40, 30, 40.1, 30]], districts: [])
        r.days = days.count > 1 ? days : nil
        return r
    }

    /// Seçilmeyen gün ne toplama ne haritaya girer.
    @Test func onlyChosenDays() {
        let records = [record("a", "2026-05-03T08:00:00Z", ["2026-05-03": 1000]), record("b", "2026-05-04T08:00:00Z", ["2026-05-04": 2000]),
                       record("uzun", "2026-05-08T08:00:00Z", ["2026-05-08": 5000, "2026-05-09": 6000, "2026-05-10": 7000])]
        let p = Passport(days: [DaySummary](), records: records, from: "2026-05-03", to: "2026-05-10", only: ["2026-05-03", "2026-05-09"], timeZone: utc)
        #expect(p.daily == ["2026-05-03": 1000, "2026-05-09": 6000])
        let s = Passport.sources(days: [DaySummary](), records: records, from: "2026-05-03", to: "2026-05-10", only: ["2026-05-03", "2026-05-09"], timeZone: utc)
        // Üç günlük kaydın yalnızca seçilen günü dosyasından okunur; ötekinin sade çizgisi yeter.
        #expect(Passport.picks(s, records) == [.init(id: "a", days: []), .init(id: "uzun", days: ["2026-05-09"])])
        let all = Passport.sources(days: [DaySummary](), records: records, from: "2026-05-01", to: "2026-06-01", timeZone: utc)
        #expect(Passport.picks(all, records) == [.init(id: "a", days: []), .init(id: "b", days: []), .init(id: "uzun", days: [])])
        // Ay, kaydın ortasında bitiyor.
        let cut = Passport.sources(days: [DaySummary](), records: records, from: "2026-05-05", to: "2026-05-10", timeZone: utc)
        #expect(Passport.picks(cut, records) == [.init(id: "uzun", days: ["2026-05-08", "2026-05-09"])])
        #expect(Passport.picks([:], records).isEmpty)
    }

    /// Dosyadan seçilen günler: arada kalan günün noktası yoktur, günler birbirine bağlanmaz.
    @Test func readingChosenDays() throws {
        var text = "<gpx><trk><trkseg>"
        for day in 1...3 {
            for k in 0..<60 {
                let la = 40 + Double(day) * 0.02 + Double(k) * 0.0001
                text += "<trkpt lat=\"\(la)\" lon=\"30\"><time>2026-05-0\(day)T10:\(k < 10 ? "0" : "")\(k):00Z</time></trkpt>"
            }
        }
        text += "</trkseg></trk></gpx>"
        let g = try #require(GPXReader(data: Data(text.utf8)))
        let p = try #require(g.part(["2026-05-01", "2026-05-03"], timeZone: utc))
        #expect(Set(p.detail.days.keys) == ["2026-05-01", "2026-05-03"])
        #expect(p.lines.count == 2)
        #expect(p.lines.allSatisfy { l in stride(from: 0, to: l.count, by: 2).allSatisfy { l[$0] < 40.03 || l[$0] > 40.05 } })
        #expect(g.part(["2026-05-02"], timeZone: utc) == g.day("2026-05-02", timeZone: utc))
        #expect(g.part([], timeZone: utc) == nil)
        #expect(g.part(["2026-06-01"], timeZone: utc) == nil)
    }
}
