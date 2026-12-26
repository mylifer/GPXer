import Foundation
import Testing
@testable import TrackerCore

/// Şehirler arası yollar ve rekorlar (uydurma yerler: boylamı 30'dan küçük
/// olan yer A şehri, 31'e dek B, 32'ye dek C, 33'ten sonrası D).
@Suite struct RoadTests {
    private let utc = TimeZone(identifier: "UTC")!
    private func t(_ s: String) -> Double { ISO8601DateFormatter().date(from: s)!.timeIntervalSince1970 }
    private func place(_ la: Double, _ lo: Double) -> String? { lo < 30 ? "A" : lo < 31 ? "B" : lo < 32 ? "C" : "D" }

    /// Durak: boylam ve kalınan süre (dk). Aralar 100 km/sa hızla, 20 saniyede bir ölçümle gidilir.
    private func file(_ start: String, _ stops: [(lon: Double, wait: Double)], ele: (Double) -> Double = { _ in 100 }) -> GPXReader {
        let f = ISO8601DateFormatter()
        var out = "", now = t(start), at = stops[0].lon
        func add(_ lo: Double) { out += "<trkpt lat=\"39.0\" lon=\"\(lo)\"><ele>\(ele(lo))</ele><time>\(f.string(from: Date(timeIntervalSince1970: now)))</time></trkpt>" }
        for s in stops {
            let d = meters(39, at, 39, s.lon), n = Int(d / 100 * 3.6 / 20)
            if n > 0 { for i in 1...n { now += 20; add(at + (s.lon - at) * Double(i) / Double(n)) } }
            at = s.lon
            for _ in 0..<Int(s.wait) { add(at); now += 60 }
            add(at)
        }
        return GPXReader(data: Data("<gpx><trk><trkseg>\(out)</trkseg></trk></gpx>".utf8))!
    }
    private func roads(_ files: [GPXReader], read: Bool = true) -> [Road] {
        let r = files.enumerated().map { $1.record(id: "\($0)", districts: nil, timeZone: utc) }
        let tr = Dictionary(uniqueKeysWithValues: files.enumerated().map { ("\($0)", $1.trace()) })
        return Road.list(days: [], records: r, traces: read ? tr : [:], now: t("2026-01-01T00:00:00Z"), timeZone: utc, place: place)
    }

    @Test func breakIsNotAVisit() {
        // C'de 40 dk mola: yol A–D'dir. Kalkış A'daki bekleyişin sonu.
        let r = roads([file("2020-05-01T06:00:00Z", [(29.5, 30), (31.5, 40), (33.5, 0)])])
        #expect(r.map(\.id) == ["A|D"] && r[0].trips.count == 1)
        let x = r[0].first
        #expect(x.from == "A" && x.to == "D" && x.day == "2020-05-01" && x.origins == [.record("0")])
        #expect(abs(x.depart - t("2020-05-01T06:30:00Z")) < 120)
        #expect(abs(x.meters - meters(39, 29.5, 39, 33.5)) < 3000)
        // Yol + mola.
        #expect(abs(x.seconds - (x.meters / 100 * 3.6 + 2400)) < 180)
    }

    @Test func stayingSplitsTheRoad() {
        let r = roads([file("2020-05-01T06:00:00Z", [(29.5, 0), (31.5, 150), (33.5, 0)])])
        #expect(Set(r.map(\.id)) == ["A|C", "C|D"])
    }

