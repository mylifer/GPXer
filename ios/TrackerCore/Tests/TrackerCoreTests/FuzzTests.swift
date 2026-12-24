import Foundation
import XCTest
@testable import TrackerCore

/// Rastgele günler, düzeltmeler ve eşitlemelerle değişmez kuralları sınar.
final class FuzzTests: XCTestCase {
    private func randomTrack(_ r: inout Rng) -> [Segment] {
        var out: [Segment] = [], t = 0.0, la = 41.0, lo = 29.0
        func pt(_ role: TrackPoint.Role, _ m: MotionKind) -> TrackPoint { TrackPoint(t: t, lat: la, lon: lo, ele: nil, acc: 5, motion: m, role: role) }
        for k in 0..<Int.random(in: 1...4, using: &r) {
            var p: [TrackPoint] = []
            for _ in 0..<Int.random(in: 1...5, using: &r) {
                if Bool.random(using: &r) {
                    p.append(pt(.arrive, .stationary))
                    t += Double.random(in: 1...9000, using: &r).rounded()
                    p.append(pt(.depart, .stationary))
                }
                let m = [MotionKind.walking, .automotive, .unknown, .cycling].randomElement(using: &r)!
                for _ in 0..<Int.random(in: 0...30, using: &r) {
                    t += Double.random(in: 1...30, using: &r).rounded()
                    la += Double.random(in: -0.002...0.002, using: &r); lo += Double.random(in: -0.002...0.002, using: &r)
                    p.append(pt(.move, m))
                }
            }
            if !p.isEmpty { out.append(Segment(gap: k == 0 ? nil : [.signal, .app, .flight].randomElement(using: &r)!, points: p)) }
            t += Double.random(in: 1...4000, using: &r).rounded()
        }
        return out
    }

    private func check(_ s: [Segment], _ note: String) {
        let t = s.flatMap(\.points).map(\.t)
        XCTAssertEqual(t, t.sorted(), "zaman sırası: \(note)")
        XCTAssertFalse(s.contains { $0.points.isEmpty }, "boş parça: \(note)")
        let i = DayFlow.items(s)
        XCTAssertEqual(Set(i.map(\.id)).count, i.count, "aynı kimlikli satırlar: \(note)")
        for (a, b) in zip(i, i.dropFirst()) { XCTAssertLessThanOrEqual(a.to, b.from, note) }
        for x in i { XCTAssertLessThanOrEqual(x.from, x.to, note) }
        _ = PeriodStats([DaySummary(day: "", items: i, track: s, districts: nil)])
    }

    func testEditsKeepOrder() {
        for seed in 0..<3000 {
            var r = Rng(s: UInt64(seed)), track = randomTrack(&r)
            check(track, "ham \(seed)")
            guard let end = track.last?.points.last?.t else { continue }
            for k in 0..<4 {
                let items = DayFlow.items(track)
                guard !items.isEmpty else { break }
                // Çoğu arayüzden (satır sınırları), kimi yeniden hesaplanmış izde kaymış sınırlarla.
                let a = items.randomElement(using: &r)!, exact = Int.random(in: 0..<3, using: &r) > 0
                let from = exact ? a.from : Double.random(in: -50...end, using: &r), to = exact ? a.to : from + Double.random(in: 0...6000, using: &r)
                let stay = Bool.random(using: &r)
                let e = TrackEdit(from: from, to: to, lat: stay ? 41 : nil, lon: stay ? 29 : nil, made: Double(k))
                let new = [e].apply(track)
                check(new, "tohum \(seed) adım \(k) \(e.isRemoval ? "sil" : "duruş") \(from)–\(to)")
                // Aralığın dışındaki hareket noktaları olduğu gibi kalır.
                func outside(_ s: [Segment]) -> [TrackPoint] { s.flatMap(\.points).filter { $0.t < from || $0.t > to } }
                XCTAssertEqual(outside(new), outside(track), "dışarısı değişti \(seed)/\(k)")
                if e.isRemoval { XCTAssertFalse(new.flatMap(\.points).contains { $0.t > from && $0.t < to }, "içerisi kaldı \(seed)/\(k)") }
                if case let c = GPX.clip(new, from: end * 0.3, to: end * 0.6), !c.isEmpty { check(c, "kırpma \(seed)/\(k)") }
                track = new
            }
        }
    }

    /// Üç cihaz, bozuk saatler, rastgele sıra: herkes aynı sonuca varır.
    func testSyncConverges() {
        for seed in 0..<400 {
            var r = Rng(s: UInt64(seed) &+ 9_000_000)
            var known = [[String: NamedPlace]](repeating: [:], count: 3), state = [[String: Stamped<NamedPlace>]](repeating: [:], count: 3)
            var file = state
            let skew: [Int64] = [0, -5_000_000, 5_000_000]
            func sync(_ d: Int, _ now: Int64) {
                SharedDoc.stamp(&state[d], known[d], now: now + skew[d])
                for o in 0..<3 where o != d { SharedDoc.merge(&state[d], file[o]) }
                known[d] = SharedDoc.live(state[d])
                file[d] = state[d]
            }
            for step in 0..<40 {
                let d = Int.random(in: 0..<3, using: &r), id = "p\(Int.random(in: 0..<4, using: &r))"
                if Int.random(in: 0..<3, using: &r) == 0 { known[d][id] = nil } else { known[d][id] = NamedPlace(id: id, name: "ad\(step)", lat: 41, lon: 29) }
                if Bool.random(using: &r) { sync(d, Int64(step) * 1000) }
            }
            for k in 0..<3 { for d in 0..<3 { sync(d, 100_000 + Int64(k)) } }
            XCTAssertEqual(state[0], state[1]); XCTAssertEqual(state[1], state[2])
            let before = state
            for d in 0..<3 { sync(d, 200_000) }
            XCTAssertEqual(state, before, "değişiklik yokken yazılıyor")
        }
    }

