import Foundation
import XCTest
@testable import TrackerCore

final class MoreTests: XCTestCase {
    private func pt(_ t: Double, _ la: Double, _ lo: Double, _ r: TrackPoint.Role = .move, _ m: MotionKind = .unknown) -> TrackPoint {
        TrackPoint(t: t, lat: la, lon: lo, ele: nil, acc: 5, motion: m, role: r)
    }
    private func modes(_ i: [DayItem]) -> [String] {
        i.map { switch $0.kind { case .stay: "stay"; case .trip(let m): m.rawValue; case .gap(let g): "gap-\(g.rawValue)" } }
    }

    /// Duruş → araç → duruş → yürüyüş → duruş.
    private var day: [Segment] {
        var p = [pt(0, 41, 29, .arrive), pt(3600, 41, 29, .depart)]
        for k in 1...60 { p.append(pt(3600 + Double(k) * 10, 41 + Double(k) * 0.001, 29, .move, .automotive)) }
        p += [pt(4210, 41.0601, 29, .arrive), pt(8000, 41.0601, 29, .depart)]
        for k in 1...40 { p.append(pt(8000 + Double(k) * 10, 41.0601, 29 + Double(k) * 0.00016, .move, .walking)) }
        p += [pt(8410, 41.0601, 29.0065, .arrive), pt(20_000, 41.0601, 29.0065, .depart)]
        return [Segment(gap: nil, points: p)]
    }

    func testEdits() {
        let i = DayFlow.items(day)
        XCTAssertEqual(modes(i), ["stay", "vehicle", "stay", "foot", "stay"])
        // Yolculuk silinir: iki duruş kalır, arası "silindi".
        let cut = [TrackEdit(from: i[1].from, to: i[1].to, made: 1)].apply(day)
        XCTAssertEqual(modes(DayFlow.items(cut)), ["stay", "gap-removed", "stay", "foot", "stay"])
        XCTAssertEqual(cut.map(\.gap), [nil, .removed])
        // Duruşun yeri kaydırılır; süreler değişmez.
        let moved = [TrackEdit(from: i[2].from, to: i[2].to, lat: 41.0605, lon: 29.0004, made: 1)].apply(day)
        let m = DayFlow.items(moved)
        XCTAssertEqual(modes(m), modes(i))
        XCTAssertEqual(m[2].start.lat, 41.0605)
        XCTAssertEqual(m[2].duration, i[2].duration)
        // İki duruş birleşir: aradaki yürüyüş gider.
        let one = [TrackEdit(from: i[2].from, to: i[4].to, lat: i[2].start.lat, lon: i[2].start.lon, made: 1)].apply(day)
        XCTAssertEqual(modes(DayFlow.items(one)), ["stay", "vehicle", "stay"])
        XCTAssertEqual(DayFlow.items(one).last!.to, 20_000)
        // Silinen duruş boşluk, durağa dönen sahte gezinti duruş olur.
        XCTAssertEqual(modes(DayFlow.items([TrackEdit(from: i[2].from, to: i[2].to, made: 1)].apply(day))), ["stay", "vehicle", "gap-removed", "foot", "stay"])
        var trip = day[0].points.filter { $0.t <= 4200 }
        trip += trip.dropFirst(2).dropLast().reversed().enumerated().map { k, p in var q = p; q.t = 4210 + Double(k) * 10; return q }
        trip += [pt(4900, 41, 29, .arrive), pt(9000, 41, 29, .depart)]
        XCTAssertEqual(modes(DayFlow.items([TrackEdit(from: 3600, to: 4900, made: 1)].apply([Segment(gap: nil, points: trip)]))), ["stay"])
        // Baştan, sondan ve bütünüyle silme.
        XCTAssertEqual(modes(DayFlow.items([TrackEdit(from: i[0].from, to: i[0].to, made: 1)].apply(day))), ["vehicle", "stay", "foot", "stay"])
        XCTAssertTrue([TrackEdit(from: -1, to: 1e9, made: 1)].apply(day).isEmpty)
        XCTAssertEqual([TrackEdit]().apply(day), day)
        // Parçalar arasındaki silme sonraki parçayı bozmaz.
        let two = [day[0], Segment(gap: .signal, points: [pt(21_000, 41.1, 29), pt(21_100, 41.11, 29)])]
        let c = [TrackEdit(from: i[4].from, to: i[4].to, made: 1)].apply(two)
        XCTAssertEqual(c.map(\.gap), [nil, .removed])
        XCTAssertEqual(c.last!.points.count, 2)
    }