    @Test func thereAndBack() {
        // Aynı gün gidip dönülen yol tek dosyada; ertesi ay yeniden, iki ayrı dosyada.
        let day = file("2020-05-01T06:00:00Z", [(29.5, 0), (31.5, 180), (29.5, 0)])
        let go = file("2020-06-01T06:00:00Z", [(29.5, 0), (31.5, 0)]), back = file("2020-06-03T06:00:00Z", [(31.6, 0), (29.5, 30)]), next = file("2020-06-04T06:00:00Z", [(29.5, 0), (29.6, 0)])
        let r = roads([day, go, back, next])
        #expect(r.map(\.id) == ["A|C"] && r[0].trips.count == 4 && r[0].there == 2 && r[0].a == "A")
        #expect(r[0].first.day == "2020-05-01" && r[0].trips[0].day == "2020-06-03")
        // Varış, dosyanın sonu değil durulan yere varıştır.
        #expect(abs(r[0].trips[0].seconds - r[0].trips[0].meters / 100 * 3.6) < 120)
        // Dosyalar okunmadan yalnızca uçları bilinen iki yol görünür.
        let quick = roads([day, go, back, next], read: false)
        #expect(quick.map(\.id) == ["A|C"] && quick[0].trips.count == 2)
    }

    @Test func roadAcrossFiles() {
        // Yol iki dosyaya bölünmüş, arada 30 dk: tek yolculuktur.
        let a = file("2020-05-01T06:00:00Z", [(29.5, 0), (31.5, 0)]), end = a.segments[0].last!.t!
        let b = file(ISO8601DateFormatter().string(from: Date(timeIntervalSince1970: end + 1800)), [(31.5, 0), (33.5, 0)])
        let r = roads([a, b])
        #expect(r.map(\.id) == ["A|D"] && r[0].trips.count == 1 && r[0].first.origins == [.record("0"), .record("1")])
        // Arada kaydı olmayan taşınma yolculuk sayılmaz.
        let far = file("2020-05-09T06:00:00Z", [(33.5, 0), (33.6, 0)])
        #expect(roads([a, far]).map(\.id) == ["A|C"])
        // Aynı yolun ikinci kaydı bir kez sayılır.
        #expect(roads([a, a]).map(\.trips.count) == [1])
    }

    @Test func tracksOfARoad() {
        // Bir ay süren dosyadan yalnızca yolun çevresindeki parça çizilir.
        let far = [[39.0, 29.5, 39.0, 31.5], [50.0, 10.0, 50.1, 10.0]]
        let r = ArchiveRecord(id: "r", name: "", start: 0, end: 1, distance: 1, lines: far, districts: []), other = ArchiveRecord(id: "o", name: "", start: 0, end: 1, distance: 1, lines: far, districts: [])
        let a = RoadTrip(from: "A", to: "C", depart: 0, arrive: 90_000, meters: 1, origins: [.record("r"), .phone], day: "1970-01-01", ends: [39, 29.5, 39, 31.5])
        let l = Road.tracks([a], phone: ["1970-01-01": [[1, 1, 1, 2]], "1970-01-02": [[2, 1, 2, 2]], "1970-01-03": [[3, 1, 3, 2]]], records: [r, other], timeZone: utc)
        #expect(Set(l) == [[1, 1, 1, 2], [2, 1, 2, 2], far[0]])
    }

    @Test func shortHopsAreNotRoads() {
        // İl sınırında oturan biri için kısa gidiş geliş şehirler arası değildir.
        #expect(roads([file("2020-05-01T06:00:00Z", [(29.95, 130), (30.05, 130), (29.95, 130)])]).isEmpty)
    }

