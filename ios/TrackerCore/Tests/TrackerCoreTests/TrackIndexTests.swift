import Foundation
import Testing
@testable import TrackerCore

@Suite struct TrackIndexTests {
    /// 41°K 29°D çevresinde, noktaları `step` derece aralıklı yol.
    private func road(_ n: Int, step: Double = 0.001, lat: Double = 41, noise: Double = 0, seed: UInt64 = 1) -> [Double] {
        var s = seed
        func r() -> Double { s = s &* 6_364_136_223_846_793_005 &+ 1_442_695_040_888_963_407; return Double(s >> 40) / Double(1 << 24) - 0.5 }
        var out: [Double] = []
        for i in 0..<n {
            let k = Double(i), bend: Double = 0.01 * sin(k / 9)
            out.append(lat + bend + noise * r())
            out.append(29 + k * step + noise * r())
        }
        return out
    }

    private func all(_ i: TrackIndex, scale: Double) -> [[TrackIndex.Point]] {
        i.strokes(x: Double(i.low.x), y: Double(i.low.y), width: Double(i.high.x - i.low.x), height: Double(i.high.y - i.low.y), scale: scale, margin: 3)
    }

    @Test func projection() {
        let p = TrackIndex.project(lat: 0, lon: 0), q = TrackIndex.project(lat: 85.05112878, lon: 180)
        #expect(p.x == 134_217_728 && p.y == 134_217_728 && q.x == 268_435_456 && q.y <= 1)
        #expect(TrackIndex.project(lat: 90, lon: 200).x == 268_435_456)
    }

    @Test func emptyAndBroken() {
        #expect(TrackIndex([]).isEmpty && TrackIndex([[41, 29], [.nan, 29, 41, .infinity]]).isEmpty)
        #expect(TrackIndex([]).strokes(x: 0, y: 0, width: 1e6, height: 1e6, scale: 0.01, margin: 3).isEmpty)
    }

    @Test func closeUpKeepsEveryPoint() {
        let i = TrackIndex([road(300)]), s = all(i, scale: 0.008)
        #expect(Set(s.flatMap(\.self)).count == 300)
        // Yalnızca kareye değen parçalar.
        let part = i.strokes(x: Double(i.low.x), y: Double(i.low.y), width: 20_000, height: 1e6, scale: 0.05, margin: 3)
        #expect(!part.isEmpty && part.reduce(0) { $0 + $1.count } < 100)
        #expect(i.strokes(x: 0, y: 0, width: 1000, height: 1000, scale: 0.05, margin: 3).isEmpty)
    }

    @Test func farAwayIsThin() {
        // Ülke boyunda bakınca 5000 noktalı yol birkaç yüz noktaya iner ama uçları kalır.
        let i = TrackIndex([road(5000)]), s = all(i, scale: 1 / 36_000)
        let n = s.reduce(0) { $0 + $1.count }
        #expect(n > 10 && n < 400)
        #expect(s.first?.first == TrackIndex.project(lat: 41, lon: 29))
    }

    @Test func sameRoadIsDrawnOnce() {
        // Aynı yolun 400 kaydı (3 m sapmayla) bir kaydın birkaç katı çizimdir.
        let many = TrackIndex((0..<400).map { road(300, noise: 0.00003, seed: UInt64($0) + 1) }), one = TrackIndex([road(300)])
        let scale = 1 / 256.0
        let n = all(many, scale: scale).reduce(0) { $0 + $1.count }, m = all(one, scale: scale).reduce(0) { $0 + $1.count }
        #expect(n < 12 * m, "\(n) / \(m)")
    }

    @Test func longLineCrossesTile() {
        // İki ucu da karenin dışında olan parça da çizilir.
        let i = TrackIndex([[36, 26, 42, 44]]), mid = TrackIndex.project(lat: 39.1, lon: 35)
        #expect(!i.strokes(x: Double(mid.x) - 500_000, y: Double(mid.y) - 500_000, width: 1e6, height: 1e6, scale: 1 / 4000, margin: 3).isEmpty)
    }

    /// 3000 kayıt, 1,5 milyon nokta: kare başına iş küçük kalmalı.
    @Test func thousandsOfTracks() {
        let parts = (0..<3000).map { k in road(500, step: 0.0008, lat: 41 + Double(k % 40) * 0.02, noise: 0.0001, seed: UInt64(k) + 7) }
        let clock = ContinuousClock()
        var i: TrackIndex!
        let build = clock.measure { i = TrackIndex(parts) }
        var worst = Duration.zero, most = 0
        for zoom in 0..<14 {
            let scale = 1 / Double(1 << (zoom + 3)), side = 256 / scale
            var n = 0
            let t = clock.measure { n = i.strokes(x: Double(i.low.x) + 40_000, y: Double(i.low.y) + 40_000, width: side, height: side, scale: scale, margin: 3).reduce(0) { $0 + $1.count } }
            worst = max(worst, t)
            most = max(most, n)
        }
        print("dizin: kurma \(build), en ağır kare \(worst), en çok nokta \(most)")
        #expect(most < 60_000)
    }
}