    /// Başladığı yerde biten rotada titreyen ilk ölçümler "vardınız" dememeli.
    func testLoopRouteDoesNotEndAtStart() {
        var wrong = 0
        for (k, size) in [100.0, 150, 250, 600, 1500].enumerated() {
            let c = cos(41 * Double.pi / 180), m = 1 / 111_195.0
            // Kare tur: başlangıca dik yönden döner.
            let line = [(0.0, 0.0), (size, 0), (size, size), (0, size), (0, 0)].map { (lat: 41 + $0.0 * m, lon: 29 + $0.1 * m / c) }
            for seed in 0..<100 {
                var r = Rng(s: UInt64(seed + 1000 * k)), f = RouteFollower(line: line)!
                for t in 0..<20 where f.update(t: Double(t), lat: 41 + r.normal() * 8 * m, lon: 29 + r.normal() * 8 * m / c, acc: 10).arrived { wrong += 1; break }
                // Turu tamamlayınca varılır.
                var last = f.update(t: 30, lat: 41, lon: 29, acc: 10), t = 30.0
                for (a, b) in zip(line, line.dropFirst()) {
                    for q in 1...20 { t += 5; let u = Double(q) / 20; last = f.update(t: t, lat: a.lat + (b.lat - a.lat) * u, lon: a.lon + (b.lon - a.lon) * u, acc: 10) }
                }
                XCTAssertTrue(last.arrived, "tur \(size) m bitmedi")
            }
        }
        XCTAssertEqual(wrong, 0, "başta 'vardınız' denen tur")
    }

    /// Yedekteki günlük eskiyse telefondaki günlüğün satır sırası değişmez.
    func testBackupKeepsOrder() {
        let log = [RawEvent.motion(t: 10, kind: .walking, since: 5), .tick(t: 8, battery: nil), .tick(t: 12, battery: nil)].map(RawLog.encode)
        let full = log.joined(separator: "\n") + "\n", old = log.prefix(2).joined(separator: "\n") + "\n"
        XCTAssertEqual(BackupMerge.raw(full, old), full)
        XCTAssertEqual(BackupMerge.raw(old, full), full)
    }
}

final class TransferTests: XCTestCase {
    private let h = 3600.0
    /// Yerel gün: `offset` saat dilimindeki sınırları.
    private func local(_ day: Int, _ offset: Double) -> (from: Double, to: Double) {
        let from = Double(day) * 86_400 - offset * h
        return (from, from + 86_400)
    }
    private func name(_ day: Int) -> String { "2026-02-\(day < 10 ? "0" : "")\(day)" }

    /// Hangi yöne gidilirse gidilsin her an tam bir günün dosyasındadır.
    func testTravelLeavesNoGapAndNoOverlap() {
        for seed in 1...200 {
            var g = Rng(s: UInt64(seed)), offset = 3.0, log = SentDays()
            for d in 2...25 {
                let r = local(d, offset)
                log.mark(name(d), log.span(name(d), from: r.from, to: r.to))
                if Double.random(in: 0...1, using: &g) < 0.3 { offset = Double(Int.random(in: -11...13, using: &g)) }
            }
            let spans = log.days.sorted { $0.key < $1.key }.map(\.value)
            for (a, b) in zip(spans, spans.dropFirst()) { XCTAssertTrue(a.to == b.from && b.to >= b.from) }
        }
    }

    func testRewriteKeepsBoundsAndIdleDaysStayOut() throws {
        var log = SentDays()
        let ist = local(5, 3), ny = local(5, -5)
        log.mark(name(5), log.span(name(5), from: ist.from, to: ist.to))
        XCTAssertTrue(!log.needs(name(5)))
        XCTAssertTrue(log.touch(from: ist.from + 10, to: ist.from + 20) && log.needs(name(5)))
        let again = log.span(name(5), from: ny.from, to: ny.to)
        XCTAssertTrue(again.from == ist.from && again.to == ist.to && again.stale == nil)
        // Kayıtsız iki günden sonra boş günler doldurulmaz.
        let later = local(8, 3)
        XCTAssertTrue(log.span(name(8), from: later.from, to: later.to).from == later.from)
        // Batıda, kapanmış günün adını taşıyan saat sonraki dosyadadır.
        let day = { (t: Double) in self.name(Int(((t - 5 * self.h) / 86_400).rounded(.down))) }
        XCTAssertTrue(log.day(of: ist.to + h, name: day) == name(6))
        XCTAssertTrue(log.day(of: ist.from + h, name: day) == name(5))
        // Eski liste (yalnızca adlar) okunur.
        var old = try JSONDecoder().decode(SentDays.self, from: Data("[\"\(name(5))\"]".utf8))
        old.fill { _ in ist }
        XCTAssertTrue(old.days[name(5)]?.to == ist.to)
        XCTAssertEqual(try JSONDecoder().decode(SentDays.self, from: JSONEncoder().encode(log)), log)
    }

    /// Yedekten dönen telefon, bilgisayardaki yeni değişikliği ezmez.
    func testFirstSyncKeepsNewerValues() {
        var state = ["a": Stamped<Int>(v: 2, t: 50), "b": Stamped<Int>(v: nil, t: 60)]
        SharedDoc.adopt(&state, ["a": 1, "b": 1, "c": 1], now: 999)
        XCTAssertTrue(state == ["a": Stamped(v: 2, t: 50), "b": Stamped(v: nil, t: 60), "c": Stamped(v: 1, t: 999)])
    }
}