    @Test func phoneDays() {
        func day(_ d: String, _ stays: [(String, String, Double)], _ trips: [(TravelMode, String, String, Double)]) -> DaySummary {
            var s = DaySummary(day: d, items: [], track: [], districts: nil)
            s.stays = stays.map { .init(from: t("\($0.0):00Z"), to: t("\($0.1):00Z"), lat: 39, lon: $0.2, district: nil) }
            s.trips = trips.map { .init(mode: $0.0, from: t("\($0.1):00Z"), to: t("\($0.2):00Z"), meters: $0.3, ends: nil) }
            return s
        }
        // Gece yarısını aşan yol tek yolculuktur; dönüş uçakla.
        let one = day("2026-01-01", [("2026-01-01T00:00", "2026-01-01T22:00", 29.5)], [(.vehicle, "2026-01-01T22:00", "2026-01-02T00:00", 200_000)])
        let two = day("2026-01-02", [("2026-01-02T01:00", "2026-01-02T15:00", 31.9)], [(.vehicle, "2026-01-02T00:00", "2026-01-02T01:00", 90_000), (.flight, "2026-01-02T15:00", "2026-01-02T16:00", 210_000)])
        let three = day("2026-01-03", [("2026-01-02T16:00", "2026-01-03T20:00", 29.5)], [])
        let r = Road.list(days: [three, two, one], records: [], now: t("2026-01-05T00:00:00Z"), timeZone: utc, place: place)
        #expect(r.map(\.id) == ["A|C"] && r[0].trips.count == 1)
        #expect(r[0].first.seconds == 10_800 && r[0].first.meters == 290_000 && r[0].first.origins == [.phone] && r[0].first.day == "2026-01-01")
    }

    @Test func manyRecordsAreQuick() {
        let base = file("2020-05-01T06:00:00Z", [(29.5, 30), (31.5, 150), (29.5, 30)]).trace()
        var records: [ArchiveRecord] = [], traces: [String: Trace] = [:]
        for i in 0..<3000 {
            var x = base
            let shift = Double(i) * 86_400
            for p in x.pieces.indices { for s in x.pieces[p].stops.indices { x.pieces[p].stops[s].from += shift; x.pieces[p].stops[s].to += shift } }
            traces["\(i)"] = x
            records.append(ArchiveRecord(id: "\(i)", name: "", start: x.pieces[0].stops[0].from, end: x.pieces[0].stops.last!.to, distance: 1, lines: [], districts: []))
        }
        let t0 = Date(), r = Road.list(days: [], records: records, traces: traces, now: 4e9, timeZone: utc, place: place)
        print("yollar: \(Date().timeIntervalSince(t0)) sn")
        #expect(r.count == 1 && r[0].trips.count == 6000)
    }

    @Test func traceOfAnyFile() {
        // Saatsiz, tek noktalı ve boş rakımlı dosyalar çökertmez.
        let plain = GPXReader(data: Data("<gpx><trk><trkseg><trkpt lat=\"39\" lon=\"30\"/><trkpt lat=\"39.1\" lon=\"30\"/></trkseg></trk></gpx>".utf8))!
        #expect(plain.trace() == Trace([]) && plain.trace().top == nil)
        var out = ""
        let f = ISO8601DateFormatter()
        // Bir gün boyunca saniyede bir ölçüm, yarısı yerinde.
        for i in 0..<86_400 { out += "<trkpt lat=\"\(39 + (i < 43_200 ? 0 : Double(i - 43_200) * 0.0002))\" lon=\"30\"><time>\(f.string(from: Date(timeIntervalSince1970: 1_600_000_000 + Double(i))))</time></trkpt>" }
        let g = GPXReader(data: Data("<gpx><trk><trkseg>\(out)</trkseg></trk></gpx>".utf8))!, t0 = Date(), x = g.trace()
        print("özet: 86.400 nokta \(Date().timeIntervalSince(t0)) sn")
        #expect(x.pieces.count == 1 && x.pieces[0].stops.count == 2 && x.pieces[0].stops[0].to - x.pieces[0].stops[0].from >= 43_199)
    }

    // MARK: Rekorlar

