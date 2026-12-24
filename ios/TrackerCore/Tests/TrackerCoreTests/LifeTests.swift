import XCTest
@testable import TrackerCore

final class LifeTests: XCTestCase {
    func testCurrentTrip() throws {
        var s = Simulator(seed: 5)
        s.motion(.stationary); s.go(1800)
        XCTAssertNil(CurrentTrip(s.track))
        XCTAssertNil(CurrentTrip([]))
        let left = s.t
        s.motion(.automotive); s.go(600, vx: 12)
        var c = try XCTUnwrap(CurrentTrip(s.track))
        XCTAssertEqual(c.start, left, accuracy: 60)
        XCTAssertEqual(c.meters, 7200, accuracy: 250)
        // Işıkta beklemek yolculuğu bölmez.
        s.go(120); s.go(300, vx: 12)
        c = try XCTUnwrap(CurrentTrip(s.track))
        XCTAssertEqual(c.start, left, accuracy: 60)
        XCTAssertEqual(c.meters, 10_800, accuracy: 350)
        // Uzun duruş bitirir, sonraki yolculuk sıfırdan başlar.
        s.motion(.stationary); s.go(1500)
        XCTAssertNil(CurrentTrip(s.track))
        let again = s.t
        s.motion(.automotive); s.go(300, vx: 12)
        c = try XCTUnwrap(CurrentTrip(s.track))
        XCTAssertEqual(c.start, again, accuracy: 60)
        XCTAssertEqual(c.meters, 3600, accuracy: 250)
    }

    func testSimpleLines() {
        var s = Simulator(seed: 6)
        s.motion(.stationary); s.go(600); s.motion(.automotive); s.go(900, vx: 15)
        let lines = s.track.simpleLines()
        XCTAssertFalse(lines.isEmpty)
        XCTAssertTrue(lines.allSatisfy { $0.count >= 4 && $0.count % 2 == 0 })
        XCTAssertLessThan(lines.map(\.count).reduce(0, +), 80)
        XCTAssertEqual([Segment]().simpleLines(), [])
    }

    func testDayIndex() {
        let tz = TimeZone(secondsFromGMT: 3 * 3600)!
        // 2019-05-12 00.00 (+03)
        let d = 1_557_608_400.0
        func rec(_ id: String, _ a: Double?, _ b: Double?) -> ArchiveRecord { ArchiveRecord(id: id, name: id, start: a, end: b, distance: 0, lines: [], districts: []) }
        let i = DayIndex.build([
            rec("aksam", d + 80_000, d + 82_000), rec("sabah", d + 30_000, d + 40_000),
            rec("gece", d + 82_800, d + 90_000), rec("tam", d + 1000, d + 86_400),
            rec("uc", d - 3 * 86_400, d - 86_400 + 5), rec("tarihsiz", nil, nil), rec("an", d + 5 * 86_400, nil),
            rec("bozuk", 0, d),
        ], timeZone: tz)
        XCTAssertEqual(i["2019-05-12"], ["tam", "sabah", "aksam", "gece"])
        XCTAssertEqual(i["2019-05-13"], ["gece"])
        XCTAssertEqual(["2019-05-08", "2019-05-09", "2019-05-10", "2019-05-11"].map { i[$0] ?? [] }, [[], ["uc"], ["uc"], ["uc"]])
        XCTAssertEqual(i["2019-05-17"], ["an"])
        XCTAssertEqual(i["1970-01-01"], ["bozuk"])
        XCTAssertEqual(i.count, 7)
        XCTAssertEqual(DayIndex.name(DateComponents(year: 2024, month: 2, day: 9)), "2024-02-09")
    }

    func testSharedFolderStep() {
        XCTAssertEqual(SharedFolderStep.missing(phoneFolder: [], copies: false), .desktop)
        XCTAssertEqual(SharedFolderStep.missing(phoneFolder: ["telefon.veri", ".telefon.veri.icloud"], copies: false), .desktop)
        XCTAssertEqual(SharedFolderStep.missing(phoneFolder: ["telefon.veri", ".masaustu-1.veri.icloud"], copies: false), .tracks)
        XCTAssertNil(SharedFolderStep.missing(phoneFolder: [], copies: true))
    }
}
