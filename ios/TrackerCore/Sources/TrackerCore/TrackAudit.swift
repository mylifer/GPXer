import Foundation

/// Kaydın kendi kendini denetlemesi: çizilen iz, telefonun gerçekten ölçtüğü yerlerden
/// geçiyor mu, nerede koptu, neresi tahmin. Sonuçta konum yoktur; yalnızca saat ve metre.
public struct TrackAudit: Codable, Equatable, Sendable {
    public enum Kind: String, Codable, Sendable {
        /// Çizgi, üst üste gelen kesin ölçümlerin yanından geçiyor.
        case off
        /// Çizgi, ölçümlerin hiç gitmediği bir yere girip çıkıyor.
        case spur
        /// Hareket ederken iz koptu.
        case cut
        /// Ölçüm yokken yoldan tamamlandı.
        case guessed
        /// Hiçbir aracın gidemeyeceği hızda sıçrama.
        case jump
    }

    public struct Issue: Codable, Equatable, Sendable {
        public var kind: Kind
        public var from: Double
        public var to: Double
        /// Kaymada en büyük uzaklık, ötekilerde aşılan yol (m).
        public var meters: Double
    }

    /// Karşılaştırılan kesin ölçüm sayısı.
    public var fixes = 0
    /// Ölçümlerin çizgiye uzaklığı (m): ortanca ve yüzde 95'i.
    public var median = 0.0
    public var p95 = 0.0
    public var issues: [Issue] = []

    /// Bu kadar belirsiz ölçüme kadar kesin sayılır (m).
    static let precise = 10.0
    /// Çizgi kesin ölçümden en az bu kadar ayrılınca kaymıştır (m).
    static let apart = 15.0
    /// Ölçümsüz en az bu kadar (sn, m) gidilen yer tahmindir.
    static let blind = (time: 20.0, way: 100.0)
    /// Uçak dışında bundan hızlısı sıçramadır (m/sn).
    static let fastest = 75.0

    public init(events: [RawEvent], track: [Segment], from: Double = -.infinity, to: Double = .infinity) {
        let flights = DayFlow.items(track).filter { $0.kind == .trip(.flight) }.map { ($0.from, $0.to) }
        func flying(_ a: Double, _ b: Double) -> Bool { flights.contains { $0.0 < b && $0.1 > a } }
        let p = track.flatMap(\.points)
        guard p.count > 1 else { return }

        // Kopukluklar ve sıçramalar.
        for (a, b) in zip(track, track.dropFirst()) {
            guard let x = a.points.last, let y = b.points.first, b.gap == .signal || b.gap == .app, !flying(x.t, y.t) else { continue }
            let d = TrackerCore.meters(x.lat, x.lon, y.lat, y.lon)
            if d >= Self.blind.way { issues.append(Issue(kind: .cut, from: x.t, to: y.t, meters: d)) }
        }
        for s in track {
            for (a, b) in zip(s.points, s.points.dropFirst()) where !flying(a.t, b.t) {
                let d = TrackerCore.meters(a.lat, a.lon, b.lat, b.lon)
                if d > 200, d > Self.fastest * max(b.t - a.t, 1) { issues.append(Issue(kind: .jump, from: a.t, to: b.t, meters: d)) }
            }
        }

        // Çizgi ile kesin ölçümler iki yönden karşılaştırılır. Dururken ölçüm titrer, sayılmaz.
        let stays = DayFlow.items(track).filter { if case .stay = $0.kind { true } else { false } }.map { ($0.from, $0.to) }
        func still(_ t: Double) -> Bool { stays.contains { $0.0 <= t && $0.1 >= t } }
        var fix: [Fix] = [], seen: Double?
        for e in events {
            guard case .fix(let f) = e, f.t >= from, f.t < to, f.acc > 0, f.acc <= 65, !flying(f.t, f.t) else { continue }
            if let s = seen, f.t - s >= Self.blind.time, let way = Self.way(track, s, f.t), way >= Self.blind.way {
                issues.append(Issue(kind: .guessed, from: s, to: f.t, meters: way))
            }
            guard f.t > seen ?? -.infinity else { continue }
            seen = f.t
            if !still(f.t) { fix.append(f) }
        }
        guard let o = fix.first else { return }
        let kx = 111_320 * cos(o.lat * .pi / 180), ky = 110_574.0
        let line = p.map { RoadMatcher.Mark(x: ($0.lon - o.lon) * kx, y: ($0.lat - o.lat) * ky, t: $0.t) }
        let marks = fix.map { RoadMatcher.Mark(x: ($0.lon - o.lon) * kx, y: ($0.lat - o.lat) * ky, t: $0.t) }
        let sure = fix.indices.filter { fix[$0].acc <= Self.precise && (fix[$0].speed ?? 0) >= 1 }
        var far: [Double] = [], run: (from: Double, to: Double, n: Int, worst: Double)?
        func close() {
            if let r = run, r.n >= 3, r.to - r.from >= 3 { issues.append(Issue(kind: .off, from: r.from, to: r.to, meters: r.worst)) }
            run = nil
        }
        for (i, d) in zip(sure, RoadMatcher.nearest(sure.map { marks[$0] }, on: line).map(\.d)) where d.isFinite {
            far.append(d)
            if let r = run, fix[i].t - r.to > 10 { close() }
            if d >= max(Self.apart, 2 * fix[i].acc) { run = (run?.from ?? fix[i].t, fix[i].t, (run?.n ?? 0) + 1, max(run?.worst ?? 0, d)) } else { close() }
        }
        close()
        // Gidilmeyen yere girip çıkan çizgi.
        var k = 0, spur: (from: Double, to: Double, worst: Double)?
        func end() {
            guard let s = spur else { return }
            spur = nil
            // Aynı yer bir kez sayılır: kayan çizgi ölçümlerden de uzaktır, uç da birkaç noktadır.
            if let k = issues.lastIndex(where: { ($0.kind == .off || $0.kind == .spur) && $0.from - 5 <= s.to && $0.to + 5 >= s.from }) {
                issues[k].meters = max(issues[k].meters, s.worst)
            } else { issues.append(Issue(kind: .spur, from: s.from, to: s.to, meters: s.worst)) }
        }
        if marks.count > 2 {
            for (i, d) in RoadMatcher.nearest(line, on: marks).map(\.d).enumerated() {
                while k + 2 < fix.count, fix[k + 1].t < p[i].t { k += 1 }
                let a = fix[k], b = fix[k + 1]
                guard p[i].role == .move, !still(p[i].t), a.t <= p[i].t + 1, b.t >= p[i].t - 1, b.t - a.t <= 15, a.acc <= Self.precise, b.acc <= Self.precise, d >= max(Self.apart, 2 * max(a.acc, b.acc)) else { end(); continue }
                spur = (spur?.from ?? p[i].t, p[i].t, max(spur?.worst ?? 0, d))
            }
            end()
        }
        far.sort()
        fixes = far.count
        if !far.isEmpty { median = far[far.count / 2]; p95 = far[far.count * 95 / 100] }
        issues.sort { ($0.from, $0.to) < ($1.from, $1.to) }
    }

