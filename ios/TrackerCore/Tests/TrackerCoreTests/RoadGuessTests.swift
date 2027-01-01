import Foundation
import Testing
@testable import TrackerCore

/// Ölçülmeyen yol işaretlenir, ölçülen yol işaretlenmez.
struct RoadGuessTests {
    private static func length(_ l: [[Double]]) -> Double {
        var d = 0.0
        for a in l { for i in stride(from: 2, to: a.count, by: 2) { d += meters(a[i - 2], a[i - 1], a[i], a[i + 1]) } }
        return d
    }

    @Test func measuredDriveHasNoGuess() {
        let track = RoadMatcher(net: FakeRoads.net(FakeRoads.grid)).apply(RoadMatchTests.ride(RoadMatchTests.path))
        let d = track.drawn(from: 0, to: .infinity)
        #expect(d.guessed.isEmpty)
        #expect(abs(Self.length(d.sure) - track.distance) < 1)
    }

    /// Ortasında uydu kopan yolculuk: yalnızca o kısım tahmindir, çizgi kesilmez.
    @Test func lostPartIsMarked() {
        let p = RoadMatchTests.ride(RoadMatchTests.path, noise: 0.5)[0].points
        let a = 50, b = a + 25
        let late = p[b...].map { q in
            var q = q
            q.t += 30
            return q
        }
        for split in [false, true] {
            let raw = split ? [Segment(gap: nil, points: Array(p[..<a])), Segment(gap: .signal, points: late)] : [Segment(gap: nil, points: p[..<a] + late)]
            let track = RoadMatcher(net: FakeRoads.net(FakeRoads.grid)).apply(raw), d = track.drawn(from: 0, to: .infinity)
            #expect(track.count == 1)
            #expect(d.guessed.count == 1)
            #expect(d.sure.count == 2)
            let lost = Self.length(d.guessed), whole = Self.length(d.sure) + lost
            #expect(lost > 150 && lost < 300, "\(lost)")
            #expect(abs(whole - track.distance) < 1)
            // Parçalar uç uca değer.
            #expect(Array(d.sure[0].suffix(2)) == Array(d.guessed[0].prefix(2)))
            #expect(Array(d.guessed[0].suffix(2)) == Array(d.sure[1].prefix(2)))
        }
    }

    /// Aralık yalnızca istenen saatleri verir; tahmin aralığın başında da bellidir.
    @Test func rangeIsKept() {
        func at(_ t: Double, _ guess: Bool? = nil) -> TrackPoint {
            var p = TrackPoint(t: t, lat: 41 + t / 1000, lon: 29, ele: nil, acc: 5, motion: .automotive, role: .move, hr: nil)
            p.guess = guess
            return p
        }
        let s = [Segment(gap: nil, points: [at(0), at(1), at(2, true), at(3, true), at(4), at(5)])]
        let all = s.drawn(from: 0, to: 9), end = s.drawn(from: 2, to: 9)
        #expect(all.sure.map { $0.count / 2 } == [2, 3])
        #expect(all.guessed.map { $0.count / 2 } == [3])
        #expect(end.guessed.map { $0.count / 2 } == [2])
        #expect(end.sure.map { $0.count / 2 } == [3])
    }
}
