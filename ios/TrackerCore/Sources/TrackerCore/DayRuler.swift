import Foundation

/// Gün akışının saat cetveli: her satırın çubuğu ve yazısı nerede duracak.
/// Uzun süren uzun görünür; ilk çıkıştan önceki ve son varıştan sonraki
/// saatler kısaltılır. Yalnızca hesap; çizim uygulamadadır.
public struct DayRuler: Equatable, Sendable {
    public struct Mark: Equatable, Sendable {
        /// `items` içindeki yeri.
        public let index: Int
        public let top: Double
        public let height: Double
        /// Yazının ortası; sığmayan kısa yolculukta yoktur.
        public let label: Double?
    }

    public struct Hour: Equatable, Sendable {
        public let hour: Int
        public let y: Double
    }

    public private(set) var marks: [Mark] = []
    public private(set) var hours: [Hour] = []
    public private(set) var height = 0.0

    /// - Parameter unit: bir yazı satırının boyu (yazı boyutu ayarıyla büyür)
    public init(_ items: [DayItem], unit: Double = 24, timeZone: TimeZone = .current) {
        guard let first = items.first, let last = items.last else { return }
        let moves = items.filter { $0.kind != .stay }
        guard items.count > 1, let out = moves.first, let back = moves.last else {
            // Bütün gün aynı yerde ya da günün ilk yolculuğu sürüyor: tek satır.
            marks = items.indices.map { Mark(index: $0, top: Double($0) * 2 * unit, height: 2 * unit, label: (Double($0) * 2 + 1) * unit) }
            height = Double(items.count) * 2 * unit
            return
        }
        let from = max(first.from, out.from - 2400), to = max(min(last.to, back.to + 2400), from + 60)
        // Kısa duruşların üst üste geldiği günde cetvel açılır ki yazılar kaymasın.
        for hour in [2.1, 3, 4] {
            let k = hour * unit / 3600
            let y = { (t: Double) in (min(max(t, from), to) - from) * k }
            var bottom = -Double.infinity, slid = 0.0
            marks = items.enumerated().map { i, x in
                let a = y(x.from), h = y(x.to) - a, middle = a + h / 2
                var label: Double?
                // Son satır bugün şu anda olandır: yeni başladıysa da yazısı görünür.
                if x.kind == .stay || h >= 0.85 * unit || i == items.count - 1 {
                    label = max(middle, bottom + unit, unit / 2)
                    slid = max(slid, label! - middle)
                    bottom = label!
                }
                return Mark(index: i, top: a, height: h, label: label)
            }
            height = max(y(to), bottom + unit / 2)
            var cal = Calendar(identifier: .gregorian)
            cal.timeZone = timeZone
            hours = []
            var t = (cal.dateInterval(of: .hour, for: Date(timeIntervalSince1970: from))?.end ?? Date(timeIntervalSince1970: from)).timeIntervalSince1970
            while t < to {
                hours.append(Hour(hour: cal.component(.hour, from: Date(timeIntervalSince1970: t)), y: y(t)))
                t += 3600
            }
            if slid <= unit { break }
        }
    }
}
