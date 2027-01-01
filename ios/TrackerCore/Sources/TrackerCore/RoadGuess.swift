import Foundation

/// Tahminin belli olması: uydunun olmadığı yerde çizgi en olası yoldan geçer, ama
/// ölçülmemiştir. O kısımlar işaretlenir ki kesin yolla karışmasın.
extension RoadMatcher {
    /// Arka arkaya iki ölçüm en az bu kadar aralıklıysa (sn, m) aradaki yol tahmindir.
    static let blind = (time: 20.0, way: 100.0)

    static func marked(_ fit: [TrackPoint], _ raw: [TrackPoint]) -> [TrackPoint] {
        var out = fit, k = 0
        for (a, b) in zip(raw, raw.dropFirst()) where b.t - a.t >= blind.time && meters(a.lat, a.lon, b.lat, b.lon) >= blind.way {
            while k < out.count, out[k].t <= a.t { k += 1 }
            while k < out.count, out[k].t <= b.t { out[k].guess = true; k += 1 }
        }
        return out
    }
}

extension [Segment] {
    /// Verilen aralığın çizgileri (enlem, boylam, enlem…): ölçülen ve tahmin edilen kısımlar.
    public func drawn(from: Double, to: Double) -> (sure: [[Double]], guessed: [[Double]]) {
        var sure: [[Double]] = [], guessed: [[Double]] = []
        for s in self {
            var line: [Double] = [], last: TrackPoint?, blind = false
            func end() { if line.count >= 4 { if blind { guessed.append(line) } else { sure.append(line) } } }
            for p in s.points where p.t >= from && p.t <= to {
                if let l = last, (p.guess == true) != blind {
                    end()
                    line = [l.lat, l.lon]
                    blind.toggle()
                }
                line += [p.lat, p.lon]
                // Aralığın ilk noktasına gelen yol aralığın dışındadır.
                last = p
            }
            end()
        }
        return (sure, guessed)
    }
}
