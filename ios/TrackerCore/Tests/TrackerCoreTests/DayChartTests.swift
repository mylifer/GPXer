import Foundation
import Testing
@testable import TrackerCore

@Suite struct DayChartTests {
    private let midnight = 1_800_000_000.0 - 1_800_000_000.0.truncatingRemainder(dividingBy: 86_400)
    private let utc = TimeZone(identifier: "UTC")!

    /// Saat `from`'da başlayıp `v` m/sn ile `minutes` dakika doğuya giden parça.
    private func leg(_ from: Double, minutes: Int, v: Double, motion: MotionKind, x0: Double = 0) -> Segment {
        let k = 111_195.0 * cos(41 * Double.pi / 180)
        let start = midnight + from * 3600
        let points = (0...(minutes * 6)).map { (i: Int) -> TrackPoint in
            let dt = Double(i) * 10
            let x: Double = x0 + dt * v
            return TrackPoint(t: start + dt, lat: 41, lon: 29 + x / k, ele: nil, acc: 5, motion: motion, role: .move, hr: nil)
        }
        return Segment(gap: nil, points: points)
    }

    private func chart(_ s: [Segment], now: Double, usual: [Int]? = nil) -> DayChart {
        DayChart(today: s, items: DayFlow.items(s), midnight: midnight, now: midnight + now * 3600, usual: usual)
    }

    @Test func hoursAndModes() {
        // 8:10'da 20 dk yürüyüş, 9:30'dan 10:30'a araç.
        let s = [leg(8 + 1 / 6.0, minutes: 20, v: 1.5, motion: .walking), leg(9.5, minutes: 60, v: 10, motion: .automotive, x0: 1800)]
        let c = chart(s, now: 11)
        #expect(c.first == 6 && c.now == 11)
        #expect(c.bars.map(\.hour) == [8, 9, 10])
        #expect(c.bars.map(\.mode) == [.foot, .vehicle, .vehicle])
        #expect(abs(c.bars[0].meters - 1800) < 20 && abs(c.bars[1].meters - 18_000) < 120)
        // Çizgi hiç inmez ve günün toplamında biter.
        #expect(zip(c.line, c.line.dropFirst()).allSatisfy { $0 <= $1 })
        #expect(c.line.count == 21 && abs(Double(c.line.last!) - s.distance) < 2)
    }

    @Test func earlyDayStartsAtMidnight() {
        #expect(chart([leg(4, minutes: 10, v: 10, motion: .automotive)], now: 12).first == 0)
        #expect(chart([], now: 3).first == 0)
        let empty = chart([], now: 12)
        #expect(empty.first == 6 && empty.bars.isEmpty && empty.line.allSatisfy { $0 == 0 } && empty.difference == nil)
        // Gün sınırları: çökmemeli.
        #expect(chart([], now: 0).line == [0, 0] && chart([], now: 25).now == 24 && chart([], now: 6).line == [0, 0])
    }

    private func day(_ n: Int, _ mode: TravelMode, meters: Double) -> DaySummary {
        let name = "2026-03-" + (n < 10 ? "0\(n)" : "\(n)")
        var cal = Calendar(identifier: .gregorian)
        cal.timeZone = utc
        let start = cal.date(from: DateComponents(year: 2026, month: 3, day: n))!.timeIntervalSince1970
        var d = DaySummary(day: name, items: [], track: [], districts: nil)
        d.trips = [.init(mode: mode, from: start + 8 * 3600, to: start + 10 * 3600, meters: meters)]
        return d
    }

    @Test func usualDay() {
        let days = (1...6).reversed().map { day($0, .vehicle, meters: 10_000) }
        #expect(DayChart.usual(days.prefix(4), before: "2026-03-20", timeZone: utc) == nil)
        let u = DayChart.usual(days + [day(9, .flight, meters: 2_000_000)], before: "2026-03-20", timeZone: utc)!
        #expect(u[8] == 0 && u[9] == 5000 && u[10] == 10_000 && u[24] == 10_000)
        // Bugünün kendisi ortalamaya girmez.
        #expect(DayChart.usual(days, before: "2026-03-06", timeZone: utc) != nil && DayChart.usual(days, before: "2026-03-05", timeZone: utc) == nil)
        let c = chart([leg(8, minutes: 60, v: 2, motion: .walking)], now: 9.5, usual: u)
        #expect(abs(c.difference! - (7200 - 7500)) < 20)
    }

    /// ActivityKit durumu 4 KB'ı geçerse güncelleme sessizce düşer.
    @Test func fitsActivityLimit() throws {
        var c = DayChart(first: 0, now: 24, bars: [], line: [Int](repeating: 1_234_567, count: 97), usual: [Int](repeating: 123_456, count: 25))
        c.bars = (0..<24).flatMap { h in [DayChart.Bar(hour: h, mode: .vehicle, meters: 123_456), .init(hour: h, mode: .flight, meters: 123_456)] }
        #expect(try JSONEncoder().encode(c).count < 3600)
    }
}
