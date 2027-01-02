import Foundation
import Testing
@testable import TrackerCore

struct PackedLinesTests {
    private func r(_ v: Double) -> Double { (v * 1e5).rounded() / 1e5 }

    @Test func nothingMoves() throws {
        var g = SystemRandomNumberGenerator()
        var parts: [[Double]] = [[], [-90, -180, 90, 180], [0, 0], [r(-33.4), r(151.2), r(-33.41), r(151.19)]]
        for _ in 0..<50 { parts.append((0..<400).map { r(.random(in: $0 % 2 == 0 ? -84...84 : -180...180, using: &g)) }) }
        let d = try JSONEncoder().encode(PackedLines(parts))
        #expect(try JSONDecoder().decode(PackedLines.self, from: d).parts == parts)
    }

    @Test func oldFilesAreStillRead() throws {
        let old = #"{"id":"a","name":"A","start":1,"end":2,"distance":3,"lines":[[41.1,29.2,41.2,29.3]],"districts":["X"],"rule":3}"#
        let x = try JSONDecoder().decode(ArchiveRecord.self, from: Data(old.utf8))
        #expect(x == ArchiveRecord(id: "a", name: "A", start: 1, end: 2, distance: 3, lines: [[41.1, 29.2, 41.2, 29.3]], districts: ["X"], rule: 3))
        let full = ArchiveRecord(id: "b", name: "B", start: nil, end: nil, distance: 5, lines: [[41.1, 29.2], [40, 30.5]], districts: [], days: ["2020-01-01": 5], air: 7, rule: 3)
        #expect(try JSONDecoder().decode(ArchiveRecord.self, from: JSONEncoder().encode(full)) == full)
    }

    /// Yuvarlanmamış nokta olduğu gibi yazılır, kaymaz.
    @Test func unroundedNumbersStay() throws {
        let p = PackedLines([[41.123456789, 29.0]])
        #expect(PackedLines.pack(p.parts) == nil)
        #expect(try JSONDecoder().decode(PackedLines.self, from: JSONEncoder().encode(p)) == p)
    }

    @Test func brokenDataIsRefused() throws {
        let d = try #require(PackedLines.pack([[41.1, 29.2, 41.2, 29.3]]))
        for n in 0..<d.count { #expect(PackedLines(bytes: Array(d.prefix(n))) == nil) }
        #expect(PackedLines(bytes: d + [0]) == nil)
        #expect(PackedLines(bytes: [255, 255, 255, 255, 255, 255, 255, 255, 255, 1]) == nil)
    }

    /// Bellekteki sıkı hâl de açığıyla aynı okunur, sayıları bilinir.
    @Test func partsAreReadOneByOne() {
        let parts = [[41.1, 29.2, 41.2, 29.3], [], [40.5, 30.1, 40.6, 30.2, 40.7, 30.3]], p = PackedLines(parts), o = PackedLines(open: parts)
        #expect(Array(p) == parts && Array(o) == parts && p == o)
        #expect(p.count == 3 && p.values == 10 && o.count == 3 && o.values == 10)
        #expect(p != PackedLines([[41.1, 29.2, 41.2, 29.3], [], [40.5, 30.1, 40.6, 30.2, 40.7, 30.4]]))
        #expect(PackedLines([]).isEmpty && Array(PackedLines([])).isEmpty)
    }

    @Test func tracksKeepOrderAndCount() {
        let a = ArchiveRecord(id: "a", name: "A", start: nil, end: nil, distance: 0, lines: [[41.1, 29.2, 41.2, 29.3]], districts: [])
        let b = ArchiveRecord(id: "b", name: "B", start: nil, end: nil, distance: 0, lines: [[40, 30], [40.5, 30.1, 40.6, 30.2]], districts: [])
        var t = Tracks([a, b])
        t += [[39.123456789, 28.5]]
        #expect(Array(t) == a.lines + b.lines + [[39.123456789, 28.5]])
        #expect(t.count == 4 && t.values == 12 && !t.isEmpty && Tracks().isEmpty)
        let some = t.only { $0.count > 2 }
        #expect(Array(some) == [[41.1, 29.2, 41.2, 29.3], [40.5, 30.1, 40.6, 30.2]] && some.count == 2 && some.values == 8)
    }
}
