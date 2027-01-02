import Foundation

/// Saat Kaydırıcısı'nın ekseni. Gerçek saatle çizilince on beş dakikalık yolculuk
/// birkaç puntoya sığıyor, parmakla izlenemiyordu: duruşlar dar ve sabit boydadır,
/// kalan yeri yolculuklar paylaşır. Parçanın içinde saat düzgün akar.
public struct ScrubScale: Equatable, Sendable {
    public struct Slot: Equatable, Sendable {
        /// `items` içindeki yeri.
        public let index: Int
        public let from: Double
        public let to: Double
        public let x: Double
        public let width: Double
        public let trip: Bool
    }

    public private(set) var slots: [Slot] = []

    /// Duruşun ve kayıtsız aranın eni, parçaların arası, yolculuğun en dar hâli.
    static let narrow = 12.0, space = 2.0, least = 30.0

    /// - Parameters:
    ///   - width: cetvelin eni
    ///   - only: yalnızca bu yolculuk, baştan sona (`DayItem.id`)
    /// Gezilecek yolculuk yoksa nil.
    public init?(_ items: [DayItem], width: Double, only: String? = nil) {
        func trip(_ i: DayItem) -> Bool { if case .trip = i.kind { true } else { false } }
        guard width > 0 else { return nil }
        if let only {
            guard let k = items.firstIndex(where: { $0.id == only && trip($0) && $0.duration > 0 }) else { return nil }
            slots = [Slot(index: k, from: items[k].from, to: items[k].to, x: 0, width: width, trip: true)]
            return
        }
        let all = items.indices.filter { items[$0].duration > 0 }, trips = all.filter { trip(items[$0]) }
        guard !trips.isEmpty else { return nil }
        let rest = Double(all.count - trips.count), space = min(Self.space, width * 0.1 / Double(all.count))
        let narrow = rest > 0 ? min(Self.narrow, width * 0.35 / rest) : 0
        let room = width - narrow * rest - space * Double(all.count - 1)
        // Uzun yolculuk kısaları ezmesin: pay, sürenin kareköküyledir. En dar halden
        // azı düşen o boyda kalır, gerisi ötekilere bölünür.
        let least = min(Self.least, room / Double(trips.count))
        var wide: [Int: Double] = [:], open = trips
        while !open.isEmpty {
            let left = room - Double(wide.count) * least, sum = open.reduce(0) { $0 + items[$1].duration.squareRoot() }
            let small = open.filter { left * items[$0].duration.squareRoot() / sum < least }
            if small.isEmpty || small.count == open.count {
                for i in open { wide[i] = small.isEmpty ? left * items[i].duration.squareRoot() / sum : left / Double(open.count) }
                break
            }
            for i in small { wide[i] = least }
            open.removeAll(where: small.contains)
        }
        var x = 0.0
        for i in all {
            let w = wide[i] ?? narrow
            slots.append(Slot(index: i, from: items[i].from, to: items[i].to, x: x, width: w, trip: wide[i] != nil))
            x += w + space
        }
    }

    /// O noktadaki parça; aralıkta ve dışarıda en yakını.
    public func slot(at x: Double) -> Slot {
        slots.first { x < $0.x + $0.width + Self.space / 2 } ?? slots[slots.count - 1]
    }

    /// O noktadaki an.
    public func time(at x: Double) -> Double {
        let s = slot(at: x)
        return s.from + (s.to - s.from) * min(1, max(0, (x - s.x) / s.width))
    }

    /// O anın yeri; parçaların dışında kalan an en yakın kenardadır.
    public func x(at t: Double) -> Double {
        let s = slots.first { $0.trip && t >= $0.from && t <= $0.to } ?? slots.first { t <= $0.to } ?? slots[slots.count - 1]
        return s.x + s.width * min(1, max(0, (t - s.from) / (s.to - s.from)))
    }
}
