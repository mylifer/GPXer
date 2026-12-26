import Foundation
import Testing
@testable import TrackerCore

struct DayRulerTests {
    private let midnight = 1_700_006_400.0, utc = TimeZone(identifier: "UTC")!

    /// (dakika, dakika, tür) → satır
    private func items(_ x: [(Double, Double, DayItem.Kind)]) -> [DayItem] {
        x.map { DayItem(kind: $0.2, from: midnight + $0.0 * 60, to: midnight + $0.1 * 60, start: (41, 29), end: (41, 29), distance: 0) }
    }

    private func check(_ r: DayRuler, _ i: [DayItem], unit: Double = 24) {
        #expect(r.marks.count == i.count)
        var bottom = -1e9
        for m in r.marks {
            #expect(m.top >= 0 && m.height >= 0 && m.top + m.height <= r.height + 0.01)
            if i[m.index].kind == .stay { #expect(m.label != nil) }
            guard let l = m.label else { continue }
            // Yazılar ne üst üste biner ne taşar.
            #expect(l - bottom >= unit - 0.01 && l >= unit / 2 - 0.01 && l <= r.height - unit / 2 + 0.01)
            bottom = l
        }
        for (a, b) in zip(r.hours, r.hours.dropFirst()) { #expect(b.y > a.y) }
    }

    @Test func plainDay() {
        let i = items([(0, 490, .stay), (490, 532, .trip(.vehicle)), (532, 744, .stay), (744, 753, .trip(.foot)), (753, 800, .stay), (800, 810, .trip(.foot)),
                       (810, 1085, .stay), (1085, 1111, .trip(.ferry)), (1111, 1210, .stay), (1210, 1248, .trip(.vehicle)), (1248, 1440, .stay)])
        let r = DayRuler(i, timeZone: utc)
        check(r, i)
        #expect(r.hours.map(\.hour) == Array(8...21))
        // Kısa yürüyüşün yazısı yoktur, uzun yolculuğunki vardır.
        #expect(r.marks[3].label == nil && r.marks[1].label != nil)
        // Uzun süren uzundur; gece kısaltılır.
        #expect(r.marks[6].height > r.marks[2].height && r.marks[0].height < 50)
        #expect(r.height < 750)
    }

    @Test func dayJustStarted() {
        // Gün yeni başladı: süren kısa yolculuğun yazısı da görünür.
        let one = items([(520, 524, .trip(.vehicle))]), a = DayRuler(one, timeZone: utc)
        check(a, one)
        #expect(a.marks[0].label != nil && a.height >= 24)
        let two = items([(0, 520, .stay), (520, 523, .trip(.foot))]), b = DayRuler(two, timeZone: utc)
        check(b, two)
        #expect(b.marks[1].label != nil)
    }

    @Test func crowdedDay() {
        var x: [(Double, Double, DayItem.Kind)] = [(0, 480, .stay)]
        for k in 0..<20 { let a = 480 + Double(k) * 12; x += [(a, a + 5, .trip(.vehicle)), (a + 5, a + 12, .stay)] }
        let i = items(x)
        check(DayRuler(i, timeZone: utc), i)
        check(DayRuler(i, unit: 60, timeZone: utc), i, unit: 60)
    }

    @Test func quietAndOddDays() {
        #expect(DayRuler([], timeZone: utc).marks.isEmpty)
        let still = items([(0, 1440, .stay)])
        check(DayRuler(still, timeZone: utc), still)
        #expect(DayRuler(still, timeZone: utc).hours.isEmpty)
        // Gece yarısı yolda, sonunda kayıt yok; sıfır süreli duruş.
        let odd = items([(0, 60, .trip(.vehicle)), (60, 60, .stay), (60, 200, .gap(.signal))])
        check(DayRuler(odd, timeZone: utc), odd)
        let short = items([(100, 100, .stay), (100, 101, .trip(.foot))])
        check(DayRuler(short, timeZone: utc), short)
        // Saat dilimi yarım saat kayık olsa da çizgiler tam saatte.
        #expect(DayRuler(odd, timeZone: TimeZone(secondsFromGMT: 19_800)!).hours.first?.hour == 6)
    }
}
