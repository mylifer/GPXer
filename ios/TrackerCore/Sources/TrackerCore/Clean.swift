import Foundation

/// Arşiv dosyalarındaki GPS hatalarını ayıklar. Telefonun kendi kaydı bunu
/// kayıt sırasında yapar; başka cihaz ve programların dosyaları her şeyi içerebilir.
enum Clean {
    typealias Point = GPXReader.Point

    /// Birbirine bağlı parça; `air`: uçuş (yer yoluna sayılmaz).
    struct Piece { var points: [Point]; var air = false }

    /// Yerden bundan hızlı gidilmez (360 km/sa) ...
    static let ground = 100.0
    /// ... uçakla da bundan (1200 km/sa).
    static let sky = 1200 / 3.6

    static func pieces(_ segment: [Point]) -> [Piece] {
        let p = spikes(segment)
        guard p.count > 1 else { return p.isEmpty ? [] : [Piece(points: p)] }
        // Saati dakikaya yuvarlanmış dosyada aynı dakikanın noktaları sıçrama sanılmasın.
        let least = p.allSatisfy { ($0.t ?? 0).truncatingRemainder(dividingBy: 60) == 0 } ? 60.0 : 1

        enum Step { case walk, fast, cut }
        var steps = zip(p, p.dropFirst()).map { a, b -> Step in
            let d = meters(a.lat, a.lon, b.lat, b.lon)
            guard let ta = a.t, let tb = b.t else { return d > 20_000 ? .cut : .walk }
            let dt = abs(tb - ta), v = d / max(dt, least)
            // Boşluk (masaüstündeki kural: 10 dk ve 2 km'den uzun).
            if d > 2000 && dt > 600 || d > 300 && v > sky { return .cut }
            return d > 300 && v > ground ? .fast : .walk
        }
        // Saniyede bir kaydedilen uçuşta adımlar 300 m'den kısadır: hız 10 saniye
        // boyunca sürüyorsa titreme değil uçaktır.
        for k in steps.indices where steps[k] == .walk {
            guard let a = p[k].t, let b = p[k + 1].t, b > a, meters(p[k].lat, p[k].lon, p[k + 1].lat, p[k + 1].lon) / max(b - a, least) > ground else { continue }
            func far(_ n: Int) -> Bool { p[n].t.map { abs($0 - a) >= 10 } ?? true }
            let n = (k + 1..<p.count).first(where: far) ?? (0..<k).last(where: far)
            guard let n, let t = p[n].t, t != a else { continue }
            if meters(p[k].lat, p[k].lon, p[n].lat, p[n].lon) / max(abs(t - a), least) > ground { steps[k] = .fast }
        }
        // Hızlı adımlar uçak gibi düz ve uzun gidiyorsa uçuştur, değilse sıçrama.
        var i = 0
        while i < steps.count {
            guard steps[i] == .fast else { i += 1; continue }
            var j = i, path = 0.0
            while j < steps.count, steps[j] == .fast { path += meters(p[j].lat, p[j].lon, p[j + 1].lat, p[j + 1].lon); j += 1 }
            let net = meters(p[i].lat, p[i].lon, p[j].lat, p[j].lon)
            if j - i < 3 || net < 50_000 || path > 1.4 * net { for k in i..<j { steps[k] = .cut } }
            i = j
        }
        var out = [Piece(points: [p[0]])]
        for (k, s) in steps.enumerated() {
            switch s {
            case .cut: out.append(Piece(points: [p[k + 1]]))
            case .walk:
                if out[out.count - 1].air { out.append(Piece(points: [p[k]])) }
                out[out.count - 1].points.append(p[k + 1])
            case .fast:
                if !out[out.count - 1].air { out.append(Piece(points: [p[k]], air: true)) }
                out[out.count - 1].points.append(p[k + 1])
            }
        }
        return out
    }

    /// Bütün dosya: parça parça temizlenir, sonra yanlış yerde kalan parçalar atılır.
    static func pieces(_ segments: [[Point]]) -> [Piece] {
        let all = segments.flatMap(pieces), bad = strays(all.map { Span($0.points) })
        return bad.isEmpty ? all : all.indices.filter { !bad.contains($0) }.map { all[$0] }
    }

    /// Bir parçanın ya da kaydın iki ucu.
    struct Span {
        var first: Point, last: Point
        /// Yerinde duruyor (1 km'den az yayılmış).
        var still: Bool

        init(first: Point, last: Point, still: Bool) { self.first = first; self.last = last; self.still = still }
        init(_ p: [Point]) {
            first = p[0]
            last = p[p.count - 1]
            still = p.allSatisfy { meters($0.lat, $0.lon, p[0].lat, p[0].lon) < 1000 }
        }
        var seconds: Double { max(0, (last.t ?? 0) - (first.t ?? 0)) }
    }

