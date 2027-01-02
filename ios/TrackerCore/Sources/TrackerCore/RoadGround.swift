import Foundation

/// Çizginin geçtiği ve kestiği yollar. Apple'ın haritası bazı yerde eskidir ya da eksiktir:
/// yeni açılan yoldan geçen iz boşlukta duruyor görünür. Telefonun içindeki yollardan
/// yalnızca izin yanındakiler haritaya eklenir.
///
/// Hep bakılan yer kadar iş yapar: kaydın uzunluğu sonucu etkilemez.
public final class RoadGround: @unchecked Sendable {
    private let net: RoadNet
    private let lock = NSLock()

    public init(net: RoadNet) { self.net = net }

    /// Karelerin kenarı (m); iz ile yol arasında en az 2, en çok 3 kare kadar açıklık olabilir.
    private static let side = 10.0, around = 2
    /// Çizilen başka yola değmeyen yol en az bu kadar uzun olmalı (m): otoparkın kısa aralıkları
    /// haritada boşlukta duran çizgicikler gibi görünüyordu.
    private static let alone = 80.0
    /// Bakılan yer bundan büyükse (m) bir şey çizilmez.
    public static let widest = 12_000.0

    /// - Parameters:
    ///   - lines: izler: parça → [enlem, boylam, enlem, boylam…]
    /// - Returns: yollar, aynı biçimde
    public func ways(near lines: some Sequence<[Double]>, south: Double, west: Double, north: Double, east: Double) -> [[Double]] {
        let ky = 110_574.0, kx = 111_320 * cos((south + north) / 2 * .pi / 180), w = (east - west) * kx, h = (north - south) * ky
        guard w > 0, h > 0, w <= Self.widest, h <= Self.widest else { return [] }
        let columns = Int(w / Self.side) + 1, rows = Int(h / Self.side) + 1
        var near = [Bool](repeating: false, count: columns * rows), any = false
        /// Doğru parçasının bakılan yerdeki kısmını kare kare gezer.
        func walk(_ a: (x: Double, y: Double), _ b: (x: Double, y: Double), _ visit: (Int, Int) -> Bool) {
            let dx = b.x - a.x, dy = b.y - a.y, pad = Self.side * Double(Self.around)
            var t0 = 0.0, t1 = 1.0
            for (p, q) in [(-dx, a.x + pad), (dx, w + pad - a.x), (-dy, a.y + pad), (dy, h + pad - a.y)] {
                if p == 0 { if q < 0 { return } } else if p < 0 { t0 = max(t0, q / p) } else { t1 = min(t1, q / p) }
            }
            guard t0 <= t1 else { return }
            let n = Int((hypot(dx, dy) * (t1 - t0) / Self.side).rounded(.up))
            for k in 0...n {
                let t = t0 + (n > 0 ? (t1 - t0) * Double(k) / Double(n) : 0)
                if visit(Int(((a.x + dx * t) / Self.side).rounded(.down)), Int(((a.y + dy * t) / Self.side).rounded(.down))) { return }
            }
        }
        func flat(_ la: Double, _ lo: Double) -> (x: Double, y: Double) { ((lo - west) * kx, (la - south) * ky) }
        for l in lines where l.count >= 4 {
            var a = flat(l[0], l[1])
            for i in stride(from: 2, to: l.count - 1, by: 2) {
                let b = flat(l[i], l[i + 1])
                walk(a, b) { x, y in
                    for r in stride(from: max(0, y - Self.around), through: min(rows - 1, y + Self.around), by: 1) {
                        for c in stride(from: max(0, x - Self.around), through: min(columns - 1, x + Self.around), by: 1) { near[r * columns + c] = true }
                    }
                    any = true
                    return false
                }
                a = b
            }
        }
        guard any else { return [] }
        lock.lock()
        defer { lock.unlock() }
        var found: [(line: [Double], corners: Set<Int>, long: Double)] = [], meets: [Int: Int] = [:]
        // Yol, başladığı hücrede durur; komşudan taşabilir.
        let low = net.key(Int((west * 1e5).rounded(.down)), Int((south * 1e5).rounded(.down))), high = net.key(Int((east * 1e5).rounded(.up)), Int((north * 1e5).rounded(.up)))
        for cx in (low.x - 1)...(high.x + 1) {
            for cy in (low.y - 1)...(high.y + 1) {
                for way in net.cell(.init(x: cx, y: cy)).ways where !way.foot {
                    let p = zip(way.x, way.y).map { (la: Double($1) / 1e5, lo: Double($0) / 1e5) }
                    var hit = false
                    for (a, b) in zip(p, p.dropFirst()) where !hit {
                        walk(flat(a.la, a.lo), flat(b.la, b.lo)) { x, y in
                            hit = x >= 0 && y >= 0 && x < columns && y < rows && near[y * columns + x]
                            return hit
                        }
                    }
                    guard hit else { continue }
                    let corners = Set(zip(way.x, way.y).map { Int($0) << 32 ^ Int($1) })
                    for c in corners { meets[c, default: 0] += 1 }
                    var long = 0.0
                    for (a, b) in zip(p, p.dropFirst()) { long += hypot((b.lo - a.lo) * kx, (b.la - a.la) * ky) }
                    found.append((p.flatMap { [$0.la, $0.lo] }, corners, long))
                }
            }
        }
        return found.filter { $0.long >= Self.alone || $0.corners.contains { meets[$0]! > 1 } }.map(\.line)
    }
}