    /// İki an arasında aynı parçada çizilen yol (m); arada kopukluk varsa nil.
    private static func way(_ track: [Segment], _ a: Double, _ b: Double) -> Double? {
        guard let s = track.first(where: { ($0.points.first?.t ?? .infinity) <= a + 1 && ($0.points.last?.t ?? 0) >= b - 1 }) else { return nil }
        let q = s.points.filter { $0.t >= a - 1 && $0.t <= b + 1 }
        return zip(q, q.dropFirst()).reduce(0) { $0 + TrackerCore.meters($1.0.lat, $1.0.lon, $1.1.lat, $1.1.lon) }
    }

    public func count(_ k: Kind) -> Int { issues.count { $0.kind == k } }

    /// Bakılması gerekenler: uydusuz yerde yoldan tamamlanan kısım hata değildir.
    public var faults: Int { issues.count { $0.kind != .guessed } }

    /// Gönderilebilecek özet: saat, süre ve metre; konum yoktur.
    public func summary(title: String, timeZone: TimeZone = .current) -> String {
        var cal = Calendar(identifier: .gregorian)
        cal.timeZone = timeZone
        func clock(_ t: Double) -> String {
            let c = cal.dateComponents([.hour, .minute, .second], from: Date(timeIntervalSince1970: t))
            return [c.hour, c.minute, c.second].map { ($0 ?? 0) < 10 ? "0\($0 ?? 0)" : "\($0 ?? 0)" }.joined(separator: ".")
        }
        func one(_ v: Double) -> String { "\((v * 10).rounded() / 10)" }
        let names: [Kind: String] = [.off: "kayma", .spur: "uç", .cut: "kopuk", .guessed: "tahmin", .jump: "sıçrama"]
        let rows = issues.prefix(60).map { "\(clock($0.from)) \(names[$0.kind] ?? "") \(Int($0.to - $0.from)) sn \(Int($0.meters.rounded())) m" }
        return (["GPXer denetimi · \(title)", "ölçüm \(fixes) · ortanca \(one(median)) m · %95 \(one(p95)) m"] + rows).joined(separator: "\n")
    }
}
