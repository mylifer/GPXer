import Foundation

/// Gidilen yolu, telefonun içindeki yolların üstüne oturtur. Telefonun
/// konumu dönüşte ve dururken birkaç metre kayar; ölçüm iyileştirilemez ama
/// hangi yoldan geçildiği bellidir. Yol bulunamayan yerde (otopark, yeni yol,
/// tren) çizgi olduğu gibi kalır. Yaya için ölçü daha dardır: yalnızca bir yolun
/// hemen yanındaki kısımlar oturtulur, parktaki yürüyüşe dokunulmaz.
///
/// Dururken GPS uyur ve telefon yola çıkıldığını birkaç dakika geç bildirir;
/// durakla ilk ölçümün arası da düz çizgi değil, en kısa yoldur.
///
/// Her ölçümün çevresindeki yollar adaydır; ölçüme yakın ve birinden ötekine
/// yolla gidilebilen adaylar zinciri seçilir (gizli Markov modeli, Viterbi).
public final class RoadMatcher: @unchecked Sendable {
    private let net: RoadNet
    private let lock = NSLock()
    /// Biten bölümler: süren yolda yalnızca sonu yeniden hesaplanır.
    private var done: [Int: Block] = [:]

    /// Kopan yerlerin bulunan yolları.
    private var joined: [Int: Joint?] = [:]

    struct Joint { var length: Double, corners: [(s: Double, lat: Double, lon: Double)] }

    public init(net: RoadNet) { self.net = net }

    /// Bir bölümde bakılan ölçüm ve iki yandan görülen komşu.
    private static let block = 48, around = 12
    /// Ölçümler en az bu kadar aralıklı alınır (m): dururken titreme yol sanılmasın.
    private static let step = 10.0

    public func apply(_ segments: [Segment]) -> [Segment] {
        let trips = DayFlow.items(segments).filter { [.trip(.vehicle), .trip(.foot), .trip(.run), .trip(.bike)].contains($0.kind) }
        guard !trips.isEmpty else { return segments }
        lock.lock()
        defer { lock.unlock() }
        if done.count > 400 { done.removeAll() }
        if joined.count > 200 { joined.removeAll() }
        return bridge(segments.map { s in
            var s = s, out: [TrackPoint] = [], i = 0
            out.reserveCapacity(s.points.count * 5 / 4)
            while i < s.points.count {
                guard let t = trips.first(where: { $0.to > s.points[i].t }), t.from <= s.points[i].t else { out.append(s.points[i]); i += 1; continue }
                var j = i
                while j < s.points.count, s.points[j].t <= t.to { j += 1 }
                let p = Array(s.points[i..<j])
                out += Self.marked(p.count >= 4 ? run(p, foot: t.kind != .trip(.vehicle)) : p, p)
                // Ara vermeden başlayan yolculuk (arabadan inip yürümek) aynı noktadan sürer.
                if j - i > 1, j < s.points.count, trips.contains(where: { $0.from == s.points[j - 1].t }) { out.removeLast(); j -= 1 }
                i = max(j, i + 1)
            }
            s.points = out
            return s
        })
    }

    // MARK: Bir yolculuk

    /// Yerel düzlemde (m) nokta.
    private struct Spot { var x = 0.0, y = 0.0 }

    /// Bölümün sonucu: her ölçümün yoldaki yeri ve sonrakine giden yolun köşeleri.
    private struct Block {
        var at: [Spot?]
        /// nil: sonrakine yolla gidilemiyor.
        var way: [[Spot]?]
        /// Yola uymayan tek tük ölçüm (konumun sıçraması); yol üstünden geçer.
        var skip: [Bool]
    }

