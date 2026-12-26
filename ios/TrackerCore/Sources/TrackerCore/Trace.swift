import Foundation

/// Bilgisayardan gelen dosyadan bir kez okunan özet: nerede, ne zaman duruldu ve
/// çıkılan en yüksek yer. Kayıtta saklanan sade çizginin saati ve rakımı yoktur.
public struct Trace: Codable, Equatable, Sendable {
    public struct Stop: Codable, Equatable, Sendable {
        public var lat: Double, lon: Double, from: Double, to: Double
        /// Önceki duruştan buraya gidilen yol (m).
        public var run: Double
    }

    /// Kesintisiz bir parça. İlk ve son noktası da duruştur (süresi sıfır olabilir).
    public struct Piece: Codable, Equatable, Sendable {
        public var stops: [Stop]
        public var air: Bool
    }

    public struct Top: Codable, Equatable, Sendable {
        public var lat: Double, lon: Double, ele: Double
        public var t: Double?
    }

    public var pieces: [Piece]
    public var top: Top?

    /// Hesap değişince artırılır: dosyalar yeniden okunur.
    public static let rule = 1
    /// Bu kadar süre (sn) bu kadar yakında (m) kalınırsa duruştur.
    static let still = 600.0, near = 300.0

    /// Dosyası henüz okunmamış kısa kayıt: yalnızca iki ucu bilinir.
    init?(_ r: ArchiveRecord) {
        let l = r.lines.filter { $0.count >= 2 }
        guard r.air == nil, let a = r.start, let b = r.end, b - a < 43_200, let x = l.first, let z = l.last else { return nil }
        pieces = [Piece(stops: [Stop(lat: x[0], lon: x[1], from: a, to: a, run: 0), Stop(lat: z[z.count - 2], lon: z[z.count - 1], from: b, to: b, run: r.distance)], air: false)]
    }

    init(_ list: [Clean.Piece]) {
        pieces = list.compactMap { p in
            let timed = p.points.filter { $0.t != nil }
            return timed.count < 2 ? nil : Piece(stops: p.air ? Self.ends(timed) : Self.stops(timed), air: p.air)
        }
        top = Self.summit(list)
    }

    private static func ends(_ p: [GPXReader.Point]) -> [Stop] {
        let a = p[0], z = p[p.count - 1]
        return [Stop(lat: a.lat, lon: a.lon, from: a.t!, to: a.t!, run: 0), Stop(lat: z.lat, lon: z.lon, from: z.t!, to: z.t!, run: meters(a.lat, a.lon, z.lat, z.lon))]
    }

    private static func stops(_ p: [GPXReader.Point]) -> [Stop] {
        // Yol: durulan yerdeki titreme sayılmasın diye 15 m'lik adımlarla.
        var path = [0.0], kept = p[0]
        path.reserveCapacity(p.count)
        for q in p.dropFirst() {
            let d = meters(kept.lat, kept.lon, q.lat, q.lon)
            path.append(path[path.count - 1] + (d >= 15 ? d : 0))
            if d >= 15 { kept = q }
        }
        var out: [Stop] = [], at = 0.0
        func add(_ i: Int, _ j: Int) {
            out.append(Stop(lat: p[i].lat, lon: p[i].lon, from: p[i].t!, to: p[j].t!, run: path[i] - at))
            at = path[j]
        }
        var i = 0
        while i < p.count {
            var j = i, step = p.count
            while j + 1 < p.count {
                let d = meters(p[i].lat, p[i].lon, p[j + 1].lat, p[j + 1].lon)
                if d > near { break }
                j += 1
                if step == p.count, d > near / 4 { step = j }
            }
            if p[j].t! - p[i].t! >= still { add(i, j); i = j + 1; continue }
            if i == 0 { add(0, 0) }
            // Durulmayan yerde her noktaya ayrı ayrı bakılmaz.
            i = max(i + 1, min(step, j + 1))
        }
        if let l = out.last, l.to < p[p.count - 1].t! { add(p.count - 1, p.count - 1) }
        return out
    }

    /// En yüksek nokta. Tek ölçümün sıçraması rekor olmasın: peş peşe beş ölçümün
    /// ortancası alınır; uçakla çıkılan yükseklik sayılmaz.
    static func summit(_ list: [Clean.Piece]) -> Top? {
        // Yüksekliği bilmeyen cihazlar her noktaya 0 yazar.
        guard list.contains(where: { $0.points.contains { ($0.ele ?? 0) != 0 } }) else { return nil }
        let flights = list.filter(\.air).compactMap { p -> (Double, Double)? in
            guard let a = p.points.first?.t, let b = p.points.last?.t else { return nil }
            return (min(a, b) - 2700, max(a, b) + 2700)
        }
        var best: Top?
        for piece in list where !piece.air {
            let p = piece.points.filter { p in p.ele.map { $0 > -500 && $0 < 9000 } ?? false }
            guard p.count >= 5 else { continue }
            for i in 2..<p.count - 2 {
                // Noktaların hemen hepsi burada elenir.
                guard let e = p[i].ele.map(Double.init), e > best?.ele ?? 0 else { continue }
                let five = p[i - 2...i + 2].map { Double($0.ele!) }, level = five.sorted()[2]
                guard level > best?.ele ?? 0 else { continue }
                if let t = p[i].t {
                    if flights.contains(where: { t > $0.0 && t < $0.1 }) { continue }
                    if let a = p[i - 2].t, let b = p[i + 2].t, b > a {
                        let v = meters(p[i - 2].lat, p[i - 2].lon, p[i + 2].lat, p[i + 2].lon) / (b - a), climb = abs(five[4] - five[0]) / (b - a)
                        // Yerde bu hızla bu kadar dik gidilmez: kalkan ya da inen uçaktır.
                        if v > 70 || v > 45 && climb > 2 { continue }
                    }
                }
                best = Top(lat: p[i].lat, lon: p[i].lon, ele: level.rounded(), t: p[i].t)
            }
        }
        return best
    }
}

extension GPXReader {
    public func trace() -> Trace { Trace(Clean.pieces(segments)) }
}

extension [Segment] {
    /// Telefonun gününde çıkılan en yüksek yer.
    public var summit: Trace.Top? {
        Trace.summit(map { $0.points.map { GPXReader.Point(lat: $0.lat, lon: $0.lon, t: $0.t, ele: $0.ele.map(Float.init)) } }.flatMap(Clean.pieces))
    }
}
