import Foundation

/// Uygulamanın içindeki araç ve yaya yolları (`yollar.bin`; biçimi `deneme/araclar/yollar.py`'de).
/// Dosya belleğe eşlenir, yalnızca bakılan yerin yolları açılır. Hiçbir şey sorulmaz.
public final class RoadNet {
    /// Kavşaktan kavşağa bir yol; noktalar 1e-5 derece.
    struct Way {
        var x: [Int32], y: [Int32]
        var oneWay: Bool
        /// Yalnızca yaya girer.
        var foot: Bool
    }

    struct Cell {
        var ways: [Way] = []
    }

    struct Key: Hashable { var x: Int32, y: Int32 }

    private let data: Data
    private let x0: Int, y0: Int, nx: Int, ny: Int
    let size: Int
    private var open: [Key: Cell] = [:]
    /// Açık tutulan hücre: şehirde birkaç MB.
    private let most: Int

    public init?(_ data: Data, most: Int = 60) {
        guard data.count > 24, data.prefix(4).elementsEqual("YOL2".utf8) else { return nil }
        self.data = data
        self.most = most
        let h = (0..<5).map { Self.int(data, 4 + 4 * $0) }
        (x0, y0, size, nx, ny) = (h[0], h[1], h[2], h[3], h[4])
        guard size > 0, nx > 0, ny > 0, nx < 100_000, ny < 100_000, data.count >= 24 + 4 * (nx * ny + 1) else { return nil }
    }

    private static func int(_ d: Data, _ at: Int) -> Int {
        d.withUnsafeBytes { Int($0.loadUnaligned(fromByteOffset: at, as: Int32.self).littleEndian) }
    }

    func key(_ x: Int, _ y: Int) -> Key { Key(x: Int32((Double(x) / Double(size)).rounded(.down)), y: Int32((Double(y) / Double(size)).rounded(.down))) }

    func cell(_ k: Key) -> Cell {
        if let c = open[k] { return c }
        if open.count >= most { open.removeAll(keepingCapacity: true) }
        let c = read(k)
        open[k] = c
        return c
    }

    private func read(_ k: Key) -> Cell {
        let ox = Int(k.x) * size, oy = Int(k.y) * size, i = (ox - x0) / size, j = (oy - y0) / size
        guard ox >= x0, oy >= y0, i < nx, j < ny else { return Cell() }
        let n = j * nx + i, body = 24 + 4 * (nx * ny + 1)
        let from = body + Self.int(data, 24 + 4 * n), to = body + Self.int(data, 28 + 4 * n)
        guard from < to, to <= data.count else { return Cell() }
        return data.withUnsafeBytes { b in
            var p = from, out = Cell()
            func num() -> Int {
                var v = 0, s = 0
                while p < to, s < 56 {
                    let c = Int(b[p])
                    p += 1
                    v |= (c & 127) << s
                    if c < 128 { break }
                    s += 7
                }
                return v
            }
            func signed(_ v: Int) -> Int { v & 1 == 0 ? v / 2 : -(v / 2) - 1 }
            while p < to {
                let head = num(), one = head & 1 == 1, foot = head & 2 == 2
                var x = ox, y = oy, w = Way(x: [], y: [], oneWay: one, foot: foot)
                for _ in 0..<head / 4 {
                    guard p < to else { break }
                    let v = num()
                    x += signed(v / 2)
                    y += signed(num())
                    w.x.append(Int32(truncatingIfNeeded: x))
                    w.y.append(Int32(truncatingIfNeeded: y))
                    if v & 1 == 1, w.x.count > 1 {
                        out.ways.append(w)
                        w = Way(x: [Int32(truncatingIfNeeded: x)], y: [Int32(truncatingIfNeeded: y)], oneWay: one, foot: foot)
                    }
                }
            }
            return out
        }
    }
}