    private func run(_ p: [TrackPoint], foot: Bool) -> [TrackPoint] {
        var pick = [0], last = p[0]
        for i in 1..<p.count where p[i].role == .move && meters(last.lat, last.lon, p[i].lat, p[i].lon) >= Self.step { pick.append(i); last = p[i] }
        if p[p.count - 1].role != .move { pick.append(p.count - 1) }
        guard pick.count >= 5 else { return p }
        // Düzlemin başı yolculuğun ilk noktası: bölümler aynı düzlemdedir.
        let o = p[0], ky = 110_574.0, kx = 111_320 * cos(o.lat * .pi / 180)
        let seen = pick.map { See(x: (p[$0].lon - o.lon) * kx, y: (p[$0].lat - o.lat) * ky, acc: p[$0].acc, t: p[$0].t, stop: p[$0].role != .move, foot: foot) }
        var at: [Spot?] = [], way: [[Spot]?] = [], skip: [Bool] = []
        for b in stride(from: 0, to: seen.count, by: Self.block) {
            let end = min(seen.count, b + Self.block), lo = max(0, b - Self.around), hi = min(seen.count, end + Self.around)
            var h = Hasher()
            h.combine(o.lat); h.combine(o.lon); h.combine(lo); h.combine(b); h.combine(end)
            for s in seen[lo..<hi] { h.combine(s) }
            let key = h.finalize()
            let r = done[key] ?? match(Array(seen[lo..<hi]), origin: (o.lat, o.lon, kx, ky))
            done[key] = r
            at += r.at[(b - lo)..<(end - lo)]
            way += r.way[(b - lo)..<(end - lo)]
            skip += r.skip[(b - lo)..<(end - lo)]
        }
        // Yolları kesip geçen tren ya da tekne: parça parça oturtulmaz.
        guard foot || Double(at.count { $0 != nil }) >= 0.6 * Double(at.count) else { return p }
        // Son ölçüm atlanmaz.
        skip[skip.count - 1] = false
        let live = pick.indices.filter { !skip[$0] }
        pick = live.map { pick[$0] }; at = live.map { at[$0] }; way = live.map { way[$0] }
        func place(_ q: TrackPoint, _ s: Spot) -> TrackPoint {
            var q = q
            q.lat = o.lat + s.y / ky; q.lon = o.lon + s.x / kx
            q.fine = true
            return q
        }
        var out: [TrackPoint] = []
        for n in pick.indices {
            let i = pick[n], j = n + 1 < pick.count ? pick[n + 1] : p.count
            // Durak kendi yerinde kalır.
            guard let a = at[n] else { out += p[i..<j]; continue }
            out.append(p[i].role != .move ? p[i] : place(p[i], a))
            guard n + 1 < pick.count, let w = way[n], let z = at[n + 1] else {
                // Dururken titreyen ara noktalar bulunduğu yolda kalır.
                for q in p[(i + 1)..<j] { out.append(q.role != .move ? q : w0(q, a)) }
                continue
            }
            let line = [a] + w + [z]
            var along = [0.0]
            for (u, v) in zip(line, line.dropFirst()) { along.append(along[along.count - 1] + hypot(v.x - u.x, v.y - u.y)) }
            // Ara ölçümler yolda ilerledikleri kadar; geri gitmez.
            var s = 0.0, marks: [(s: Double, q: TrackPoint?, at: Spot)] = []
            for q in p[(i + 1)..<j] {
                let x = (q.lon - o.lon) * kx, y = (q.lat - o.lat) * ky
                var best = (d: Double.infinity, s: 0.0, at: a)
                for k in 0..<line.count - 1 {
                    let f = Self.foot(x, y, line[k], line[k + 1])
                    if f.d < best.d { best = (f.d, along[k] + f.u * (along[k + 1] - along[k]), Spot(x: f.x, y: f.y)) }
                }
                if best.s >= s { s = best.s; marks.append((s, q, best.at)) } else { marks.append((s, q, marks.last?.at ?? a)) }
            }
            // Durağın kendisi yerinde kalır; yola çıkılan yer çizgiye girer.
            for k in (p[i].role != .move ? 0 : 1)..<max(1, line.count - (p[j].role != .move ? 0 : 1)) { marks.append((along[k], nil, line[k])) }
            marks = marks.enumerated().sorted { ($0.element.s, $0.offset) < ($1.element.s, $1.offset) }.map(\.element)
            let total = max(along[along.count - 1], 0.001)
            for k in marks.indices {
                if let q = marks[k].q { out.append(place(q, marks[k].at)); continue }
                // Yolun köşesi: saati ve yüksekliği iki yanındakinden.
                let before = out[out.count - 1], after = marks[k...].lazy.compactMap(\.q).first ?? p[j]
                let sa = marks[..<k].last { $0.q != nil }?.s ?? 0, sb = marks[k...].first { $0.q != nil }?.s ?? total
                let base = marks[..<k].last { $0.q != nil }?.q ?? p[i]
                let u = sb > sa ? (marks[k].s - sa) / (sb - sa) : 0.5
                var c = place(before, marks[k].at)
                c.role = .move
                c.t = min(max(base.t + u * (after.t - base.t), before.t), after.t)
                if let e = base.ele, let f = after.ele { c.ele = e + u * (f - e) }
                out.append(c)
            }
        }
        // Aynı yere aynı anda düşenler bir kez yazılır.
        var kept: [TrackPoint] = []
        kept.reserveCapacity(out.count)
        for q in out {
            // Varış, son ölçümle aynı an ve yerde olabilir: silinirse duruş yürüyüş sanılır.
            if let l = kept.last, l.t == q.t, l.lat == q.lat, l.lon == q.lon { if q.role != .move { kept[kept.count - 1] = q } } else { kept.append(q) }
        }
        let sure = Self.trusted(kept, p)
        return foot ? sure : Self.docked(sure)

        func w0(_ q: TrackPoint, _ a: Spot) -> TrackPoint {
            meters(q.lat, q.lon, o.lat + a.y / ky, o.lon + a.x / kx) <= 30 ? place(q, a) : q
        }
    }

