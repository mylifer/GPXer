import Foundation
import TrackerCore

// Ham günlük(ler)den GPX üretir ve özet yazar:
//   swift run replay ham-2027-01-01.jsonl … > iz.gpx
// YOLLAR=…/yollar.bin verilirse araçla gidilen yer yola oturtulur.
let files = CommandLine.arguments.dropFirst()
guard !files.isEmpty else {
    FileHandle.standardError.write(Data("Kullanım: replay <ham günlük>… > iz.gpx\n".utf8))
    exit(2)
}
var events: [RawEvent] = []
for f in files { events += RawLog.events(in: try String(contentsOfFile: f, encoding: .utf8)) }
events.sort { $0.t < $1.t }

var engine = Engine()
var on = 0.0, silent = 0.0
var last: Double?
var battery: [(Double, Double)] = []
for e in events {
    if let l = last {
        let dt = e.t - l
        if engine.mode(at: l) != .sleep { on += min(dt, 60) }
        // Nabız dakikada bir gelir; uzun sessizlik uygulamanın durduğunu gösterir.
        if dt > 180 { silent += dt }
    }
    last = e.t
    if case .tick(let t, let b?) = e { battery.append((t, b)) }
    engine.handle(e)
}
var drawn = engine.snapshot().sane()
if let y = ProcessInfo.processInfo.environment["YOLLAR"], let d = try? Data(contentsOf: URL(fileURLWithPath: y), options: .alwaysMapped), let net = RoadNet(d) {
    let m = RoadMatcher(net: net), t = Date()
    let first = m.apply(drawn), a = Date()
    _ = m.apply(drawn)
    FileHandle.standardError.write(Data(String(format: "yola oturtma: %.0f ms, yenilemede %.1f ms\n", a.timeIntervalSince(t) * 1000, Date().timeIntervalSince(a) * 1000).utf8))
    drawn = first
}
let track = RawLog.attachHeart(drawn, events: events)
print(GPX.write(track, name: "GPXer Tracker"), terminator: "")

let hours = ((events.last?.t ?? 0) - (events.first?.t ?? 0)) / 3600
var used = 0.0
for (a, b) in zip(battery, battery.dropFirst()) where b.1 < a.1 { used += a.1 - b.1 }
for i in DayFlow.items(track) {
    let k = switch i.kind { case .stay: "duruş"; case .trip(let m): m.rawValue; case .gap(let g): "boşluk (\(g.rawValue))" }
    FileHandle.standardError.write(Data(String(format: "%6.0f dk  %6.2f km  \(k)\n", i.duration / 60, i.distance / 1000).utf8))
}
let text = String(format: "%.1f saat, %d ham olay, %d nokta, %d parça, %.2f km\nGPS açık: %.0f dk (%%%.0f) · uygulama sessiz: %.0f dk · pil: %%%.0f harcandı\n",
                  hours, events.count, track.reduce(0) { $0 + $1.points.count }, track.count, track.distance / 1000,
                  on / 60, hours > 0 ? on / 36 / hours : 0, silent / 60, used * 100)
FileHandle.standardError.write(Data(text.utf8))
