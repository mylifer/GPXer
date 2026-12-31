import Testing
@testable import TrackerCore

struct SignalTests {
    /// Uydulu 60 saniyelik sürüş.
    static func driving() -> SignalGuard {
        var g = SignalGuard()
        for t in 0...60 { #expect(g.check(t: Double(t), awake: true, moving: true) == nil); g.fix(t: Double(t), acc: 5, satellite: true) }
        return g
    }

    /// Tünelden çıkınca uydu gelmiyor: istek yenilenir, iki yöntem sırayla denenir, giderek seyrekleşir.
    @Test func lostSatelliteIsAskedAgain() {
        var g = Self.driving(), asked: [(Double, SignalGuard.Nudge)] = []
        for t in 61...400 { if let n = g.check(t: Double(t), awake: true, moving: true) { asked.append((Double(t), n)) } }
        #expect(asked.map(\.0) == [72, 102, 147, 207, 297, 387])
        #expect(asked.map(\.1) == [.dip, .second, .dip, .second, .dip, .second])
        let r = g.fix(t: 392, acc: 8, satellite: true)
        #expect(r == .init(lost: 332, nudges: 6, kind: .second, after: 5))
        #expect(g.check(t: 395, awake: true, moving: true) == nil)
        #expect(g.fix(t: 396, acc: 8, satellite: true) == nil)
    }

    /// Uzun tünelde telefon konumu kendisi sürdürürken GPS'e dokunulmaz.
    @Test func tunnelEstimatesAreLeftAlone() {
        var g = Self.driving()
        for t in 61...400 { g.fix(t: Double(t), acc: 16 + Double(t - 60), satellite: false); #expect(g.check(t: Double(t), awake: true, moving: true) == nil) }
    }

    /// Seyrek gelen Wi-Fi ve baz konumu uydu yerine geçmez.
    @Test func networkFixesDoNotCount() {
        var g = Self.driving(), n = 0
        for t in 61...100 { if t % 5 == 0 { g.fix(t: Double(t), acc: 30, satellite: false) }; if g.check(t: Double(t), awake: true, moving: true) != nil { n += 1 } }
        #expect(n == 1)
    }

    /// Uykudan yeni açılan GPS'e ilk arama için süre tanınır; dururken hiç aranmaz.
    @Test func coldStartAndRest() {
        var g = SignalGuard()
        #expect((0...34).allSatisfy { g.check(t: Double($0), awake: true, moving: true) == nil })
        #expect(g.check(t: 35, awake: true, moving: true) == .dip)
        var h = SignalGuard()
        #expect((0...300).allSatisfy { h.check(t: Double($0), awake: true, moving: false) == nil })
        #expect((301...600).allSatisfy { h.check(t: Double($0), awake: false, moving: true) == nil })
    }
}