    // MARK: Eşleştirme

    private struct See: Hashable {
        var x: Double, y: Double, acc: Double, t: Double
        /// Durak: yolun kenarında, binanın içinde olabilir.
        var stop: Bool
        var foot: Bool
    }

    private struct Edge {
        var a: Int, b: Int
        var line: [Spot]
        var along: [Double]
        var oneWay: Bool
        var box: (Double, Double, Double, Double)
        var length: Double { along[along.count - 1] }
    }

    private struct Candidate { var edge: Int, s: Double, d: Double, at: Spot, turn: Double }

    /// Noktanın doğru parçasına en yakın yeri.
    private static func foot(_ x: Double, _ y: Double, _ a: Spot, _ b: Spot) -> (d: Double, u: Double, x: Double, y: Double) {
        let dx = b.x - a.x, dy = b.y - a.y, l = dx * dx + dy * dy
        let u = l > 0 ? min(1, max(0, ((x - a.x) * dx + (y - a.y) * dy) / l)) : 0
        let px = a.x + u * dx, py = a.y + u * dy
        return (hypot(px - x, py - y), u, px, py)
    }

    private func match(_ see: [See], origin o: (lat: Double, lon: Double, kx: Double, ky: Double)) -> Block {
        var edges: [Edge] = [], nodes: [RoadNet.Key: Int] = [:], links: [[Int]] = []
        load(see, o, &edges, &nodes, &links)
        var out = Block(at: Array(repeating: nil, count: see.count), way: Array(repeating: nil, count: see.count), skip: Array(repeating: false, count: see.count))
        guard !edges.isEmpty else { return out }

        /// Süren zincir: ölçümler, adayları, en ucuz geliş ve nereden gelindiği.
        var chain: [(see: Int, all: [Candidate], cost: [Double], from: [Int])] = []
        func close() {
            defer { chain = [] }
            guard chain.count >= (see[0].foot ? 6 : 4) else { return }
            let end = chain[chain.count - 1].cost
            var k = end.indices.min { end[$0] < end[$1] }!, pick = Array(repeating: 0, count: chain.count)
            for i in stride(from: chain.count - 1, through: 0, by: -1) { pick[i] = k; k = chain[i].from[k] }
            for i in chain.indices {
                let c = chain[i].all[pick[i]], n = chain[i].see
                out.at[n] = c.at
                guard i + 1 < chain.count else { continue }
                let m = chain[i + 1].see
                out.way[n] = routes(c, to: [chain[i + 1].all[pick[i + 1]]], limit: Self.limit(see[n], see[m]), edges, links)[0]?.path
                for x in (n + 1)..<m { out.skip[x] = true }
            }
        }
        let all = see.indices.map { candidates(see, $0, edges) }
        var i = 0
        while i < see.count {
            guard let l = chain.last else {
                if !all[i].isEmpty { chain = [(i, all[i], all[i].map { Self.off($0, see[i]) }, all[i].map { _ in 0 })] }
                i += 1
                continue
            }
            let a = see[l.see]
            let pace = Self.pace(see, l.see)
            var next: (see: Int, all: [Candidate], cost: [Double], from: [Int])?, raw = 0.0
            // Bir iki ölçüm yola uymuyorsa sıçramadır; ötesinden sürüp sürmediğine bakılır.
            for m in i..<min(see.count, i + (see[0].foot ? 3 : Self.odd)) {
                let b = see[m], c = all[m], d = hypot(b.x - a.x, b.y - a.y)
                raw += hypot(b.x - see[m - 1].x, b.y - see[m - 1].y)
                // Gidip dönülmüşse (yolun dışında bir yer) o kısım silinmez.
                guard !c.isEmpty, m == i || raw <= 2 * d + 40 else { continue }
                var best = Array(repeating: Double.infinity, count: c.count), back = Array(repeating: 0, count: c.count)
                for (k, p) in l.all.enumerated() where l.cost[k] < .infinity {
                    for (z, r) in routes(p, to: c, limit: Self.limit(a, b), edges, links).enumerated() {
                        guard let r else { continue }
                        // O hızla gidilemeyecek yol: konum sıçramış, yan sokağa sapılmamıştır.
                        let fast = max(0, r.length - (1.5 * pace + 3) * (b.t - a.t) - 10)
                        let v = l.cost[k] + abs(r.length - d) / (4 + max(a.acc, b.acc) / 4 + d * 0.05) + fast / 2 + Self.off(c[z], b)
                        if v < best[z] { best[z] = v; back[z] = k }
                    }
                }
                if best.contains(where: { $0 < .infinity }) { next = (m, c, best, back); break }
            }
            guard let next else { close(); continue }
            chain.append(next)
            i = next.see + 1
        }
        close()
        return out
    }

