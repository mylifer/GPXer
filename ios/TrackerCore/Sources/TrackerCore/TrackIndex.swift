import Foundation

/// Binlerce izi haritada kasmadan çizmek için hazır dizin. Noktalar MapKit'in
/// düz harita ölçüsündedir (dünya 2^28 birim; 41° enlemde 1 m ≈ 9 birim).
///
/// Harita kare kare çizilir. Her kare için yalnızca oraya değen parçalara
/// bakılır, uzaktan bakınca sadeleşmiş düzey kullanılır ve daha önce geçilmiş
/// yerin üstünden bir daha geçilmez: aynı yolun bin kaydı bir kez çizilir.
public struct TrackIndex: Sendable {
    public typealias Point = SIMD2<Int32>
    public static let world = 268_435_456.0

    struct Chunk: Sendable { var from: Int32; var to: Int32; var low: Point; var high: Point }
    struct Level: Sendable {
        /// Bundan yakın noktalar birleştirilmiştir (harita birimi).
        var tolerance: Double
        var points: [Point] = []
        var chunks: [Chunk] = []
    }

    let levels: [Level]
    public let low: Point
    public let high: Point
    public var isEmpty: Bool { levels[0].points.isEmpty }

    /// Bir öbekteki en çok parça.
    private static let block = 48

    public static func project(lat: Double, lon: Double) -> Point {
        let s = min(0.9999, max(-0.9999, sin(lat * .pi / 180)))
        let x = (lon + 180) / 360 * world, y = (0.5 - log((1 + s) / (1 - s)) / (4 * .pi)) * world
        return Point(Int32(min(world, max(0, x))), Int32(min(world, max(0, y))))
    }

    /// `project`'in tersi: [enlem, boylam].
    public static func place(_ p: Point) -> [Double] {
        let y = 0.5 - Double(p.y) / world
        return [(2 * atan(exp(y * 2 * .pi)) - .pi / 2) * 180 / .pi, Double(p.x) / world * 360 - 180]
    }

    /// Bellekte tuttuğu yer (bayt).
    public var bytes: Int { levels.reduce(0) { $0 + $1.points.count * MemoryLayout<Point>.stride + $1.chunks.count * MemoryLayout<Chunk>.stride } }

    /// Bir düzeyin çizgileri art arda tek dizide: binlerce küçük dizi belleği delik deşik ediyordu.
    private struct Run {
        var points: [Point] = []
        /// Her çizginin bittiği yer.
        var ends: [Int] = []
    }

    /// - Parameter parts: parça → [enlem, boylam, enlem, boylam…]; tek tek okunur, saklanmaz
    public init(_ parts: some Sequence<[Double]>) {
        var run = Run()
        for p in parts where p.count >= 4 {
            let from = run.points.count
            for i in stride(from: 0, to: p.count - 1, by: 2) where p[i].isFinite && p[i + 1].isFinite { run.points.append(Self.project(lat: p[i], lon: p[i + 1])) }
            if run.points.count - from > 1 { run.ends.append(run.points.count) } else { run.points.removeSubrange(from...) }
        }
        var out: [Level] = []
        for t in [0, 512, 2048, 8192, 32_768, 131_072] {
            if t > 0 { run = Self.thin(run, Int32(t)) }
            out.append(Self.level(run, Double(t)))
        }
        levels = out
        var a = Point(.max, .max), b = Point(.min, .min)
        for c in out[0].chunks { a = pointwiseMin(a, c.low); b = pointwiseMax(b, c.high) }
        low = a
        high = b
    }

    /// Son tutulan noktaya `t`'den yakın noktalar atlanır; uçlar kalır.
    private static func thin(_ r: Run, _ t: Int32) -> Run {
        var out = Run(), from = 0
        out.ends.reserveCapacity(r.ends.count)
        for end in r.ends {
            var last = r.points[from]
            out.points.append(last)
            for p in r.points[(from + 1)..<(end - 1)] where abs(p.x - last.x) >= t || abs(p.y - last.y) >= t { out.points.append(p); last = p }
            out.points.append(r.points[end - 1])
            out.ends.append(out.points.count)
            from = end
        }
        return out
    }

