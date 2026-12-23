import Foundation

/// Ham günlük: her satır bir olay (JSON). Yarım kalan satır atlanır.
public enum RawLog {
    /// Kısa adlar dosyayı küçük tutar.
    private struct Line: Codable {
        var k: String
        var t: Double
        var la: Double?, lo: Double?, a: Double?
        var h: Double?, ha: Double?, v: Double?, va: Double?
        var m: String?, s: Double?
        var r: Double?, p: Double?
        var b: Double?
        var n: String?
        var q: Double?
    }

    public static func encode(_ e: RawEvent) -> String {
        var l: Line
        switch e {
        case .fix(let f):
            l = Line(k: "f", t: f.t, la: f.lat, lo: f.lon, a: f.acc, h: f.alt, ha: f.altAcc, v: f.speed, va: f.speedAcc)
        case .motion(let t, let kind, let since): l = Line(k: "m", t: t, m: kind.rawValue, s: since)
        case .baro(let t, let rel, let hPa): l = Line(k: "b", t: t, r: rel, p: hPa)
        case .regionExit(let t): l = Line(k: "x", t: t)
        case .tick(let t, let battery): l = Line(k: "t", t: t, b: battery)
        case .note(let t, let text, let launch): l = Line(k: launch ? "L" : "n", t: t, n: text)
        case .heart(let t, let bpm): l = Line(k: "h", t: t, q: bpm)
        }
        let enc = JSONEncoder()
        enc.outputFormatting = [.sortedKeys, .withoutEscapingSlashes]
        return String(decoding: (try? enc.encode(l)) ?? Data(), as: UTF8.self)
    }

    public static func decode(_ line: some StringProtocol) -> RawEvent? {
        guard let l = try? JSONDecoder().decode(Line.self, from: Data(line.utf8)) else { return nil }
        switch l.k {
        case "f":
            guard let la = l.la, let lo = l.lo, let a = l.a else { return nil }
            return .fix(Fix(t: l.t, lat: la, lon: lo, acc: a, alt: l.h, altAcc: l.ha, speed: l.v, speedAcc: l.va))
        case "m": return .motion(t: l.t, kind: l.m.flatMap(MotionKind.init) ?? .unknown, since: l.s ?? l.t)
        case "b": return .baro(t: l.t, rel: l.r ?? 0, hPa: l.p ?? 0)
        case "x": return .regionExit(t: l.t)
        case "t": return .tick(t: l.t, battery: l.b)
        case "n", "L": return .note(t: l.t, text: l.n ?? "", launch: l.k == "L")
        case "h": return l.q.map { .heart(t: l.t, bpm: $0) }
        default: return nil
        }
    }

    public static func events(in text: String) -> [RawEvent] {
        text.split(whereSeparator: \.isNewline).compactMap { decode($0) }
    }

    /// Günlükten izi yeniden üretir.
    public static func replay(_ events: [RawEvent], config: EngineConfig = EngineConfig()) -> Engine {
        var e = Engine(config: config)
        for x in events { e.handle(x) }
        return e
    }

    /// Nabzı en yakın (15 sn içindeki) noktalara işler.
    public static func attachHeart(_ segments: [Segment], events: [RawEvent]) -> [Segment] {
        var beats: [(t: Double, bpm: Double)] = []
        for case .heart(let t, let b) in events { beats.append((t, b)) }
        guard !beats.isEmpty else { return segments }
        beats.sort { $0.t < $1.t }
        var out = segments, k = 0
        for i in out.indices {
            for j in out[i].points.indices {
                let t = out[i].points[j].t
                while k + 1 < beats.count, abs(beats[k + 1].t - t) <= abs(beats[k].t - t) { k += 1 }
                if abs(beats[k].t - t) <= 15 { out[i].points[j].hr = beats[k].bpm }
            }
        }
        return out
    }
}