    /// Yola uymayan ölçümün ötesinde en çok bu kadarına bakılır.
    private static let odd = 7

    /// O sıradaki hız (m/s): komşu ölçümlerin ortancası, sıçrama bozmaz.
    private static func pace(_ see: [See], _ i: Int) -> Double {
        let v = (max(1, i - 5)...min(see.count - 1, i + 6)).map { hypot(see[$0].x - see[$0 - 1].x, see[$0].y - see[$0 - 1].y) / max(see[$0].t - see[$0 - 1].t, 0.5) }.sorted()
        return v[v.count / 2]
    }

    /// Yolun ölçümden uzaklığı ve gidişe tersliği.
    private static func off(_ c: Candidate, _ s: See) -> Double {
        if s.stop { return c.d / 20 }
        let sigma = min(max(4, s.acc * 0.6), 40), z = c.d / sigma
        // Çok uzaktaki tek ölçüm zinciri tek başına sürüklemesin.
        return min(z * z / 2, 3 + z) + c.turn * (s.acc <= 20 ? 2 : 0.5)
    }

    /// İki ölçüm arasında yoldan en çok bu kadar gidilmiş olabilir (m).
    private static func limit(_ a: See, _ b: See) -> Double {
        hypot(b.x - a.x, b.y - a.y) * 1.5 + 30 + 2 * (a.acc + b.acc)
    }

    private func candidates(_ see: [See], _ i: Int, _ edges: [Edge], stop: Double = 80) -> [Candidate] {
        let s = see[i], r = s.stop ? stop : s.foot ? min(max(12, s.acc * 1.2), 20) : min(max(15, s.acc * 3), 120)
        // Gidiş yönü iki yandaki ölçümlerden.
        let a = see[max(0, i - 1)], b = see[min(see.count - 1, i + 1)], l = hypot(b.x - a.x, b.y - a.y)
        var out: [Candidate] = []
        for (n, e) in edges.enumerated() where s.x >= e.box.0 - r && s.y >= e.box.1 - r && s.x <= e.box.2 + r && s.y <= e.box.3 + r {
            var best = (d: Double.infinity, k: 0, u: 0.0, x: 0.0, y: 0.0)
            for k in 0..<e.line.count - 1 {
                let f = Self.foot(s.x, s.y, e.line[k], e.line[k + 1])
                if f.d < best.d { best = (f.d, k, f.u, f.x, f.y) }
            }
            guard best.d <= r else { continue }
            let p = e.line[best.k], q = e.line[best.k + 1], el = hypot(q.x - p.x, q.y - p.y)
            var turn = 0.0
            if l > 5, el > 0 {
                let c = ((q.x - p.x) * (b.x - a.x) + (q.y - p.y) * (b.y - a.y)) / (l * el)
                turn = 1 - (e.oneWay ? c : abs(c))
            }
            out.append(Candidate(edge: n, s: e.along[best.k] + best.u * el, d: best.d, at: Spot(x: best.x, y: best.y), turn: turn))
        }
        let most = s.acc > 20 ? 12 : 8
        return out.count <= most ? out : Array(out.sorted { Self.off($0, s) < Self.off($1, s) }.prefix(most))
    }

