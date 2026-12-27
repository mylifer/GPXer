import Foundation
import Testing
@testable import TrackerCore

@Suite struct DashPathTests {
    /// Uydurma, kıvrılan yol.
    private func road(_ n: Int) -> [Double] { (0..<n).flatMap { i -> [Double] in let k = Double(i); return [41 + 0.01 * sin(k / 7), 29 + k * 0.001] } }
    private func length(_ r: DashPath.Run) -> Double { zip(r.points, r.points.dropFirst()).reduce(0) { let d = $1.1 - $1.0; return $0 + (d * d).sum().squareRoot() } }

    @Test func wholeLineIsOneRun() {
        let p = DashPath(road(200)), r = p.runs(x: p.low.x, y: p.low.y, width: p.high.x - p.low.x, height: p.high.y - p.low.y, margin: 10)
        #expect(r.count == 1 && r[0].from == 0 && r[0].points.count == 200)
        #expect(abs(length(r[0]) - p.at.last!) < 1e-3)
    }

    /// Yan yana karelerde çizginin tamamı bir kez çıkar, desen kaldığı yerden sürer.
    @Test func tilesContinueThePattern() {
        let p = DashPath(road(200)), side = 9000.0
        var runs: [DashPath.Run] = []
        for i in 0...Int((p.high.x - p.low.x) / side) { for j in 0...Int((p.high.y - p.low.y) / side) { runs += p.runs(x: p.low.x + Double(i) * side, y: p.low.y + Double(j) * side, width: side, height: side, margin: 0) } }
        runs.sort { $0.from < $1.from }
        #expect(runs.count > 20)
        var end = 0.0
        for r in runs { #expect(abs(r.from - end) < 1e-3); end = r.from + length(r) }
        #expect(abs(end - p.at.last!) < 1e-3)
    }

    /// Ülke boyunda tek düz çizgi: karede yalnızca karenin boyu kadarı çizilir.
    @Test func longStraightLineIsCut() {
        let p = DashPath([36, 26, 42, 45]), mid = (p.points[0] + p.points[1]) / 2, r = p.runs(x: mid.x - 50, y: mid.y - 50, width: 100, height: 100, margin: 5)
        #expect(r.count == 1 && length(r[0]) < 160)
        #expect(abs(r[0].from + length(r[0]) / 2 - p.at[1] / 2) < 1)
    }

    @Test func emptyAndBroken() {
        #expect(DashPath([]).isEmpty && DashPath([41, 29]).isEmpty && DashPath([41, 29, 41, 29]).isEmpty && DashPath([.nan, 29, 41, 29]).isEmpty)
        #expect(DashPath([]).runs(x: 0, y: 0, width: 1e9, height: 1e9, margin: 0).isEmpty)
        #expect(DashPath(road(9)).runs(x: 0, y: 0, width: 100, height: 100, margin: 3).isEmpty)
    }
}
