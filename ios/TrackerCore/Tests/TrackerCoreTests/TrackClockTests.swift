import Foundation
import Testing
@testable import TrackerCore

/// Saat Kaydırıcısı ve Kayıt Karnesi. Yerler uydurmadır.
struct TrackClockTests {
    private func p(_ t: Double, _ lat: Double, _ lon: Double) -> TrackPoint { TrackPoint(t: t, lat: lat, lon: lon, ele: nil, acc: 5, motion: .automotive, role: .move) }

    @Test func betweenPoints() throws {
        let c = TrackClock([Segment(gap: nil, points: [p(100, 40, 30), p(200, 40.01, 30), p(300, 40.01, 30.02)])])
        let a = try #require(c.place(at: 150)), b = try #require(c.place(at: 250))
        #expect(abs(a.lat - 40.005) < 1e-9 && a.lon == 30)
        #expect(b.lat == 40.01 && abs(b.lon - 30.01) < 1e-9)
        // Uçlar dahil, dışı değil.
        #expect(c.place(at: 100)?.lat == 40)
        #expect(c.place(at: 300)?.lon == 30.02)
        #expect(c.place(at: 99) == nil)
        #expect(c.place(at: 301) == nil)
        #expect(TrackClock([]).place(at: 0) == nil)
    }

    @Test func gaps() throws {
        func c(_ g: GapReason, _ lat: Double) -> TrackClock { TrackClock([Segment(gap: nil, points: [p(0, 40, 30), p(10, 40, 30)]), Segment(gap: g, points: [p(110, lat, 30), p(120, lat, 30)])]) }
        // Yolu bilinmeyen kopukluk: nokta gösterilmez.
        #expect(c(.signal, 40.05).place(at: 60) == nil)
        #expect(c(.app, 40.05).place(at: 60) == nil)
        #expect(c(.signal, 40.05).place(at: 115)?.lat == 40.05)
        // Aynı yerde geçen kopukluk duruştur.
        #expect(abs((c(.app, 40.001).place(at: 60)?.lat ?? 0) - 40.0005) < 1e-9)
        // Uçuş haritada eğri çizilir, nokta da onun üstündedir.
        let f = try #require(TrackClock([Segment(gap: nil, points: [p(0, 40, 0)]), Segment(gap: .flight, points: [p(100, 40, 60)])]).place(at: 50))
        #expect(abs(f.lon - 30) < 1e-6)
        #expect(f.lat > 43 && f.lat < 45)
    }

    private func audit(_ fixes: Int, _ median: Double, _ issues: [TrackAudit.Issue] = []) -> TrackAudit {
        var a = TrackAudit(events: [], track: [])
        a.fixes = fixes; a.median = median; a.p95 = 2 * median; a.issues = issues
        return a
    }

    @Test func report() {
        let off = TrackAudit.Issue(kind: .off, from: 3600, to: 3620, meters: 40), guess = TrackAudit.Issue(kind: .guessed, from: 7200, to: 7260, meters: 900)
        let r = AuditReport(["2027-01-01": audit(500, 1), "2027-01-02": audit(0, 0), "2027-01-03": audit(900, 3, [off]), "2027-01-04": audit(300, 2, [guess])])
        // Evde geçen gün sayılmaz; uydusuz tahmin hata değildir.
        #expect(r.days.map(\.day) == ["2027-01-04", "2027-01-03", "2027-01-01"])
        #expect(r.clean == 2)
        #expect(r.faulty.map(\.day) == ["2027-01-03"])
        #expect(r.median == 2)
        let s = r.summary(title: "1.0", notes: ["bellek 100 MB"], timeZone: TimeZone(identifier: "UTC")!)
        #expect(s.components(separatedBy: "\n") == [
            "GPXer karnesi · 1.0", "3 gün · 2 düzgün", "bellek 100 MB",
            "2027-01-04 · ölçüm 300 · ortanca 2.0 m · %95 4.0 m", "02.00.00 tahmin 60 sn 900 m",
            "2027-01-03 · ölçüm 900 · ortanca 3.0 m · %95 6.0 m", "01.00.00 kayma 20 sn 40 m",
            "2027-01-01 · ölçüm 500 · ortanca 1.0 m · %95 2.0 m"])
        #expect(AuditReport(Dictionary(uniqueKeysWithValues: (1...9).map { ("2027-01-0\($0)", audit(10, 1)) }), last: 5).days.map(\.day).last == "2027-01-05")
        // Çok bozuk bir gün bütün metni doldurmaz.
        let many = AuditReport(["2027-01-01": audit(10, 1, Array(repeating: off, count: 30))]).summary(title: "")
        #expect(many.hasSuffix("… 10 yer daha"))
        #expect(AuditReport([:]).median == nil)
    }
}