    /// Bir yerden ötekilere yolla: uzunluk ve aradaki köşeler (sınır içinde Dijkstra).
    private func routes(_ p: Candidate, to all: [Candidate], limit: Double, _ edges: [Edge], _ links: [[Int]]) -> [(length: Double, path: [Spot])?] {
        let e = edges[p.edge]
        var reach: [Int: (d: Double, edge: Int, prev: Int, fixed: Bool)] = [:]
        if e.length - p.s <= limit { reach[e.b] = (e.length - p.s, -1, -1, false) }
        if !e.oneWay, p.s <= limit, p.s < reach[e.a]?.d ?? .infinity { reach[e.a] = (p.s, -2, -1, false) }
        while let n = reach.lazy.filter({ !$0.value.fixed }).min(by: { ($0.value.d, $0.key) < ($1.value.d, $1.key) }) {
            reach[n.key]!.fixed = true
            for x in links[n.key] {
                let l = edges[x], to: Int
                if l.a == n.key { to = l.b } else if !l.oneWay { to = l.a } else { continue }
                let d = n.value.d + l.length
                if d <= limit, d < reach[to]?.d ?? .infinity { reach[to] = (d, x, n.key, false) }
            }
        }
        return all.map { c in
            let g = edges[c.edge]
            var best: (d: Double, node: Int, back: Bool)?
            if let r = reach[g.a], r.d + c.s <= limit { best = (r.d + c.s, g.a, false) }
            if !g.oneWay, let r = reach[g.b], r.d + g.length - c.s < min(best?.d ?? .infinity, limit) { best = (r.d + g.length - c.s, g.b, true) }
            if c.edge == p.edge {
                let d = c.s - p.s
                // Tek yönde azıcık geri: ölçümün titremesidir.
                if d >= 0 || !e.oneWay || d > -12, abs(d) <= best?.d ?? .infinity { return (abs(d), Self.part(g, p.s, c.s)) }
            }
            guard let best else { return nil }
            // Köşeler sondan başa toplanır.
            var path = Self.part(g, best.back ? g.length : 0, c.s), node = best.node
            path.insert(best.back ? g.line[g.line.count - 1] : g.line[0], at: 0)
            while let r = reach[node], r.edge >= 0 {
                let l = edges[r.edge], fwd = l.a == r.prev
                path = (fwd ? Array(l.line.dropLast()) : Array(l.line.dropFirst().reversed())) + path
                node = r.prev
            }
            return (best.d, Self.part(e, p.s, reach[node]!.edge == -1 ? e.length : 0) + path)
        }
    }

    /// İki yer arasındaki en kısa yol; yönü bilinen uçta gidiş yönü de tutmalı.
    func shortest(_ via: [TrackPoint], before: TrackPoint?, after: TrackPoint?, foot: Bool) -> Joint? {
        var h = Hasher()
        for p in [before, after] + via.map(Optional.some) { h.combine(p?.lat); h.combine(p?.lon) }
        h.combine(foot)
        let key = h.finalize()
        if let j = joined[key] { return j }
        let j = search(via, before, after, foot)
        joined[key] = .some(j)
        return j
    }