    func testLearnedMode() throws {
        let i = DayFlow.items(day)
        let fix = ModeFix(from: i[1].from, to: i[1].to, mode: .train, route: LearnedRoute(day, from: i[1].from, to: i[1].to))
        XCTAssertNotNil(fix.route)
        func shifted(_ dt: Double, _ f: (TrackPoint) -> TrackPoint = { $0 }) -> [Segment] {
            [Segment(gap: nil, points: day[0].points.map { var p = f($0); p.t += dt; return p })]
        }
        XCTAssertEqual(modes(DayFlow.items(shifted(86_400), learned: [fix])), ["stay", "train", "stay", "foot", "stay"])
        XCTAssertEqual(DayFlow.learn(shifted(86_400), fixes: [], learned: [fix]), [ModeFix(from: i[1].from + 86_400, to: i[1].to + 86_400, mode: .train, learned: true)])
        XCTAssertEqual(DayFlow.learn(day, fixes: [fix], learned: [fix]), [])
        // Dönüş yolculuğu da aynı türdür.
        let back = [Segment(gap: nil, points: day[0].points.map { var p = $0; p.lat = 82.06 - p.lat; return p })]
        XCTAssertEqual(DayFlow.items(back, learned: [fix])[1].kind, .trip(.train))
        // Başka yol ve elle verilen tür etkilenmez.
        let other = shifted(0) { var p = $0; p.lon += (p.lat - 41) * 0.5; return p }
        XCTAssertEqual(DayFlow.items(other, learned: [fix])[1].kind, .trip(.vehicle))
        XCTAssertEqual(DayFlow.items(day, fixes: [ModeFix(from: i[1].from, to: i[1].to, mode: .bike)], learned: [fix])[1].kind, .trip(.bike))
        // Aynı yol çok daha yavaş: yürünmüştür.
        let slow = [Segment(gap: nil, points: day[0].points.map { var p = $0; p.t *= 8; p.motion = p.motion == .automotive ? .walking : p.motion; return p })]
        XCTAssertEqual(DayFlow.items(slow, learned: [fix])[1].kind, .trip(.foot))
        // Yolu olmayan eski düzeltme okunur.
        XCTAssertEqual(try JSONDecoder().decode(ModeFix.self, from: Data(#"{"from":1,"to":2,"mode":"train"}"#.utf8)), ModeFix(from: 1, to: 2, mode: .train))
    }

    func testStatsAndVisits() {
        let d = DaySummary(day: "2026-01-01", items: DayFlow.items(day), track: day, districts: DayTests.districts)
        XCTAssertFalse(d.districts.isEmpty)
        let s = PeriodStats([d, d])
        XCTAssertEqual(s.days, 2)
        XCTAssertEqual(s.modes[.vehicle]!.count, 2)
        XCTAssertEqual(s.ground, d.meters * 2, accuracy: 1)
        let home = NamedPlace(id: "ev", name: "Ev", lat: 41, lon: 29)
        // Gece yarısında bölünen duruş tek ziyaret.
        var next = d
        next.day = "2026-01-02"
        next.stays = [.init(from: 20_001, to: 30_000, lat: 41.0601, lon: 29.0065), .init(from: 40_000, to: 41_000, lat: 41, lon: 29)]
        let v = PlaceVisits.collect([next, d], places: [home])
        XCTAssertEqual(v.count, 3)
        let h = v.first { $0.place == "ev" }!
        XCTAssertEqual(h.count(), 2)
        XCTAssertEqual(h.seconds(), 4600)
        XCTAssertEqual(h.seconds(from: 3000, to: 40_500), 1100)
        XCTAssertEqual(h.last, 41_000)
        XCTAssertEqual(v.first { $0.lon == 29.0065 }!.visits.count, 1)
    }

    func testFinder() {
        XCTAssertTrue(Finder.matches("sisli", "Şişli, İstanbul"))
        XCTAssertTrue(Finder.matches("ISTANBUL şişli", "Şişli, İstanbul"))
        XCTAssertTrue(Finder.matches("IĞDIR", "Iğdır"))
        XCTAssertFalse(Finder.matches("şişli ankara", "Şişli, İstanbul"))
        XCTAssertFalse(Finder.matches("  ", "Şişli"))
    }

    func testRouteFollower() {
        let line = (0...100).map { (lat: 41 + Double($0) * 1e-4, lon: 29.0) }
        var r = RouteFollower(line: line)!
        XCTAssertEqual(r.total, 1112, accuracy: 2)
        var s = r.update(t: 0, lat: 41, lon: 29, acc: 5)
        XCTAssertFalse(s.isOff)
        s = r.update(t: 10, lat: 41.005, lon: 29.0001, acc: 5)
        XCTAssertEqual(s.remaining, 556, accuracy: 5)
        // Tek sapan ölçüm uyarmaz, süren sapma uyarır, dönünce kalkar.
        s = r.update(t: 11, lat: 41.005, lon: 29.002, acc: 5)
        XCTAssertFalse(s.isOff)
        s = r.update(t: 12, lat: 41.005, lon: 29.0, acc: 5)
        for k in 0..<30 { s = r.update(t: 20 + Double(k), lat: 41.005, lon: 29.002, acc: 5) }
        XCTAssertTrue(s.isOff)
        s = r.update(t: 60, lat: 41.0052, lon: 29.0, acc: 5)
        XCTAssertFalse(s.isOff)
        XCTAssertFalse(s.arrived)
        s = r.update(t: 100, lat: 41.0099, lon: 29.0, acc: 5)
        XCTAssertTrue(s.arrived)
        // Gidip aynı yoldan dönen rota: başta "vardınız" demez.
        var loop = RouteFollower(line: line + line.reversed())!
        s = loop.update(t: 0, lat: 41, lon: 29, acc: 5)
        XCTAssertFalse(s.arrived)
        for k in 0...100 { s = loop.update(t: Double(k), lat: 41 + Double(k) * 1e-4, lon: 29, acc: 5) }
        XCTAssertFalse(s.arrived)
        for k in 0...100 { s = loop.update(t: 200 + Double(k), lat: 41.01 - Double(k) * 1e-4, lon: 29, acc: 5) }
        XCTAssertTrue(s.arrived)
        XCTAssertNil(RouteFollower(line: [(41, 29)]))
    }

    func testSync() throws {
        typealias P = [String: Stamped<NamedPlace>]
        let ev = NamedPlace(id: "ev", name: "Ev", lat: 41, lon: 29), work = NamedPlace(id: "is", name: "İş", lat: 41.1, lon: 29)
        var phone: P = [:], desk: P = [:]
        SharedDoc.stamp(&phone, ["ev": ev], now: 100)
        SharedDoc.stamp(&desk, ["is": work], now: 200)
        SharedDoc.merge(&phone, desk); SharedDoc.merge(&desk, phone)
        XCTAssertEqual(phone, desk)
        XCTAssertEqual(SharedDoc.live(phone).count, 2)
        // Masaüstünde silinir, telefonda ad değişir.
        SharedDoc.stamp(&desk, ["ev": ev], now: 300)
        var yeni = ev; yeni.name = "Yuva"
        SharedDoc.stamp(&phone, ["ev": yeni, "is": work], now: 50)
        SharedDoc.merge(&phone, desk); SharedDoc.merge(&desk, phone)
        XCTAssertEqual(phone, desk)
        XCTAssertEqual(SharedDoc.live(phone), ["ev": yeni])
        // Değişiklik yoksa damga değişmez.
        let before = phone
        SharedDoc.stamp(&phone, SharedDoc.live(phone), now: 999)
        XCTAssertEqual(phone, before)
        // Silinen öğe dosyada null olarak durur ve geri okunur.
        var doc = SharedDoc(); doc.places = phone
        let data = try JSONEncoder().encode(doc)
        XCTAssertTrue(String(decoding: data, as: UTF8.self).contains(#""v":null"#))
        XCTAssertEqual(try JSONDecoder().decode(SharedDoc.self, from: data), doc)
        // Masaüstünün yazdığı biçim (aynı metin Rust testinde de okunur).
        let desk2 = #"{"version":1,"places":{"ev":{"v":{"id":"ev","name":"Ev","lat":41,"lon":29,"radiusM":150,"private":true},"t":100},"eski":{"v":null,"t":90}},"notes":{"5000-4100000-2900000":{"v":{"day":"2026-01-02","time":5000,"lat":41,"lon":29,"text":"","audio":"a.m4a"},"t":100}},"modes":{"1000-2000":{"v":{"from":1000,"to":2000,"mode":"train"},"t":100}},"replaces":true,"live":true}"#
        let read = try JSONDecoder().decode(SharedDoc.self, from: Data(desk2.utf8))
        XCTAssertEqual(read.replaces, true)
        XCTAssertEqual(read.live, true)
        XCTAssertEqual(SharedDoc.live(read.places)["ev"]!.radiusM, 150)
        XCTAssertEqual(SharedDoc.live(read.modes)["1000-2000"], SharedMode(from: 1000, to: 2000, mode: .train))
        XCTAssertEqual(SharedDoc.live(read.notes).first!.value.key, SharedDoc.live(read.notes).first!.key)
        // İkiz yerler.
        var ikiz = ev; ikiz.id = "zz"; ikiz.private = true; ikiz.name = "EV"
        let one = SharedDoc.dropTwins(["ev": ev, "zz": ikiz, "is": work])
        XCTAssertEqual(one.keys.sorted(), ["ev", "is"])
        XCTAssertTrue(one["ev"]!.private)
        XCTAssertEqual(SharedNote(day: "2026-01-01", time: 5, lat: 41.123456, lon: -29.1, text: "").key, "5-4112346--2910000")
    }

    func testBackupMerge() {
        let a = [RawEvent.tick(t: 1, battery: nil), .tick(t: 3, battery: nil)].map(RawLog.encode).joined(separator: "\n") + "\n"
        let b = [RawEvent.tick(t: 1, battery: nil), .tick(t: 2, battery: nil)].map(RawLog.encode).joined(separator: "\n") + "\n{yarım"
        XCTAssertEqual(RawLog.events(in: BackupMerge.raw(a, b)).map(\.t), [1, 2, 3])
        XCTAssertEqual(BackupMerge.raw(a, a), a)
    }

    func testCountries() throws {
        let c = try Districts(geojson: Data(contentsOf: DayTests.repo.appending(path: "src/assets/geo/ulkeler.geojson")))
        XCTAssertEqual(c.name(lat: 39.9, lon: 32.8), "TR")
        XCTAssertEqual(c.name(lat: 48.85, lon: 2.35), "FR")
        XCTAssertNil(c.name(lat: 35, lon: -40))
        // Bozuk nokta uygulamayı kapatmaz.
        for bad in ["[[[[29]]]]", "[[[[]]]]", "[[[[29,\"a\"]]]]"] {
            XCTAssertThrowsError(try Districts(geojson: Data("{\"features\":[{\"properties\":{\"cc\":\"TR\"},\"geometry\":{\"coordinates\":\(bad)}}]}".utf8)))
        }
        let il = try Districts(geojson: Data(contentsOf: DayTests.repo.appending(path: "src/assets/geo/tr-iller.geojson")))
        XCTAssertEqual(il.all.count, 81)
        XCTAssertEqual(il.name(lat: 39.92, lon: 32.85), "Ankara")
    }
}
