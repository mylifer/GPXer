import Foundation

/// Canlı Etkinlik'teki iki grafik: günün yükselen yolu ve saat saat gidilen yol.
/// Konum içermez; ActivityKit durumu 4 KB ile sınırladığı için küçük tutulur.
public struct DayChart: Codable, Hashable, Sendable {
    /// Bir saatte bir türle gidilen yol.
    public struct Bar: Codable, Hashable, Sendable {
        public var hour: Int
        public var mode: TravelMode
        public var meters: Int
        public init(hour: Int, mode: TravelMode, meters: Int) { self.hour = hour; self.mode = mode; self.meters = meters }
    }

    /// Çizilen ilk saat: 6; daha erken yola çıkılan günde 0.
    public var first: Int
    /// Şu an, günün saati olarak (14.5 = 14:30).
    public var now: Double
    /// Saate göre sıralı; saat başına en çok iki tür.
    public var bars: [Bar]
    /// `first`'ten başlayarak çeyrek saat sonlarında toplam yol (m); sonuncusu şu an.
    public var line: [Int]
    /// Sıradan bir günün saat başlarındaki toplamı (0…24); yeterli gün yoksa nil.
    public var usual: [Int]?

    public init(first: Int, now: Double, bars: [Bar], line: [Int], usual: [Int]?) {
        self.first = first; self.now = now; self.bars = bars; self.line = line; self.usual = usual
    }

    /// - Parameters:
    ///   - today: yalnızca bugünün izi
    ///   - items: bugünün akışı (ulaşım türleri buradan)
    ///   - midnight: günün başı
    public init(today: [Segment], items: [DayItem], midnight: Double, now t: Double, usual: [Int]?) {
        var quarters = [Double](repeating: 0, count: 96), hours: [Int: [TravelMode: Double]] = [:], k = 0
        let trips = items.compactMap { i -> (from: Double, to: Double, mode: TravelMode)? in if case .trip(let m) = i.kind { (i.from, i.to, m) } else { nil } }
        for s in today {
            for (a, b) in zip(s.points, s.points.dropFirst()) {
                let d = meters(a.lat, a.lon, b.lat, b.lon), mid = (a.t + b.t) / 2
                guard d > 0 else { continue }
                let q = min(95, max(0, Int((mid - midnight) / 900)))
                quarters[q] += d
                while k + 1 < trips.count, trips[k].to < mid { k += 1 }
                hours[q / 4, default: [:]][k < trips.count ? trips[k].mode : .foot, default: 0] += d
            }
        }
        now = min(24, max(0, (t - midnight) / 3600))
        first = now < 6 || quarters[..<24].contains { $0 > 0 } ? 0 : 6
        bars = hours.keys.sorted().flatMap { h in
            hours[h]!.filter { $0.value >= 10 }.sorted { $0.value > $1.value }.prefix(2)
                .sorted { $0.key.rawValue < $1.key.rawValue }.map { Bar(hour: h, mode: $0.key, meters: Int($0.value)) }
        }
        var sum = 0.0, out = [0]
        for q in (first * 4)..<max(first * 4 + 1, min(96, Int((now * 4).rounded(.up)))) { sum += quarters[q]; out.append(Int(sum)) }
        line = out
        self.usual = usual
    }

    /// Sıradan günün bu saatine göre fark (m).
    public var difference: Double? {
        guard let usual, usual.count == 25, let have = line.last else { return nil }
        let h = min(23, Int(now)), f = now - Double(h)
        return Double(have) - (Double(usual[h]) * (1 - f) + Double(usual[h + 1]) * f)
    }

    /// Son günlerin ortalaması. Uçuşlu gün sayılmaz: tek uçuş ortalamayı ezer.
    /// - Parameter days: yeniden eskiye
    public static func usual(_ days: some Sequence<DaySummary>, before today: String, timeZone: TimeZone = .current) -> [Int]? {
        let list = days.lazy.filter { $0.day < today && !$0.trips.contains { $0.mode == .flight } }.prefix(30)
        var sum = [Double](repeating: 0, count: 25), n = 0.0
        var cal = Calendar(identifier: .gregorian)
        cal.timeZone = timeZone
        for d in list {
            let p = d.day.split(separator: "-").compactMap { Int($0) }
            guard p.count == 3, let start = cal.date(from: DateComponents(year: p[0], month: p[1], day: p[2]))?.timeIntervalSince1970 else { continue }
            n += 1
            for t in d.trips {
                for h in 1...24 {
                    let at = start + Double(h) * 3600
                    sum[h] += h == 24 || at >= t.to ? t.meters : at <= t.from ? 0 : t.meters * (at - t.from) / (t.to - t.from)
                }
            }
        }
        return n < 5 ? nil : sum.map { Int($0 / n) }
    }
}