    private func search(_ via: [TrackPoint], _ before: TrackPoint?, _ after: TrackPoint?, _ foot: Bool) -> Joint? {
        let a = via[0], b = via[via.count - 1]
        let ky = 110_574.0, kx = 111_320 * cos(a.lat * .pi / 180)
        func see(_ p: TrackPoint, stop: Bool = false) -> See { See(x: (p.lon - a.lon) * kx, y: (p.lat - a.lat) * ky, acc: min(p.acc, 30), t: p.t, stop: stop, foot: foot) }
        let line = [see(a, stop: before == nil), see(b, stop: after == nil)], rough = via.map { see($0) }
        let d = zip(rough, rough.dropFirst()).reduce(0) { $0 + hypot($1.1.x - $1.0.x, $1.1.y - $1.0.y) }
        var edges: [Edge] = [], nodes: [RoadNet.Key: Int] = [:], links: [[Int]] = []
        load(rough, (a.lat, a.lon, kx, ky), &edges, &nodes, &links, wide: 250 + d * 0.3)
        // Kaba konumlar varsa onlardan uzaklaşan yol uzun sayılır.
        let slack = via.dropFirst().dropLast().map(\.acc).max() ?? 0
        let toll = edges.map { e -> Double in
            guard rough.count > 2 else { return 1 }
            let off = e.line.reduce(0) { s, q in s + zip(rough, rough.dropFirst()).map { Self.foot(q.x, q.y, Spot(x: $0.x, y: $0.y), Spot(x: $1.x, y: $1.y)).d }.min()! } / Double(e.line.count)
            return 1 + min(4, max(0, off - slack) / 100)
        }
        let from = before.map { candidates([see($0), line[0]], 1, edges) } ?? candidates([line[0]], 0, edges, stop: 300), to = after.map { candidates([line[1], see($0)], 0, edges) } ?? candidates([line[1]], 0, edges, stop: 300)
        let limit = (1.35 * d + 250) * (rough.count > 2 ? 2 : 1)
        var best: (cost: Double, length: Double, path: [Spot])?
        for p in from {
            for (z, r) in zip(to, far(p, to: to, limit: limit, edges, links, toll)) {
                guard let r else { continue }
                let cost = r.length + 30 * (Self.off(p, line[0]) + Self.off(z, line[1]))
                if cost < best?.cost ?? .infinity { best = (cost, r.length, [p.at] + r.path + [z.at]) }
            }
        }
        guard let best else { return nil }
        var s = 0.0, out: [(s: Double, lat: Double, lon: Double)] = [], last = Spot()
        for q in best.path {
            s += hypot(q.x - last.x, q.y - last.y)
            last = q
            out.append((s, a.lat + q.y / ky, a.lon + q.x / kx))
        }
        s += hypot(line[1].x - last.x, line[1].y - last.y)
        return Joint(length: s, corners: out)
    }

    /// `routes` gibi, ama birkaç kilometrelik arama için yığınla.
    private func far(_ p: Candidate, to all: [Candidate], limit: Double, _ edges: [Edge], _ links: [[Int]], _ toll: [Double]) -> [(length: Double, path: [Spot])?] {
        let e = edges[p.edge], k = toll[p.edge]
        var dist = Array(repeating: Double.infinity, count: links.count), via = Array(repeating: (edge: -1, prev: -1), count: links.count), fixed = Array(repeating: false, count: links.count), heap = Heap()
        dist[e.b] = (e.length - p.s) * k
        heap.push(dist[e.b], e.b)
        if !e.oneWay, p.s * k < dist[e.a] { dist[e.a] = p.s * k; via[e.a] = (-2, -1); heap.push(p.s * k, e.a) }
        while let (d, n) = heap.pop(), d <= limit {
            guard !fixed[n] else { continue }
            fixed[n] = true
            for x in links[n] {
                let l = edges[x], to: Int
                if l.a == n { to = l.b } else if !l.oneWay { to = l.a } else { continue }
                let z = d + l.length * toll[x]
                if z < dist[to] { dist[to] = z; via[to] = (x, n); heap.push(dist[to], to) }
            }
        }
        return all.map { c in
            let g = edges[c.edge]
            if c.edge == p.edge, c.s >= p.s || !e.oneWay { return (abs(c.s - p.s) * k, Self.part(g, p.s, c.s)) }
            let j = toll[c.edge], on = dist[g.a] + c.s * j, back = g.oneWay ? .infinity : dist[g.b] + (g.length - c.s) * j
            guard min(on, back) <= limit else { return nil }
            var node = on <= back ? g.a : g.b, path = [on <= back ? g.line[0] : g.line[g.line.count - 1]] + Self.part(g, on <= back ? 0 : g.length, c.s)
            while via[node].edge >= 0 {
                let l = edges[via[node].edge]
                path = (l.a == via[node].prev ? Array(l.line.dropLast()) : Array(l.line.dropFirst().reversed())) + path
                node = via[node].prev
            }
            return (min(on, back), Self.part(e, p.s, via[node].edge == -1 ? e.length : 0) + path)
        }
    }

