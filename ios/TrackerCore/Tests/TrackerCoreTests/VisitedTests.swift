import Foundation
import Testing
@testable import TrackerCore

/// Gidilmeyen yer gidilmiş görünmemeli. Bütün izler uydurmadır.
@Suite struct VisitedTests {
    private static let world = try! Districts(geojson: Data(contentsOf: DayTests.repo.appending(path: "src/assets/geo/ulkeler.geojson")))
    private let utc = TimeZone(identifier: "UTC")!
    private let base = 1_590_969_600.0

    private func line(_ la: Double, _ lo: Double, _ la2: Double, _ lo2: Double, _ n: Int = 40) -> [Double] {
        (0...n).flatMap { i -> [Double] in let k = Double(i) / Double(n); return [la + (la2 - la) * k, lo + (lo2 - lo) * k] }
    }
    private func track(_ l: [Double], from t: Double, speed: Double, gap: GapReason? = nil) -> Segment {
        var at = t, points: [TrackPoint] = []
        for i in stride(from: 0, to: l.count - 1, by: 2) {
            if i > 0 { at += meters(l[i - 2], l[i - 1], l[i], l[i + 1]) / speed }
            points.append(TrackPoint(t: at, lat: l[i], lon: l[i + 1], ele: nil, acc: 5, motion: .automotive, role: .move))
        }
        return Segment(gap: gap, points: points)
    }
    /// Uçak düz gitmez: aradaki noktalar sadeleşince de kalsın.
    private func curve(_ l: [Double]) -> [Double] { l.enumerated().map { i, v in i % 2 == 0 ? v + 0.3 * sin(Double(i) / Double(l.count - 2) * 6 * .pi) : v } }
    private func countries(_ l: [[Double]], _ stays: [DaySummary.Stay] = []) -> Set<String> { Visited.countries(Self.world, turkey: DayTests.districts, lines: l, stays: stays) }
    private func summary(_ s: [Segment]) -> DaySummary { DaySummary(day: "2020-06-01", items: DayFlow.items(s), track: s, districts: DayTests.districts) }
    private func gpx(_ p: [(t: Double?, la: Double, lo: Double)]) -> GPXReader {
        let f = ISO8601DateFormatter()
        f.formatOptions = [.withInternetDateTime]
        return GPXReader(data: Data(("<gpx><trk><trkseg>" + p.map { q in "<trkpt lat=\"\(q.la)\" lon=\"\(q.lo)\">\(q.t.map { "<time>\(f.string(from: Date(timeIntervalSince1970: $0)))</time>" } ?? "")</trkpt>" }.joined() + "</trkseg></trk></gpx>").utf8))!
    }

