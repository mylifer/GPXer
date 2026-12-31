import Foundation
import Testing
@testable import TrackerCore

/// Uyduyu hiç görmeyen uçuş (uydurma yer ve saatler).
struct FlyingTests {
    /// Havalimanında duran, sonra uçağa binen telefon.
    struct Trip {
        var e = Engine(), t = 1_700_000_000.0
        var kinds: [DayItem.Kind] { DayFlow.items(e.snapshot()).map(\.kind) }

        init() {
            e.handle(.motion(t: t, kind: .stationary, since: t))
            for _ in 0..<400 { t += 1; fix(41, 29, 10, speed: 0) }
        }

        mutating func fix(_ la: Double, _ lo: Double, _ acc: Double, speed: Double? = nil) {
            e.handle(.fix(Fix(t: t, lat: la, lon: lo, acc: acc, alt: 100, altAcc: 10, speed: speed, speedAcc: speed == nil ? nil : 0.5)))
        }

        /// Dakikada bir basınç, saatte bir haber.
        mutating func baro(_ minutes: Int, from a: Double, to b: Double) {
            for i in 1...minutes {
                t += 60
                e.handle(.tick(t: t, battery: nil))
                e.handle(.baro(t: t, rel: 0, hPa: a + (b - a) * Double(i) / Double(minutes)))
            }
        }
    }

    @Test func takeoffIsSeenWithoutSatellites() {
        var x = Trip()
        x.baro(20, from: 1010, to: 1011)
        #expect(!x.e.isAirborne)
        let up = x.t
        x.baro(8, from: 1011, to: 920)
        #expect(x.e.isAirborne)
        // Bekleme kalkışta biter.
        #expect(abs(x.e.snapshot().last!.points.last!.t - up) <= 60)
        x.baro(40, from: 800, to: 800)
        #expect(x.e.isAirborne)
        x.baro(15, from: 800, to: 950)

        // İnince yalnızca kaba konum gelir: uçuş hemen görünür.
        let down = x.t + 10
        for _ in 0..<4 { x.t += 10; x.fix(37.5, 35, 2000) }
        #expect(!x.e.isAirborne)
        #expect(x.kinds.last == .trip(.flight))
        #expect(meters(x.e.place!.lat, x.e.place!.lon, 37.5, 35) < 1)

        // Kesin konum on beş dakika sonra: uçuşun süresi ona göre uzamaz.
        x.t += 900
        x.e.handle(.motion(t: x.t, kind: .walking, since: x.t))
        for i in 0..<200 { x.t += 1; x.fix(37.505 + Double(i) * 1.2e-5, 35.005, 8, speed: 1.3) }
        let items = DayFlow.items(x.e.snapshot()), f = items.filter { $0.kind == .trip(.flight) }
        #expect(f.count == 1)
        #expect(abs(f[0].from - up) <= 60)
        #expect(abs(f[0].to - down) <= 1)
        #expect(items.last { $0.kind == .stay }.map { $0.from == f[0].to } == true)
    }

    /// Kapıda saatlerce beklenen kısa uçuş: ortalama hız karadaki gibidir.
    @Test func longWaitIsStillAFlight() {
        var x = Trip()
        x.baro(240, from: 1010, to: 1010)
        x.baro(8, from: 1010, to: 900)
        x.baro(30, from: 850, to: 940)
        x.t += 60
        x.e.handle(.motion(t: x.t, kind: .walking, since: x.t))
        for i in 0..<200 { x.t += 1; x.fix(40.1 + Double(i) * 1.2e-5, 32.9, 8, speed: 1.3) }
        #expect(x.kinds.contains(.trip(.flight)))
    }

    /// Dağ yolu ve teleferik: basınç düşer ama uydu görülür.
    @Test func climbWithSatellitesIsNotAFlight() {
        var x = Trip()
        x.e.handle(.motion(t: x.t, kind: .automotive, since: x.t))
        for i in 0..<900 {
            x.t += 1
            x.fix(41 + Double(i) * 1.5e-4, 29, 5, speed: 16.7)
            if i % 10 == 0 { x.e.handle(.baro(t: x.t, rel: 0, hPa: 1010 - Double(i) * 0.12)) }
            #expect(!x.e.isAirborne)
        }
        #expect(!x.kinds.contains(.trip(.flight)))
    }