    /// Yolun iki yeri arasındaki köşeleri (uçlar hariç).
    private static func part(_ e: Edge, _ s: Double, _ z: Double) -> [Spot] {
        let k = e.along.indices.filter { e.along[$0] > min(s, z) + 0.01 && e.along[$0] < max(s, z) - 0.01 }
        return z >= s ? k.map { e.line[$0] } : k.reversed().map { e.line[$0] }
    }

    private func load(_ see: [See], _ o: (lat: Double, lon: Double, kx: Double, ky: Double), _ edges: inout [Edge], _ nodes: inout [RoadNet.Key: Int], _ links: inout [[Int]], wide: Double = 250) {
        var cells = Set<RoadNet.Key>()
        // Yol, başladığı hücrede durur; komşudan taşabilir.
        func add(_ x: Double, _ y: Double) {
            let k = net.key(Int((o.lon + x / o.kx) * 1e5), Int((o.lat + y / o.ky) * 1e5))
            for i in -1...1 { for j in -1...1 { cells.insert(.init(x: k.x + Int32(i), y: k.y + Int32(j))) } }
        }
        for (a, b) in zip(see, see.dropFirst()) {
            let n = max(1, Int(hypot(b.x - a.x, b.y - a.y) / 1000) + 1)
            for i in 0...min(n, 200) { let u = Double(i) / Double(n); add(a.x + u * (b.x - a.x), a.y + u * (b.y - a.y)) }
        }
        // Yalnızca geçilen yerin çevresindeki yollar.
        let w = Int32((wide / 250).rounded(.up))
        var near = Set<RoadNet.Key>()
        for (a, b) in zip(see, see.dropFirst()) {
            let n = Int(hypot(b.x - a.x, b.y - a.y) / 200) + 1
            for i in 0...min(n, 1000) {
                let u = Double(i) / Double(n), x = Int32(((a.x + u * (b.x - a.x)) / 250).rounded(.down)), y = Int32(((a.y + u * (b.y - a.y)) / 250).rounded(.down))
                for dx in -w...w { for dy in -w...w { near.insert(.init(x: x + dx, y: y + dy)) } }
            }
        }
        func node(_ x: Int32, _ y: Int32) -> Int {
            let k = RoadNet.Key(x: x, y: y)
            if let n = nodes[k] { return n }
            nodes[k] = links.count
            links.append([])
            return links.count - 1
        }
        for k in cells.sorted(by: { ($0.x, $0.y) < ($1.x, $1.y) }) {
            for w in net.cell(k).ways where see[0].foot || !w.foot {
                let line = zip(w.x, w.y).map { Spot(x: (Double($0) / 1e5 - o.lon) * o.kx, y: (Double($1) / 1e5 - o.lat) * o.ky) }
                var box = (Double.infinity, Double.infinity, -Double.infinity, -Double.infinity)
                for p in line { box = (min(box.0, p.x), min(box.1, p.y), max(box.2, p.x), max(box.3, p.y)) }
                let x0 = Int32((box.0 / 250).rounded(.down)), x1 = Int32((box.2 / 250).rounded(.down)), y0 = Int32((box.1 / 250).rounded(.down)), y1 = Int32((box.3 / 250).rounded(.down))
                guard (x0...x1).contains(where: { x in (y0...y1).contains { near.contains(.init(x: x, y: $0)) } }) else { continue }
                var along = [0.0]
                for (a, b) in zip(line, line.dropFirst()) { along.append(along[along.count - 1] + hypot(b.x - a.x, b.y - a.y)) }
                let e = Edge(a: node(w.x[0], w.y[0]), b: node(w.x[w.x.count - 1], w.y[w.y.count - 1]), line: line, along: along, oneWay: w.oneWay && !see[0].foot, box: box)
                links[e.a].append(edges.count)
                if e.b != e.a { links[e.b].append(edges.count) }
                edges.append(e)
            }
        }
    }
}