    private static func level(_ r: Run, _ t: Double) -> Level {
        // Dizi büyürken iki katı yer ayırır: burada tam boyuna iner.
        var v = Level(tolerance: t, points: r.points.withUnsafeBufferPointer { Array($0) }), from = 0
        for end in r.ends {
            var i = from
            while i < end - 1 {
                let j = min(end - 1, i + block)
                var a = r.points[i], b = a
                for p in r.points[i...j] { a = pointwiseMin(a, p); b = pointwiseMax(b, p) }
                v.chunks.append(Chunk(from: Int32(i), to: Int32(j), low: a, high: b))
                i = j
            }
            from = end
        }
        return v
    }

    /// Bir harita karesinde çizilecek çizgiler.
    /// - Parameters:
    ///   - scale: bir harita biriminin ekran puntosu
    ///   - margin: kenardan taşan çizgi kalınlığı (punto)
    public func strokes(x: Double, y: Double, width: Double, height: Double, scale: Double, margin: Double) -> [[Point]] {
        guard !isEmpty, scale > 0 else { return [] }
        let level = levels.last { $0.tolerance * scale <= 0.5 } ?? levels[0], pad = margin / scale
        let x0 = x - pad, y0 = y - pad, x1 = x + width + pad, y1 = y + height + pad
        // Bir puntoluk hücreler: hepsi dolu olan parça yeni bir şey göstermez.
        // (2048 puntodan büyük karede hücre büyür; harita kareleri 256-1024 puntodur.)
        let cell = min(scale, 2046 / max(x1 - x0, y1 - y0)), columns = Int((x1 - x0) * cell) + 2, rows = Int((y1 - y0) * cell) + 2
        var full = [Bool](repeating: false, count: columns * rows), out: [[Point]] = []
        full.withUnsafeMutableBufferPointer { full in
            level.points.withUnsafeBufferPointer { points in
                for c in level.chunks where Double(c.high.x) >= x0 && Double(c.low.x) <= x1 && Double(c.high.y) >= y0 && Double(c.low.y) <= y1 {
                    var run: [Point] = []
                    for i in Int(c.from)..<Int(c.to) {
                        let a = points[i], b = points[i + 1]
                        if Self.mark((Double(a.x) - x0) * cell, (Double(a.y) - y0) * cell, (Double(b.x) - x0) * cell, (Double(b.y) - y0) * cell, columns, rows, full) {
                            if run.isEmpty { run.append(a) }
                            run.append(b)
                        } else if !run.isEmpty { out.append(run); run = [] }
                    }
                    if !run.isEmpty { out.append(run) }
                }
            }
        }
        return out
    }

    /// Parçanın geçtiği hücreleri doldurur; yeni hücre dolduysa `true`.
    private static func mark(_ ax: Double, _ ay: Double, _ bx: Double, _ by: Double, _ columns: Int, _ rows: Int, _ full: UnsafeMutableBufferPointer<Bool>) -> Bool {
        // Kareye göre kırpılır (Liang–Barsky): uzun yolun dışarıda kalanı gezilmez.
        let dx = bx - ax, dy = by - ay, w = Double(columns), h = Double(rows)
        var t0 = 0.0, t1 = 1.0
        for (p, q) in [(-dx, ax), (dx, w - ax), (-dy, ay), (dy, h - ay)] {
            if p == 0 { if q < 0 { return false } } else {
                let r = q / p
                if p < 0 { t0 = max(t0, r) } else { t1 = min(t1, r) }
            }
        }
        guard t0 <= t1 else { return false }
        let n = Int((max(abs(dx), abs(dy)) * (t1 - t0)).rounded(.up)), step = n > 0 ? (t1 - t0) / Double(n) : 0
        var new = false
        for k in 0...n {
            let t = t0 + Double(k) * step
            let i = min(rows - 1, max(0, Int(ay + dy * t))) * columns + min(columns - 1, max(0, Int(ax + dx * t)))
            if !full[i] { full[i] = true; new = true }
        }
        return new
    }
}