    /// Bambaşka yerde görünüp geri dönülen parçaların sırası (telefonun bir süre
    /// başka ülkede ya da okyanusta sanılması). Zamana göre sıralı verilir.
    static func strays(_ list: [Span]) -> Set<Int> {
        func jump(_ a: Point, _ b: Point) -> Double? {
            guard let x = a.t, let y = b.t, y >= x else { return nil }
            let d = meters(a.lat, a.lon, b.lat, b.lon)
            // Uçakla gidilmiş olabilir: uzakta yalnızca uçağın da yetişemeyeceği hız hatadır.
            return d > 2000 && d / max(1, y - x) > (d > 50_000 ? 278 : ground) ? d : nil
        }
        var bad = Set<Int>(), prev: Int?, i = 0
        while i < list.count {
            defer { i += 1 }
            guard let k = prev else { prev = i; continue }
            let a = list[k].last, f = list[i].first, d = meters(a.lat, a.lon, f.lat, f.lon)
            guard d > 2000 else { prev = i; continue }
            let hit = (i + 1..<max(i + 1, min(i + 7, list.count))).first { n in
                let z = list[n - 1].last, b = list[n].first
                guard meters(a.lat, a.lon, b.lat, b.lon) < 0.2 * d, let ta = a.t, let tf = f.t, let tz = z.t, let tb = b.t, tf >= ta, tb >= tz else { return false }
                if tz - tf < 86_400, jump(a, f) != nil, jump(z, b) != nil { return true }
                // Binlerce km uzakta tek nokta: gidip gelmeye bütün süre yetmez.
                return d > 1_500_000 && list[i..<n].allSatisfy(\.still) && tb - ta < 2 * d / 230 + 14_400
            }
            if let n = hit { bad.formUnion(i..<n); i = n - 1 } else { prev = i }
        }
        // Başta ya da sonda, izin geri kalanından kopuk kısa parça.
        let good = list.indices.filter { !bad.contains($0) }
        if good.count > 1 {
            let total = good.reduce(0) { $0 + list[$1].seconds }
            func short(_ k: Int) -> Bool { list[k].seconds < (total - list[k].seconds) / 3 }
            if jump(list[good[0]].last, list[good[1]].first) != nil, short(good[0]) { bad.insert(good[0]) }
            let n = good.count
            if n > 2, jump(list[good[n - 2]].last, list[good[n - 1]].first) != nil, short(good[n - 1]) { bad.insert(good[n - 1]) }
        }
        return bad
    }

    /// İzden birkaç noktalığına uzağa çıkıp aynı yere dönen noktalar atılır.
    static func spikes(_ p: [Point]) -> [Point] {
        guard p.count > 2 else { return p }
        var out: [Point] = [], i = 0
        out.reserveCapacity(p.count)
        next: while i < p.count {
            guard let a = out.last else { out.append(p[i]); i += 1; continue }
            var near = Double.infinity, dev = 0.0, path = 0.0, last = a
            for k in 1...8 where i + k < p.count {
                let q = p[i + k - 1], d = meters(a.lat, a.lon, q.lat, q.lon)
                // Sıçramadaki her nokta uzakta olmalı; olağan nokta burada elenir.
                if d < 60 { break }
                near = min(near, d); dev = max(dev, d)
                path += meters(last.lat, last.lon, q.lat, q.lon)
                last = q
                let b = p[i + k]
                guard let ta = a.t, let tb = b.t, tb >= ta, tb - ta < 600 else { break }
                guard dev >= 200, near >= 0.3 * dev, meters(a.lat, a.lon, b.lat, b.lon) < 0.3 * near else { continue }
                let speed = (path + meters(q.lat, q.lon, b.lat, b.lon)) / max(1, tb - ta)
                if speed > max(25, 4 * usual(out, p[min(i + 8, p.count)...])) { i += k; continue next }
            }
            out.append(p[i])
            i += 1
        }
        return out
    }

    /// Çevredeki adımların ortanca hızı.
    private static func usual(_ before: [Point], _ after: ArraySlice<Point>) -> Double {
        let near = before.suffix(10) + after.prefix(10)
        let v = zip(near, near.dropFirst()).compactMap { a, b -> Double? in
            guard let x = a.t, let y = b.t else { return nil }
            return meters(a.lat, a.lon, b.lat, b.lon) / max(1, abs(y - x))
        }.sorted()
        return v.isEmpty ? 0 : v[v.count / 2]
    }
}