    @Test func summitIgnoresSpikesAndPlanes() {
        // Tepe 32'de 2.000 m; 30,5'te tek ölçüm 5.000 m'ye sıçramış.
        let g = file("2020-05-01T06:00:00Z", [(29.5, 0), (33.5, 0)]) { lo in 100 + 1900 * max(0, 1 - abs(lo - 32)) }
        var list = [Clean.Piece(points: g.segments[0])]
        let i = list[0].points.firstIndex { $0.lon > 30.5 }!
        list[0].points[i].ele = 5000
        let top = Trace.summit(list)!
        #expect(abs(top.ele - 2000) < 20 && abs(top.lon - 32) < 0.02)
        // Uçuşa bitişik yükseklik sayılmaz.
        let end = list[0].points.last!.t!
        list.append(Clean.Piece(points: [.init(lat: 39, lon: 33.5, t: end), .init(lat: 39, lon: 40, t: end + 3600)], air: true))
        #expect(Trace.summit(list)!.ele < 2000)
        // Uçağın alçalışı: hızlı ve dik.
        let down = (0..<100).map { GPXReader.Point(lat: 39, lon: 30 + Double($0) * 0.0075, t: Double($0) * 10, ele: Float(2900 - 28 * $0)) }
        #expect(Trace.summit([Clean.Piece(points: down)]) == nil)
        // Yükseklik bilmeyen cihaz.
        #expect(Trace.summit([Clean.Piece(points: (0..<9).map { .init(lat: 39, lon: 30, t: Double($0), ele: 0) })]) == nil)
        #expect(Trace.summit([]) == nil)
    }

    @Test func extremes() {
        func record(_ id: String, _ a: String, _ b: String, _ lines: [[Double]], days: [String: Double]? = nil) -> ArchiveRecord {
            ArchiveRecord(id: id, name: id, start: t(a), end: t(b), distance: 1000, lines: lines, districts: [], days: days, air: nil)
        }
        var d = DaySummary(day: "2026-01-01", items: [], track: [], districts: nil)
        d.districts = ["X"]
        let old = record("eski", "2019-05-01T08:00:00Z", "2019-06-01T08:00:00Z", [[36, 30, 36.01, 30], [42, 30, 42, 30.01]])
        // Olanaksız günü olan dosya ve üstünden uçulan nokta (45) sayılmaz.
        let bad = record("bozuk", "2018-05-01T08:00:00Z", "2018-05-01T09:00:00Z", [[60, 30, 60.1, 30]], days: ["2018-05-01": 9e6])
        let b = Bests(days: [d], lines: ["2026-01-01": [[40, 28, 45, 35, 40, 44, 40.01, 44]]], records: [bad, old], home: (40, 28), timeZone: utc)
        #expect(b.north?.lat == 42 && b.north?.day == "2019-05-01" && b.north?.until == "2019-06-01" && b.north?.origin == .record("eski"))
        #expect(b.south?.lat == 36 && b.west?.lon == 28 && b.east?.lon == 44 && b.east?.origin == .phone)
        #expect(b.farthest?.lon == 44 && abs(b.farthest!.meters - 1_360_000) < 10_000)
        #expect(Bests(days: [], lines: [:], records: [], timeZone: utc).north == nil)
    }

    @Test func homeAndStreak() {
        func p(_ id: String?, _ name: String, _ h: Double) -> PlaceVisits { PlaceVisits(place: id, name: name, lat: 1, lon: 1, visits: [.init(from: 0, to: h * 3600)]) }
        #expect(Bests.home([p(nil, "Merkez", 100), p("1", "Ev", 5)])?.name == "Ev" && Bests.home([p(nil, "Merkez", 100), p("1", "İş", 50)])?.name == "Merkez")
        #expect(Bests.home([p(nil, "Merkez", 3)]) == nil && Bests.home([]) == nil)
        // Ay ve yıl sınırı; 400 m'lik gün seriyi bozar.
        let s = Bests.streak(["2019-12-30": 900, "2019-12-31": 5000, "2020-01-01": 700, "2020-01-02": 400, "2020-01-03": 900, "2020-02-28": 900, "2020-02-29": 900, "2020-03-01": 900, "2020-03-02": 900])
        #expect(s == .init(from: "2020-02-28", to: "2020-03-02", days: 4) && Bests.streak([:]) == nil)
    }
}
