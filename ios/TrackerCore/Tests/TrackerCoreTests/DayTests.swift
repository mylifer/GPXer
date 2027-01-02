import Foundation
import XCTest
@testable import TrackerCore

final class DayTests: XCTestCase {
    static let repo = URL(filePath: #filePath).deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
    static let airports = Airports(tsv: try! String(contentsOf: repo.appending(path: "ios/GPXerTracker/GPXerTracker/Veri/havalimanlari.tsv"), encoding: .utf8))
    static let districts = try! Districts(geojson: Data(contentsOf: repo.appending(path: "src/assets/geo/tr-ilceler.geojson")))

    private func modes(_ i: [DayItem]) -> [String] {
        i.map { switch $0.kind { case .stay: "stay"; case .trip(let m): m.rawValue; case .gap(let g): "gap-\(g.rawValue)" } }
    }

    func testDayFlow() {
        for seed: UInt64 in 1...20 {
            var s = Simulator(seed: seed)
            s.motion(.stationary); s.go(3600)
            s.motion(.walking); s.go(400, vx: 1.3)
            s.motion(.automotive); s.go(300, vx: 12); s.go(45); s.go(300, vy: 12)
            s.motion(.walking); s.go(300, vx: 1.3)
            s.motion(.stationary); s.go(3600)
            let i = DayFlow.items(s.track)
            XCTAssertEqual(modes(i), ["stay", "foot", "vehicle", "foot", "stay"], "tohum \(seed)")
            guard i.count == 5 else { continue }
            XCTAssertEqual(i[2].distance, 7200, accuracy: 400, "tohum \(seed)")
            XCTAssertEqual(i.reduce(0) { $0 + $1.duration }, i.last!.to - i[0].from, accuracy: 5)
            // Düzeltilen tür kalır; komşusuyla aynı olursa birleşir.
            let f = DayFlow.items(s.track, fixes: [ModeFix(from: i[2].from, to: i[2].to, mode: .train)])
            XCTAssertEqual(modes(f), ["stay", "foot", "train", "foot", "stay"])
            let g = DayFlow.items(s.track, fixes: [ModeFix(from: i[2].from, to: i[2].to, mode: .foot)])
            XCTAssertEqual(modes(g), ["stay", "foot", "stay"])
        }
    }

    private func pt(_ t: Double, _ la: Double, _ lo: Double, _ r: TrackPoint.Role = .move, _ m: MotionKind = .unknown) -> TrackPoint {
        TrackPoint(t: t, lat: la, lon: lo, ele: nil, acc: 5, motion: m, role: r)
    }

    func testFlightBetweenAirports() {
        // Kapıda sinyal kesilir, varış havalimanında geri gelir.
        let track = [
            Segment(gap: nil, points: [pt(0, 40.99, 29.03, .arrive), pt(3600, 40.99, 29.03, .depart), pt(3700, 40.98, 29.05, .move, .automotive), pt(5400, 40.90, 29.31, .move, .automotive)]),
            Segment(gap: .flight, points: [pt(9600, 38.293, 27.155), pt(9700, 38.30, 27.16, .move, .automotive), pt(9900, 38.32, 27.17, .move, .automotive)]),
        ]
        let i = DayFlow.items(track, airports: Self.airports)
        XCTAssertEqual(modes(i), ["stay", "vehicle", "flight", "vehicle"])
        XCTAssertEqual(i[2].airports.map(\.iata), ["SAW", "ADB"])
        XCTAssertEqual(i[2].distance, 344_000, accuracy: 10_000)
    }

    /// İnince gelen "araçta" bildirimi uçuşu sıfır dakikaya indirmesin.
    func testMotionAfterLandingIsNotTakeoff() {
        var e = Engine()
        func fix(_ t: Double, _ la: Double, _ lo: Double, _ v: Double) { e.handle(.fix(Fix(t: t, lat: la, lon: lo, acc: 5, speed: v, speedAcc: 0.5))) }
        for k in 0..<3600 where k < 400 || k % 60 == 0 { fix(Double(k), 41.2753, 28.752, 0) }
        e.handle(.motion(t: 7500, kind: .automotive, since: 7500))
        for k in 1...300 { fix(7500 + Double(k), 38.2924 + Double(k) * 15 / 111_195, 27.157, 15) }
        let i = DayFlow.items(e.snapshot(), airports: Self.airports)
        XCTAssertEqual(modes(i), ["stay", "flight", "vehicle"])
        XCTAssertEqual(i.count > 1 ? i[1].duration : 0, 3960, accuracy: 120)
    }

    func testFlightWithCabinGps() {
        let cabin = (0...40).map { k in pt(1000 + Double(k) * 90, 41.2753 - Double(k) * 0.0746, 28.752 - Double(k) * 0.0399) }
        let i = DayFlow.items([Segment(gap: nil, points: [pt(0, 41.2753, 28.752, .arrive), pt(900, 41.2753, 28.752, .depart)] + cabin + [pt(4700, 38.2924, 27.157, .arrive), pt(6000, 38.2924, 27.157, .depart)])], airports: Self.airports)
        XCTAssertEqual(modes(i), ["stay", "flight", "stay"])
        XCTAssertEqual(i[1].airports.map(\.iata), ["IST", "ADB"])
    }

    func testGapIsShown() {
        let i = DayFlow.items([
            Segment(gap: nil, points: [pt(0, 41, 29, .arrive), pt(1000, 41, 29, .depart), pt(1100, 41.001, 29, .move, .walking), pt(1200, 41.002, 29, .move, .walking)]),
            Segment(gap: .signal, points: [pt(2400, 41.06, 29, .move, .walking), pt(2600, 41.062, 29, .move, .walking)]),
        ])
        XCTAssertEqual(modes(i), ["stay", "foot", "gap-signal", "foot"])
        XCTAssertTrue(DayFlow.items([]).isEmpty)
    }

    /// Gece evde geçen duruş her iki günün dosyasında da vardır.
    func testClipSplitsRestAtMidnight() {
        let t = [Segment(gap: nil, points: [pt(100, 41, 29, .arrive), pt(5000, 41, 29, .depart), pt(5010, 41.001, 29)])]
        let a = GPX.clip(t, from: 0, to: 1000), b = GPX.clip(t, from: 1000, to: 2000), c = GPX.clip(t, from: 2000, to: 9000)
        XCTAssertEqual(a[0].points.map(\.t), [100, 999])
        XCTAssertEqual(b[0].points.map(\.t), [1000, 1999])
        XCTAssertEqual(c[0].points.map(\.t), [2000, 5000, 5010])
        XCTAssertEqual(modes(DayFlow.items(b)), ["stay"])
        XCTAssertEqual(GPX.clip(t, from: 2000, to: .infinity)[0].points.map(\.t), [2000, 5000, 5010])
    }

    /// Yolda gün değişince çizgi iki günün arasında kopmaz: yolun hepsi iki günden birindedir.
    func testClipKeepsTheRoadAtMidnight() {
        let t = [Segment(gap: nil, points: [pt(900, 41, 29), pt(990, 41.01, 29), pt(1010, 41.012, 29), pt(1100, 41.02, 29)])]
        let a = GPX.clip(t, from: 0, to: 1000), b = GPX.clip(t, from: 1000, to: 2000)
        XCTAssertEqual(a[0].points.count, 3)
        XCTAssertEqual(b[0].points.map(\.t), [1000, 1010, 1100])
        XCTAssertEqual(b[0].points[0].lat, 41.011, accuracy: 1e-9)
        XCTAssertEqual(a.distance + b.distance, t.distance, accuracy: 0.1)
        // Sınır tam noktadaysa fazladan nokta eklenmez; boşluk da doldurulmaz.
        XCTAssertEqual(GPX.clip(t, from: 990, to: 5000)[0].points.map(\.t), [990, 1010, 1100])
        let gap = [Segment(gap: nil, points: [pt(900, 41, 29), pt(950, 41.01, 29)]), Segment(gap: .signal, points: [pt(1050, 41.03, 29), pt(1100, 41.04, 29)])]
        XCTAssertEqual(GPX.clip(gap, from: 1000, to: 2000).flatMap(\.points).map(\.t), [1050, 1100])
        // Aralık iki noktanın arasındaysa o aradaki yol kalır.
        XCTAssertEqual(GPX.clip(t, from: 1000, to: 1005)[0].points.map(\.t), [1000, 1004.999])
    }

    func testPrivacy() {
        let home = NamedPlace(name: "Ev", lat: 41, lon: 29, private: true)
        let t = [Segment(gap: nil, points: [pt(0, 41, 29), pt(1, 41.002, 29), pt(2, 41.01, 29), pt(3, 41.02, 29), pt(4, 41.001, 29), pt(5, 41.03, 29)])]
        let s = Privacy.strip(t, places: [home])
        XCTAssertEqual(s.map { $0.points.map(\.t) }, [[2, 3], [5]])
        XCTAssertEqual(Privacy.strip(t, places: []), t)
        XCTAssertTrue(Privacy.strip([UserNote(t: 0, lat: 41, lon: 29, text: "x")], places: [home]).isEmpty)
        // Masaüstünün yazdığı biçim okunur.
        let json = #"{"id":"a","name":"İş","lat":41.1,"lon":29.1,"radiusM":150.0,"private":false}"#
        XCTAssertEqual(try JSONDecoder().decode(NamedPlace.self, from: Data(json.utf8)).radiusM, 150)
    }

    func testDistricts() {
        XCTAssertEqual(Self.districts.name(lat: 40.99, lon: 29.03), "Kadıköy, İstanbul")
        XCTAssertNil(Self.districts.name(lat: 35, lon: 20))
        // Kordon: sadeleştirilmiş sınırda nokta denizde kalıyor.
        XCTAssertNotNil(Self.districts.nearestName(lat: 38.4180, lon: 27.1290))
        XCTAssertNil(Self.districts.nearestName(lat: 35, lon: 20))
        var w = DistrictWatcher(visited: ["Kadıköy, İstanbul"])
        XCTAssertNil(w.visit(lat: 40.99, lon: 29.03, in: Self.districts))
        // İlk ölçüm yetmez; ikinci uzak ölçüm doğrular, bir daha bildirilmez.
        XCTAssertNil(w.visit(lat: 39.92, lon: 32.85, in: Self.districts))
        XCTAssertNil(w.visit(lat: 39.9201, lon: 32.85, in: Self.districts))
        XCTAssertEqual(w.visit(lat: 39.915, lon: 32.85, in: Self.districts), "Çankaya, Ankara")
        XCTAssertNil(w.visit(lat: 39.91, lon: 32.85, in: Self.districts))
    }

    /// Bildirimde yazan önceki kayıt: en sonuncusu; telefonun günü ve ayı belirsiz uzun kayıt sayılmaz.
    func testLastRecordInDistrict() {
        let d = 86_400.0
        func rec(_ id: String, _ a: Double?, _ b: Double?, _ n: [String]) -> ArchiveRecord { ArchiveRecord(id: id, name: id, start: a, end: b, distance: 0, lines: [], districts: n) }
        let l = [rec("a.gpx", 10 * d, 11 * d, ["A"]), rec("b.gpx", 30 * d, 31 * d, ["A", "B"]), rec("GPXer-2026-01-02.gpx", 90 * d, 90 * d, ["A"]),
                 rec("c.gpx", nil, nil, ["B"]), rec("uzun.gpx", 5 * d, 80 * d, ["C"]), rec("d.gpx", 6 * d, 7 * d, ["C"])]
        XCTAssertEqual(ArchiveRecord.last(in: "A", l), 30 * d)
        XCTAssertEqual(ArchiveRecord.last(in: "B", l), 30 * d)
        XCTAssertNil(ArchiveRecord.last(in: "C", l))
        XCTAssertNil(ArchiveRecord.last(in: "Yok", l))
    }

    func testHeart() {
        let e: [RawEvent] = [.heart(t: 100, bpm: 120), .heart(t: 110, bpm: 140)]
        XCTAssertEqual(e.compactMap { RawLog.decode(RawLog.encode($0)) }, e)
        let t = RawLog.attachHeart([Segment(gap: nil, points: [pt(0, 41, 29), pt(101, 41, 29), pt(109, 41, 29), pt(200, 41, 29)])], events: e)
        XCTAssertEqual(t[0].points.map(\.hr), [nil, 120, 140, nil])
        XCTAssertTrue(GPX.write(t, name: "x").contains("<gpxtpx:hr>140</gpxtpx:hr>"))
        // Geç gelen nabız motoru etkilemez.
        var a = Engine(), b = Engine()
        for k in 0..<100 { let f = RawEvent.fix(Fix(t: Double(k), lat: 41, lon: 29, acc: 5)); a.handle(f); b.handle(f); b.handle(.heart(t: 1e9, bpm: 60)) }
        XCTAssertEqual(a.snapshot(), b.snapshot())
    }

    func testGpxRoundTripAndArchive() throws {
        var s = Simulator(seed: 3)
        s.motion(.stationary); s.go(1200); s.motion(.automotive); s.go(600, vx: 10); s.motion(.stationary); s.go(1200)
        let note = UserNote(t: s.t, lat: 41, lon: 29, text: "\"Güzel\" <yer> & mola", audio: "a.m4a")
        let xml = GPX.write(s.track, name: "Gün & gece", notes: [note], desc: "SAW → ADB")
        // Süren gün işaretlidir (masaüstü ilk 400 baytta arar) ve yine okunur.
        XCTAssertFalse(xml.contains("gpxer:open"))
        let half = GPX.write(s.track, name: "x", open: true)
        XCTAssertTrue(String(decoding: half.utf8.prefix(400), as: UTF8.self).contains(#"creator="GPXer Tracker" gpxer:open="1""#))
        XCTAssertEqual(GPXReader(data: Data(half.utf8))?.segments, GPXReader(data: Data(xml.utf8))?.segments)
        if let out = ProcessInfo.processInfo.environment["GPX_OUT2"] { try xml.write(toFile: out, atomically: true, encoding: .utf8) }
        let r = try XCTUnwrap(GPXReader(data: Data(xml.utf8)))
        XCTAssertEqual(r.name, "Gün & gece")
        XCTAssertEqual(r.creator, "GPXer Tracker")
        XCTAssertEqual(r.segments.map(\.count), s.track.map(\.points.count))
        XCTAssertEqual(r.segments[0][0].t!, s.track[0].points[0].t, accuracy: 0.002)
        let rec = r.record(id: "a/b.gpx", districts: Self.districts)
        XCTAssertEqual(rec.distance, s.track.distance, accuracy: 60)
        XCTAssertLessThan(rec.lines[0].count, 60)
        XCTAssertFalse(rec.districts.isEmpty)
        XCTAssertNil(GPXReader(data: Data("merhaba".utf8)))
        XCTAssertNil(GPXReader(data: Data()))
        // Kesik dosya: okunabilen kısım kalır.
        XCTAssertNotNil(GPXReader(data: Data(xml.utf8.prefix(xml.utf8.count / 2))))
    }

    func testTimes() {
        XCTAssertEqual(GPXReader.time("2023-11-14T22:13:20Z"), 1_700_000_000)
        XCTAssertEqual(GPXReader.time("2023-11-15T01:13:20.500+03:00")!, 1_700_000_000.5, accuracy: 1e-6)
        XCTAssertEqual(GPXReader.time("2023-11-15T01:13:20+0300"), 1_700_000_000)
        XCTAssertEqual(GPXReader.time("1970-01-01T00:00:00"), 0)
        XCTAssertNil(GPXReader.time("dün"))
    }

    func testSimplify() {
        let line = (0...1000).map { (41 + Double($0) * 1e-5, 29.0) }
        XCTAssertEqual(Simplify.line(line, tolerance: 5).count, 2)
        XCTAssertEqual(Simplify.line(line + line.reversed(), tolerance: 5).count, 3)
        XCTAssertEqual(Simplify.line([], tolerance: 5).count, 0)
    }

    /// Ortak klasör: telefonun kendi günü ve bilgisayarların kopyaları arşivde ikilenmez.
    func testSharedFolderShowsEachRecordOnce() {
        func rec(_ id: String, _ start: Double?, _ meters: Double = 1000, name: String = "a") -> ArchiveRecord {
            ArchiveRecord(id: id, name: name, start: start, end: start.map { $0 + 60 }, distance: meters, lines: [], districts: [])
        }
        XCTAssertEqual(ArchiveRecord.phoneDay("GPXer-esitleme/kayitlar/GPXer-2026-01-02.gpx"), "2026-01-02")
        XCTAssertEqual(ArchiveRecord.phoneDay("GPXer-2026-01-02 (2).gpx"), "2026-01-02")
        for other in ["GPXer-arsiv.gpx", "GPXer-2026-01-023.gpx", "GPXer-2026.gpx", "GPXer-", "WayLog-2026-01-02.gpx", "GPXer-2026-01-02/gezi.gpx"] { XCTAssertNil(ArchiveRecord.phoneDay(other), other) }

        let all = [
            rec("GPXer-esitleme/kayitlar/GPXer-2026-01-02.gpx", 100), rec("GPXer-2026-01-02.gpx", 100, 1100),
            rec("GPXer-esitleme/kayitlar/GPXer-2026-01-03.gpx", 200), rec("GPXer-2026-01-03.gpx", 200, 900),
            rec("GPXer-esitleme/kayitlar/eski.gpx", 5), rec("Garmin/2020/x/eski-kopya.gpx", 5), rec("eski2.gpx", 5, 2000),
            rec("b/tarihsiz.gpx", nil, name: "x"), rec("tarihsiz.gpx", nil, name: "x"), rec("baska.gpx", nil, name: "y"),
        ]
        for list in [all, all.reversed()] {
            // İlk gün telefonda var; ikincisi yok (yeni telefon), klasördeki en yeni hali görünür.
            XCTAssertEqual(ArchiveRecord.unique(list, own: ["2026-01-02"]).map(\.id).sorted(),
                           ["GPXer-2026-01-03.gpx", "GPXer-esitleme/kayitlar/eski.gpx", "baska.gpx", "eski2.gpx", "tarihsiz.gpx"])
        }
        XCTAssertEqual(ArchiveRecord.unique(all, own: []).filter { $0.start == 100 }.map(\.distance), [1100])
    }
}
