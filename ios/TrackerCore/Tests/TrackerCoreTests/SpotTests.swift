import Foundation
import Testing
@testable import TrackerCore

@Suite struct SpotTests {
    private let utc = TimeZone(identifier: "UTC")!
    private let k = 111_195.0 * cos(41 * Double.pi / 180)
    /// Uydurma yer: 41° enlemi boyunca doğuya `x` metre.
    private func lon(_ x: Double) -> Double { 29 + x / k }
    private func line(_ xs: Double..., y: Double = 0) -> [Double] { xs.flatMap { [41 + y / 111_195, lon($0)] } }
    private func t(_ s: String) -> Double { ISO8601DateFormatter().date(from: s)!.timeIntervalSince1970 }

    private func record(_ id: String, _ from: String, _ to: String, _ lines: [[Double]], _ districts: [String] = []) -> ArchiveRecord {
        ArchiveRecord(id: id, name: id, start: t(from), end: t(to), distance: 1000, lines: lines, districts: districts, days: nil)
    }

    /// Bütün şehri dolaşan izin yalnızca buradan geçen kısımları kalır.
    @Test func onlyThePassingPartIsDrawn() {
        let k = 111_195.0, c = k * cos(41 * Double.pi / 180), s = Spot(lat: 41, lon: 29, radius: 100)
        func path(_ p: [(Double, Double)]) -> [Double] { p.flatMap { [41 + $0.1 / k, 29 + $0.0 / c] } }
        func far(_ l: [Double]) -> Double { stride(from: 0, to: l.count, by: 2).map { hypot((l[$0 + 1] - 29) * c, (l[$0] - 41) * k) }.max()! }
        // İki kez geçer, arada 4 km uzağa gider.
        let line = path([(-3000, 0), (4000, 0), (4000, 4000), (0, 4000), (0, -3000)]), near = s.near(line)
        #expect(near.count == 2 && near.allSatisfy { abs(far($0) - 1100) < 2 && s.touches($0) })
        // Köşeler yerinde kalır; kısa iz olduğu gibi döner.
        let short = path([(-300, 0), (0, 40), (0, 500), (200, 500)]), same = s.near(short)
        #expect(same.count == 1 && same[0].count == short.count && zip(same[0], short).allSatisfy { abs($0 - $1) < 1e-9 })
        // Geçmeyen ve boş iz çizilmez.
        #expect(s.near(path([(200, -900), (200, 900)])).isEmpty && s.near([]).isEmpty && s.near([41, 29]).isEmpty)
        // Büyük çevrede payı da büyür.
        #expect(abs(far(Spot(lat: 41, lon: 29, radius: 2000).near(path([(-9000, 0), (-3000, 0), (3000, 0), (9000, 0)]))[0]) - 6000) < 2)
    }

    @Test func timesOfPassing() {
        let s = Spot(lat: 41, lon: lon(0), radius: 100)
        // Saniyede 10 m: ölçümler seyrek de olsa giriş ve çıkış anı bulunur.
        let go: [(t: Double, lat: Double, lon: Double)] = [(0, 41, lon(-1000)), (200, 41, lon(1000))]
        let a = s.times(go)
        #expect(a.count == 1 && abs(a[0].from - 90) < 0.5 && abs(a[0].to - 110) < 0.5)
        // Bir saat sonra dönüş ayrı geliştir; kenarda gidip gelmek değildir.
        let back: [(t: Double, lat: Double, lon: Double)] = go + [(3600, 41, lon(1000)), (3800, 41, lon(-1000))]
        #expect(s.times(back).count == 2 && s.times(back).last!.from > 3600)
        #expect(s.times([(0, 41, lon(0)), (60, 41, lon(150)), (120, 41, lon(0))]).count == 1)
        #expect(s.times([(0, 41, lon(500)), (60, 41, lon(900))]).isEmpty && s.times([(t: Double, lat: Double, lon: Double)]()).isEmpty)
        // Durup beklemek sürer; uçuşta altından geçilmez.
        #expect(s.times([(0, 41, lon(0)), (5000, 41, lon(0))]) == [SpotTime(from: 0, to: 5000)])
        let track = [Segment(gap: nil, points: go.map { TrackPoint(t: $0.t, lat: $0.lat, lon: $0.lon, ele: nil, acc: 5, motion: .automotive, role: .move, hr: nil) } )]
        #expect(s.times(track).count == 1 && s.times(track, air: [SpotTime(from: -1, to: 201)]).isEmpty)
        #expect(SpotTime.within([SpotTime(from: 50, to: 150)], from: 100, to: 200) == [SpotTime(from: 100, to: 150)])
    }

    /// Bilgisayardaki kaydın dosyasından: iki geçiş, saatsiz nokta sayılmaz.
    @Test func timesFromFile() {
        func p(_ x: Double, _ time: String?) -> String { "<trkpt lat=\"41\" lon=\"\(lon(x))\">" + (time.map { "<time>2020-06-01T\($0)Z</time>" } ?? "") + "</trkpt>" }
        let gpx = "<gpx><trk><trkseg>" + p(-1000, "08:00:00") + p(0, "08:02:00") + p(1000, "08:04:00") + p(1000, "09:00:00") + p(0, "09:02:00") + p(0, nil) + p(-1000, "09:04:00") + "</trkseg></trk></gpx>"
        let v = GPXReader(data: Data(gpx.utf8))!.times(at: Spot(lat: 41, lon: lon(0), radius: 100))
        #expect(v.count == 2)
        #expect(abs((v.first?.from ?? 0) - t("2020-06-01T08:01:48Z")) < 2 && abs((v.last?.to ?? 0) - t("2020-06-01T09:02:12Z")) < 2)
    }