    /// Yanlış anlaşılan kalkış: hâlâ aynı yerden konum geliyorsa uçulmamıştır.
    @Test func stillHereMeansNotFlying() {
        var x = Trip()
        x.t += 300
        x.baro(6, from: 1010, to: 940)
        #expect(x.e.isAirborne)
        x.t += 30
        x.fix(41, 29, 10, speed: 0)
        #expect(!x.e.isAirborne)
        #expect(!x.kinds.contains(.trip(.flight)))
    }

    /// Yanlış yerden gelen tek kaba konum uçuş sayılmaz.
    @Test func oneWrongFixIsNotALanding() {
        var x = Trip()
        x.t += 1800
        x.fix(37.5, 35, 2000)
        #expect(!x.kinds.contains(.trip(.flight)))
        x.t += 60
        x.fix(41, 29, 100)
        #expect(!x.kinds.contains(.trip(.flight)))
    }
}

struct RoadBridgeTests {
    /// Kıvrılan araç yolu boyunca giden ve ortasında uydusu kopan yolculuk.
    static func drive(cut: Range<Int>, wait: Double = 0) -> [Segment] {
        var t = 1_700_000_000.0, a: [TrackPoint] = [], b: [TrackPoint] = []
        // (0,0) → (1000,0) → (1000,1000)
        for s in stride(from: 0, through: 2000, by: 16) {
            let (x, y) = s <= 1000 ? (Double(s), 0.0) : (1000.0, Double(s - 1000))
            t += 1
            if s == cut.upperBound / 16 * 16 { t += wait }
            guard !cut.contains(s) else { continue }
            let p = TrackPoint(t: t, lat: 41 + (y + 2) / Simulator.ky, lon: 29 + (x + 2) / Simulator.kx, ele: 50, acc: 5, motion: .automotive, role: .move, hr: nil)
            if s < cut.lowerBound { a.append(p) } else { b.append(p) }
        }
        return [Segment(gap: nil, points: a), Segment(gap: .signal, points: b)]
    }

    static let matcher = RoadMatcher(net: FakeRoads.net([(stride(from: 0.0, through: 1000, by: 100).map { ($0, 0) }, false), (stride(from: 0.0, through: 1000, by: 100).map { (1000, $0) }, false)]))

    @Test func lostRoadIsFilledAlongTheRoad() {
        let r = Self.matcher.apply(Self.drive(cut: 600..<1400))
        #expect(r.count == 1)
        #expect(abs(r.distance - 2000) < 40, "\(r.distance)")
        // Köşeden dönülür, kesilmez.
        let corner = r[0].points.map { meters($0.lat, $0.lon, 41, 29 + 1000 / Simulator.kx) }.min()!
        #expect(corner < 10)
        #expect(zip(r[0].points, r[0].points.dropFirst()).allSatisfy { $0.t <= $1.t })
        #expect(DayFlow.items(r).map(\.kind) == [.trip(.vehicle)])
    }

    /// Arada uzun durulduysa ne yapıldığı bilinmez: boşluk kalır.
    @Test func longPauseStaysOpen() {
        #expect(Self.matcher.apply(Self.drive(cut: 600..<1400, wait: 300)).count == 2)
    }

    static func walk(_ x: Double, _ y: Double, _ t: Double, _ n: Int, acc: Double = 5) -> [TrackPoint] {
        (0..<n).map { TrackPoint(t: t + Double($0), lat: 41 + (y + Double($0)) / Simulator.ky, lon: 29 + x / Simulator.kx, ele: 50, acc: acc, motion: .walking, role: .move, hr: nil) }
    }

    /// Kapalı otoparktan yürüyerek çıkılan yolculuk da yoldan tamamlanır.
    @Test func driveEndingOnFootIsFilled() {
        let a = Self.drive(cut: 600..<1400)[0], t = a.points.last!.t
        let r = Self.matcher.apply([a, Segment(gap: .signal, points: Self.walk(1020, 800, t + 120, 20))])
        #expect(r.count == 1)
        #expect(!DayFlow.items(r).contains { if case .gap = $0.kind { true } else { false } })
        #expect(r[0].points.map { meters($0.lat, $0.lon, 41, 29 + 1000 / Simulator.kx) }.min()! < 10)
    }

