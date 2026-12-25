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
        return strays(out)
    }

    /// Bir iki parça boyunca bambaşka yerde görünüp geri dönülmüşse (telefonun
    /// bir süre başka şehirde sanılması) o parçalar atılır.
    private static func strays(_ list: [Piece]) -> [Piece] {
        func jump(_ a: Point, _ b: Point) -> Double? {
            guard let x = a.t, let y = b.t else { return nil }
            let d = meters(a.lat, a.lon, b.lat, b.lon)
            return d > 2000 && d / max(1, abs(y - x)) > ground ? d : nil
        }
        var out: [Piece] = [], i = 0
        while i < list.count {
            if let a = out.last?.points.last, let d = jump(a, list[i].points[0]),
               let n = (i + 1..<min(i + 6, max(i + 1, list.count))).first(where: { k in
                   let b = list[k].points[0]
                   return jump(list[k - 1].points.last!, b) != nil && meters(a.lat, a.lon, b.lat, b.lon) < 0.2 * d
               }) {
                i = n
                continue
            }
            out.append(list[i])
            i += 1
        }
        return out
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