    @Test func lineTouches() {
        let s = Spot(lat: 41, lon: lon(500), radius: 100)
        // Noktaları uzakta olsa da çizgi üstünden geçiyor.
        #expect(s.touches(line(0, 1000)))
        #expect(s.touches(line(0, 1000, y: 90)) && !s.touches(line(0, 1000, y: 130)))
        #expect(!s.touches(line(0, 380)) && s.touches(line(0, 420)))
        // Uçuşun altındaki yere gelinmedi.
        #expect(!s.touches(line(-20_000, 30_000)))
        #expect(!s.touches([]) && s.touches(line(480)))
    }

    @Test func visitsAreDaysOnce() {
        let s = Spot(lat: 41, lon: lon(0), radius: 100), here = [line(-300, 300)], far = [line(5000, 6000)]
        var d = DaySummary(day: "2026-05-02", items: [], track: [], districts: nil)
        d.stays = [.init(from: 0, to: 1800, lat: 41, lon: lon(20)), .init(from: 0, to: 9000, lat: 41, lon: lon(4000))]
        let r = [record("ayni-gun", "2026-05-02T08:00:00Z", "2026-05-02T09:00:00Z", here), record("eski", "2019-05-02T08:00:00Z", "2019-05-02T09:00:00Z", here),
                 record("uzak", "2018-05-02T08:00:00Z", "2018-05-02T09:00:00Z", far), record("gezi", "2020-06-01T08:00:00Z", "2020-06-20T09:00:00Z", here)]
        let v = SpotVisit.list(s, days: [d], lines: [:], records: r, timeZone: utc)
        #expect(v.map(\.day) == ["2026-05-02", "2020-06-01", "2019-05-02"])
        #expect(v[0].origin == .phone && v[0].seconds == 1800 && v[1].until == "2020-06-20" && v[2].origin == .record("eski"))
        // Gece yarısını geçen kısa yol tek gündür.
        let night = [record("gece", "2020-06-01T23:30:00Z", "2020-06-02T00:30:00Z", here)]
        #expect(SpotVisit.list(s, days: [], lines: [:], records: night, timeZone: utc) == [SpotVisit(day: "2020-06-01", origin: .record("gece"))])
        // Dosya okununca gezinin günleri tek tek gelir.
        let e = SpotVisit.list(s, days: [d], lines: [:], records: r, exact: ["gezi": ["2020-06-03", "2020-06-07"]], timeZone: utc)
        #expect(e.map(\.day) == ["2026-05-02", "2020-06-07", "2020-06-03", "2019-05-02"] && e.allSatisfy { $0.until == nil })
    }

    @Test func daysInsideLongFile() {
        // Üç gün: ilk ve son gün buradan geçiliyor.
        var pts = ""
        let base = t("2020-06-01T08:00:00Z"), f = ISO8601DateFormatter()
        for (day, from) in [(0, -500.0), (1, 3000.0), (2, -500.0)] {
            for i in 0..<100 {
                let when = f.string(from: Date(timeIntervalSince1970: base + Double(day * 86_400 + i))), x = lon(from + Double(i) * 10)
                pts += "<trkpt lat=\"41\" lon=\"\(x)\"><time>\(when)</time></trkpt>"
            }
        }
        let g = GPXReader(data: Data("<gpx><trk><trkseg>\(pts)</trkseg></trk></gpx>".utf8))!
        #expect(g.days(at: Spot(lat: 41, lon: lon(0)), timeZone: utc) == ["2020-06-01", "2020-06-03"])
        #expect(g.days(at: Spot(lat: 41, lon: lon(-9000)), timeZone: utc).isEmpty)
    }

    @Test func firstsAreEarliest() {
        var d = DaySummary(day: "2026-05-02", items: [], track: [], districts: nil)
        d.districts = ["Kadıköy, İstanbul", "Çankaya, Ankara"]
        let r = [record("a", "2019-06-01T08:00:00Z", "2019-06-20T08:00:00Z", [], ["Kadıköy, İstanbul", "Muratpaşa, Antalya"]),
                 record("b", "2019-06-01T10:00:00Z", "2019-06-01T11:00:00Z", [], ["Kadıköy, İstanbul"]),
                 record("c", "2021-06-01T10:00:00Z", "2021-06-01T11:00:00Z", [], ["Şişli, İstanbul", "Muratpaşa, Antalya"])]
        let f = First.districts(days: [d], records: r, timeZone: utc)
        #expect(f.map(\.name) == ["Çankaya, Ankara", "Şişli, İstanbul", "Kadıköy, İstanbul", "Muratpaşa, Antalya"])
        // Aynı gün başlayan iki kayıttan günü kesin olan.
        #expect(f[2].origin == .record("b") && f[2].until == nil && f[3].until == "2019-06-20")
        #expect(First.provinces(f).map(\.name) == ["Ankara", "Antalya", "İstanbul"] || First.provinces(f).map(\.name) == ["Ankara", "İstanbul", "Antalya"])
        #expect(First.provinces(f).first { $0.name == "İstanbul" }?.day == "2019-06-01")
    }

    @Test func manyTracksAreQuick() {
        // 2.500 kayıt, 1,5 milyon nokta.
        var one: [Double] = []
        for i in 0..<600 { one.append(41.2 + Double(i % 7) / 1e4); one.append(29 + Double(i) / 1e3) }
        let r: [ArchiveRecord] = (0..<2500).map { record("k\($0)", "2020-01-01T08:00:00Z", "2020-01-01T09:00:00Z", [one]) }, t0 = Date()
        #expect(SpotVisit.list(Spot(lat: 41, lon: 29), days: [], lines: [:], records: r, timeZone: utc).isEmpty)
        print("1,5 milyon nokta: \(Date().timeIntervalSince(t0)) sn")
    }
}
