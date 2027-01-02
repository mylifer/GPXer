import Testing
@testable import TrackerCore

/// Saat Kaydırıcısı'nın ekseni (uydurma günler).
struct ScrubScaleTests {
    private func item(_ kind: DayItem.Kind, _ from: Double, _ to: Double) -> DayItem {
        DayItem(kind: kind, from: from * 60, to: to * 60, start: (40, 30), end: (40.1, 30.1), distance: 1000)
    }
    /// Gece 3.47'de ve akşam 18.35'te çeyrek saatlik iki yolculuk.
    private var short: [DayItem] { [item(.stay, 0, 227), item(.trip(.vehicle), 227, 242), item(.stay, 242, 1115), item(.trip(.foot), 1115, 1130), item(.stay, 1130, 1440)] }

    @Test func shortTripsGetRoom() throws {
        let s = try #require(ScrubScale(short, width: 330))
        #expect(s.slots.count == 5)
        // Gerçek saatle 3,4 punto olurdu.
        #expect(s.slots.filter(\.trip).allSatisfy { $0.width > 140 })
        #expect(s.slots.filter { !$0.trip }.allSatisfy { $0.width == 12 })
        #expect(abs(s.slots[4].x + s.slots[4].width - 330) < 0.001)
    }

    @Test func timeAndPlaceAgree() throws {
        let s = try #require(ScrubScale(short, width: 330))
        for x in stride(from: 0.0, through: 330, by: 1) {
            let t = s.time(at: x)
            #expect(abs(s.x(at: t) - x) <= 2.001, "\(x)")
            #expect(t >= s.time(at: max(0, x - 1)), "saat geri gitti: \(x)")
        }
        #expect(s.time(at: -20) == 0)
        #expect(s.time(at: 999) == 1440 * 60)
    }

    @Test func longTripDoesNotCrushShortOnes() throws {
        let day = [item(.trip(.vehicle), 0, 600), item(.stay, 600, 700), item(.trip(.foot), 700, 702), item(.stay, 702, 800), item(.trip(.vehicle), 800, 820)]
        let w = try #require(ScrubScale(day, width: 330)).slots.filter(\.trip).map(\.width)
        #expect(w[1] == 30)
        #expect(w[0] > w[2] && w[2] >= 30)
    }

    @Test func crowdedDayStillFits() throws {
        var day: [DayItem] = []
        for i in 0..<24 { day += [item(.trip(.foot), Double(i) * 60, Double(i) * 60 + 20), item(.stay, Double(i) * 60 + 20, Double(i) * 60 + 60)] }
        let s = try #require(ScrubScale(day, width: 330)), last = s.slots[47]
        #expect(abs(last.x + last.width - 330) < 0.001)
        #expect(s.slots.allSatisfy { $0.width > 2 })
    }

    @Test func oneTripFillsTheWidth() throws {
        let day = short, s = try #require(ScrubScale(day, width: 330, only: day[1].id))
        #expect(s.slots.count == 1 && s.slots[0].index == 1)
        #expect(s.time(at: 165) == 234.5 * 60)
        #expect(s.x(at: 0) == 0 && s.x(at: 1e9) == 330)
        // Duruş büyütülmez; silinen yolculuk da kalmaz.
        #expect(ScrubScale(day, width: 330, only: day[0].id) == nil)
        #expect(ScrubScale(day, width: 330, only: "yok") == nil)
    }

    @Test func nothingToWatch() {
        #expect(ScrubScale([item(.stay, 0, 1440)], width: 330) == nil)
        #expect(ScrubScale(short, width: 0) == nil)
        #expect(ScrubScale([item(.trip(.vehicle), 5, 5)], width: 330) == nil)
    }
}