    /// Kaba ülke sınırı, Türkiye'nin sınır ilçelerini komşu ülkede gösteriyordu.
    @Test func noDistrictOfTurkeyIsAbroad() {
        var checked = 0, coarse = 0
        for la in stride(from: 35.8, to: 42.2, by: 0.05) {
            for lo in stride(from: 25.6, to: 44.9, by: 0.05) where DayTests.districts.name(lat: la, lon: lo) != nil {
                checked += 1
                if let c = Self.world.name(lat: la, lon: lo), c != "TR" { coarse += 1 } else { continue }
                let l = [la, lo, la, lo + 0.008, la, lo + 0.016]
                let abroad = countries([l], [.init(from: 0, to: 3600, lat: la, lon: lo)]).subtracting(["TR"])
                // Doğuya giden kısa iz gerçekten sınırı geçmiş olabilir.
                if DayTests.districts.nearestName(lat: la, lon: lo + 0.008) != nil, DayTests.districts.nearestName(lat: la, lon: lo + 0.016) != nil { #expect(abroad.isEmpty, "\(la) \(lo)") }
            }
        }
        #expect(checked > 20_000 && coarse > 30)
    }

    @Test func realTripAbroadCounts() {
        #expect(countries([line(52.4, 13.2, 52.6, 13.6)]) == ["DE"])
        #expect(countries([line(41.7, 26.5, 42.1, 25.5, 200)]).isSuperset(of: ["TR", "BG"]))
        #expect(countries([], [.init(from: 0, to: 7200, lat: 48.2, lon: 11.5)]) == ["DE"])
        // Kısa süren durak ve tek ölçüm yetmez.
        #expect(countries([line(41.0, 29.0, 41.0, 29.2), [52.5, 13.4]], [.init(from: 0, to: 60, lat: 52.5, lon: 13.4)]) == ["TR"])
    }

    /// Uçakta pencere kenarında konum gelir: üstünden geçilen iller ve ülkeler sayılmaz.
    @Test func flownOverIsNotVisited() {
        let day = [track(line(41.0, 29.0, 41.0, 29.1), from: base, speed: 15),
                   track(curve(line(41.0, 29.1, 48.4, 11.8, 400)), from: base + 7200, speed: 230, gap: .signal),
                   track(line(48.4, 11.8, 48.4, 11.9), from: base + 20_000, speed: 15, gap: .signal)]
        let s = summary(day), d = day.simpleLines(flights: s.trips.filter { $0.mode == .flight }.map { ($0.from, $0.to) })
        #expect(s.trips.contains { $0.mode == .flight } && !d.air.isEmpty)
        #expect(!s.districts.contains { $0.hasSuffix("Tekirdağ") || $0.hasSuffix("Edirne") || $0.hasSuffix("Kırklareli") }, "\(s.districts)")
        let ground = d.lines.enumerated().filter { !d.air.contains($0.offset) }.map(\.element)
        #expect(countries(ground, s.stays) == ["TR", "DE"])
        // Eski hesap: bütün çizgiler.
        #expect(countries(d.lines).count > 4)
    }

    /// Uçuş yoksa çizgi eskisiyle aynıdır; bölününce de hiçbir nokta kaybolmaz.
    @Test func splittingKeepsTheLine() {
        let s = [track(line(41, 29, 41.2, 29.3), from: base, speed: 15), Segment(gap: .signal, points: [])]
        #expect(s.simpleLines(flights: []).lines == s.simpleLines())
        let t = s[0].points, cut = s.simpleLines(flights: [(t[10].t, t[20].t)])
        #expect(cut.air == [1] && cut.lines.count == 3)
        #expect(cut.lines[0].suffix(2) == cut.lines[1].prefix(2) && cut.lines[1].suffix(2) == cut.lines[2].prefix(2))
    }

    /// Uydu yanıltılıyor: telefon yarım saat başka ülkede görünüp dönüyor.
    @Test func spoofedCountryIsDropped() {
        let day = [track(line(41.0, 29.0, 41.0, 29.2), from: base, speed: 15), track(line(45.0, 34.0, 45.0, 34.1), from: base + 1500, speed: 15, gap: .flight),
                   track(line(41.0, 29.21, 41.0, 29.4), from: base + 2300, speed: 15, gap: .flight)]
        let s = day.sane()
        #expect(s.count == 2 && s[1].gap == .signal)
        #expect(!summary(s).trips.contains { $0.mode == .flight })
        // Gerçek uçuş kalır.
        let real = [day[0], track(line(48.4, 11.8, 48.4, 11.9), from: base + 12_000, speed: 15, gap: .flight), track(line(41.0, 29.21, 41.0, 29.4), from: base + 40_000, speed: 15, gap: .flight)]
        #expect(real.sane() == real)
    }

    /// Aynısı motorun kendisiyle: konum birkaç dakika çok uzakta gelir.
    @Test func engineTrackSurvivesSpoofing() {
        var e = Engine(), t = base
        func fix(_ la: Double, _ lo: Double) { e.handle(.fix(Fix(t: t, lat: la, lon: lo, acc: 5, alt: nil, altAcc: nil, speed: 15, speedAcc: 1))); t += 1 }
        e.handle(.motion(t: t, kind: .automotive, since: t))
        for i in 0..<900 { fix(41, 29 + Double(i) * 0.00018) }
        for i in 0..<300 { fix(45, 34 + Double(i) * 0.00018) }
        for i in 900..<1800 { fix(41, 29 + Double(i + 300) * 0.00018) }
        let raw = e.snapshot(), s = raw.sane()
        #expect(raw.flatMap(\.points).contains { $0.lat > 44 })
        #expect(!s.flatMap(\.points).contains { $0.lat > 44 })
        #expect(!DayFlow.items(s).contains { $0.kind == .trip(.flight) })
    }

    /// İlçe sınırına değmek yetmez; beş dakika durmak yeter.
    @Test func borderTouchIsNotAVisit() {
        let d = DayTests.districts
        func names(_ p: [(Double, Double, Double)]) -> Set<String> { var t = RegionTally(d); for x in p { t.add(x.1, x.2, x.0) }; return t.names }
        var home: [(Double, Double, Double)] = []
        for i in 0..<30 { home.append((base + Double(i) * 60, 40.99, 29.03 + Double(i) * 0.0004)) }
        let later = home.map { ($0.0 + 2000, $0.1, $0.2) }, one = [(base + 1900, 39.92, 32.85)], stay = [(base + 9000, 39.92, 32.85), (base + 9400, 39.92, 32.85)]
        #expect(names(home + one + later) == ["Kadıköy, İstanbul"])
        #expect(names(home + stay) == ["Kadıköy, İstanbul", "Çankaya, Ankara"])
        // Birkaç metrelik kayıt da bir yerdedir.
        #expect(names([(base, 39.92, 32.85), (base + 5, 39.92, 32.85)]) == ["Çankaya, Ankara"])
    }

    /// Saati olmayan dosya önceden çizilmiş rota olabilir; gelecekteki kayıt da kanıt değildir.
    @Test func plannedRouteProvesNothing() {
        let l = line(52.4, 13.2, 52.6, 13.6), plan = gpx(stride(from: 0, to: l.count, by: 2).map { (nil, l[$0], l[$0 + 1]) }).record(id: "rota.gpx", districts: DayTests.districts, timeZone: utc)
        #expect(!plan.proves && plan.distance > 10_000)
        let none = [DaySummary]()
        #expect(Passport(days: none, records: [plan], timeZone: utc).ground == 0)
        #expect(First.districts(days: none, records: [plan], timeZone: utc).isEmpty)
        #expect(SpotVisit.list(Spot(lat: 52.5, lon: 13.4, radius: 2000), days: none, lines: [:], records: [plan], timeZone: utc).isEmpty)
        var later = plan
        later.start = Date().timeIntervalSince1970 + 30 * 86_400
        #expect(!later.proves)
    }

    /// Uçuşun altındaki şehre "buraya gelmiştiniz" denmez.
    @Test func archiveFlightIsNotAVisitedSpot() {
        let l = line(41.0, 29.0, 48.4, 11.8, 600)
        var p: [(t: Double?, la: Double, lo: Double)] = [], t = base
        for i in stride(from: 0, to: l.count, by: 2) { if i > 0 { t += meters(l[i - 2], l[i - 1], l[i], l[i + 1]) / 230 }; p.append((t, l[i], l[i + 1])) }
        let r = gpx(p).record(id: "ucus.gpx", districts: DayTests.districts, timeZone: utc), mid = Spot(lat: l[600], lon: l[601], radius: 2000)
        #expect(r.air != nil && r.districts.count <= 1, "\(r.districts)")
        #expect(SpotVisit.list(mid, days: [], lines: [:], records: [r], timeZone: utc).isEmpty)
        #expect(!countries(Array(r.ground)).contains("RO") && !countries(Array(r.ground)).contains("RS"))
    }

    /// Başkasının gönderdiği tek fotoğraf ülke eklemez.
    @Test func onePhotoIsNotATrip() {
        func build(_ p: [(Double, Double, Double)]) -> [PhotoDay] { PhotoDay.proven(PhotoDay.build(p.map { PhotoPoint(t: base + $0.0, lat: $0.1, lon: $0.2) }, districts: DayTests.districts, countries: Self.world, timeZone: utc)) }
        #expect(build([(0, 52.5, 13.4)]).isEmpty)
        #expect(build([(0, 52.5, 13.4), (60, 52.51, 13.4)]).isEmpty)
        #expect(build([(0, 52.5, 13.4), (4000, 52.51, 13.4)]).flatMap(\.countries) == ["DE"])
        #expect(build([(0, 52.5, 13.4), (259_200, 39.92, 32.85), (260_100, 39.92, 32.85)]).flatMap(\.districts) == ["Çankaya, Ankara"])
    }
}