    /// İki yanda da yürünüyorsa ve arada bir an görünüp yitirilmişse.
    @Test func garageToGarageIsFilled() {
        let t = 1_700_000_000.0
        let r = Self.matcher.apply([Segment(gap: nil, points: Self.walk(10, 5, t, 30)), Segment(gap: .signal, points: Self.walk(700, 10, t + 130, 2, acc: 50)), Segment(gap: .signal, points: Self.walk(1010, 700, t + 260, 30))])
        #expect(r.count == 1)
        #expect(DayFlow.items(r).contains { $0.kind == .trip(.vehicle) && $0.distance > 1500 })
    }

    /// Yürürken kopan kısa ara yaya hızıyla tamamlanır, araç sayılmaz.
    @Test func lostWalkStaysAWalk() {
        let t = 1_700_000_000.0
        let r = Self.matcher.apply([Segment(gap: nil, points: Self.walk(1000, 100, t, 30)), Segment(gap: .signal, points: Self.walk(1000, 600, t + 400, 30))])
        #expect(r.count == 1)
        #expect(DayFlow.items(r).map(\.kind) == [.trip(.foot)])
    }

    /// Kısa yol dururken kaba konumlar uzun yolu gösteriyorsa oradan gidilmiştir.
    @Test func coarseFixesChooseTheRoad() {
        let m = RoadMatcher(net: FakeRoads.net([([(0, 0), (500, 0), (1000, 0)], false), ([(1000, 0), (2000, 0), (3000, 0)], false), ([(3000, 0), (3500, 0)], false), ([(1000, 0), (1000, 900), (3000, 900), (3000, 0)], false)]))
        let t = 1_700_000_000.0
        func p(_ x: Double, _ y: Double, _ dt: Double, _ acc: Double = 5) -> TrackPoint { TrackPoint(t: t + dt, lat: 41 + y / Simulator.ky, lon: 29 + x / Simulator.kx, ele: 50, acc: acc, motion: .automotive, role: .move, hr: nil) }
        let a = (0..<20).map { p(Double($0) * 40, 2, Double($0) * 2) }, b = (0..<10).map { p(3100 + Double($0) * 40, 2, 300 + Double($0) * 2) }
        func top(_ h: [TrackPoint]?) -> Double { m.apply([Segment(gap: nil, points: a), Segment(gap: .signal, points: b, hints: h)]).flatMap(\.points).map { ($0.lat - 41) * Simulator.ky }.max()! }
        #expect(top(nil) < 20)
        #expect(top([p(1100, 800, 90, 200), p(2000, 1000, 160, 200), p(2900, 850, 230, 200)]) > 850)
        // Yetişilemeyecek sıçrama yolu değiştirmez.
        #expect(top([p(2000, 15_000, 160, 200)]) < 20)
    }

    /// Yürürken iki dakika durulunca çizgi durulan yere bir saniyede atlar: bu araç değildir.
    @Test func pauseDoesNotTurnAWalkIntoADrive() {
        func p(_ t: Double, _ x: Double, _ m: MotionKind, _ r: TrackPoint.Role) -> TrackPoint { TrackPoint(t: t, lat: 41, lon: 29 + x / Simulator.kx, ele: nil, acc: 3, motion: m, role: r) }
        var a = [p(0, 0, .stationary, .arrive), p(1000, 0, .stationary, .depart), p(1000.01, 38, .walking, .move)]
        for i in 1...10 { a.append(p(1000 + Double(i) * 10, 38 + Double(i) * 11, .walking, .move)) }
        a += [p(1101, 164, .stationary, .arrive), p(1228, 164, .stationary, .depart), p(1232, 192, .walking, .move)]
        for i in 1...20 { a.append(p(1232 + Double(i) * 10, 192 + Double(i) * 10, .walking, .move)) }
        #expect(DayFlow.items([Segment(points: a)]).map(\.kind) == [.stay, .trip(.foot)])
    }

    /// Algılayıcı türü bilmezken ağır ağır yola çıkan araç yürüyüş sayılmaz.
    @Test func crawlingOutIsPartOfTheDrive() {
        func p(_ t: Double, _ x: Double) -> TrackPoint { TrackPoint(t: t, lat: 41, lon: 29 + x / Simulator.kx, ele: nil, acc: 3, motion: .unknown, role: .move) }
        var a = (0..<25).map { p(Double($0) * 10, Double($0) * 28) }
        for i in 1...60 { a.append(p(240 + Double(i) * 10, 672 + Double(i) * 120)) }
        #expect(DayFlow.items([Segment(points: a)]).map(\.kind) == [.trip(.vehicle)])
    }

