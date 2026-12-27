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
        for n in 0..<d.count { #expect(PackedLines.unpack(d.prefix(n)) == nil) }
        #expect(PackedLines.unpack(d + [0]) == nil)
        #expect(PackedLines.unpack(Data([255, 255, 255, 255, 255, 255, 255, 255, 255, 1])) == nil)
    }
}