    /// Telefon üç saat kapalı kaldı, biraz ötede açılıp araçla yola çıkıldı: o süre yürüyüş değildir.
    @Test func hoursSwitchedOffAreNotAWalk() {
        var e = Engine(), t = 1_700_000_000.0
        func fix(_ x: Double, _ v: Double?) { e.handle(.fix(Fix(t: t, lat: 41, lon: 29 + x / Simulator.kx, acc: 5, speed: v, speedAcc: v == nil ? nil : 0.3))) }
        e.handle(.motion(t: t, kind: .stationary, since: t))
        for _ in 0..<900 { t += 1; fix(0, 0) }
        t += 10_800
        e.handle(.note(t: t, text: "açıldı", launch: true))
        let on = t
        for _ in 0..<5 { t += 10; fix(220, nil) }
        for i in 0..<300 { t += 1; fix(220 + Double(i) * 12, 12) }
        let r = DayFlow.items(e.snapshot())
        #expect(r.first?.kind == .stay && r.last?.kind == .trip(.vehicle))
        #expect(on - (r.first?.to ?? 0) < 600)
    }

    /// Yolda uydu kopunca GPS yarım saat boyunca hiç uyumaz.
    @Test func gpsStaysAwakeWhileDrivingBlind() {
        var e = Engine(), t = 1_700_000_000.0
        e.handle(.motion(t: t, kind: .automotive, since: t))
        for i in 0..<120 { t += 1; e.handle(.fix(Fix(t: t, lat: 41, lon: 29 + Double(i) * 15 / Simulator.kx, acc: 5, speed: 15, speedAcc: 0.5))) }
        for _ in 0..<110 { t += 15; e.handle(.tick(t: t, battery: nil)); #expect(e.mode != .sleep) }
        t += 600
        e.handle(.tick(t: t, battery: nil))
        #expect((0..<20).contains { e.mode(at: t + Double($0) * 15) == .sleep })
    }

    /// Motor, ize almadığı kaba konumları boşluğun yanında saklar.
    @Test func engineKeepsCoarseFixes() {
        var e = Engine(), t = 1_700_000_000.0
        func fix(_ x: Double, _ acc: Double, _ v: Double?) { e.handle(.fix(Fix(t: t, lat: 41, lon: 29 + x / Simulator.kx, acc: acc, speed: v, speedAcc: v == nil ? nil : 0.5))) }
        for i in 0..<60 { t += 1; fix(Double(i) * 15, 5, 15) }
        for i in 1...10 { t += 12; fix(900 + Double(i) * 180, 150, nil) }
        for i in 0..<30 { t += 1; fix(2900 + Double(i) * 15, 5, 15) }
        let s = e.snapshot()
        #expect(s.count == 2)
        #expect(s.last?.hints?.count == 10)
    }

    /// Yol yoksa uydurulmaz.
    @Test func noRoadStaysOpen() {
        let m = RoadMatcher(net: FakeRoads.net([([(0, 0), (500, 0)], false), ([(1000, 700), (1000, 1000)], false)]))
        #expect(m.apply(Self.drive(cut: 600..<1400)).count == 2)
    }

    /// Son ölçümle aynı an ve yerdeki varış silinmez: bekleme yürüyüşe dönüşmesin.
    @Test func arrivalSurvivesTheRoad() {
        var s = Self.drive(cut: 600..<1400)[0]
        var z = s.points.last!
        z.role = .arrive
        s.points.append(z)
        z.role = .depart
        z.t += 1200
        s.points.append(z)
        #expect(DayFlow.items(Self.matcher.apply([s])).map(\.kind) == [.trip(.vehicle), .stay])
    }

    /// Çizginin sıçraması uçuş değildir.
    @Test func shortJumpIsNotAFlight() {
        var s = Self.drive(cut: 600..<1400)[0]
        for i in 20..<s.points.count { s.points[i].lon += 300 / Simulator.kx }
        #expect(!DayFlow.items([s]).contains { $0.kind == .trip(.flight) })
    }
}
