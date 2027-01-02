import Foundation

/// GPX'in etiketlerini baytların üstünde gezerek okur. `XMLParser` her etiket ve değer için
/// geçici nesne kurar; aylar süren, yüz binlerce noktalık dosyada telefonun belleği taşıyordu.
/// Sonucu onunkiyle aynıdır (`GPXScanTests`): sonu kesik ya da bozuk dosyada, bozulduğu yere
/// kadarki noktalar kalır.
struct GPXScan {
    private(set) var name: String?
    private(set) var creator: String?
    private(set) var segments: [[GPXReader.Point]] = []

    private typealias Bytes = UnsafeBufferPointer<UInt8>
    /// Son açılan etiketten beri görülen yazı; `plain`: içinde `&…;` açılmaz (CDATA).
    private struct Run { var from: Int, to: Int, plain: Bool }
    private enum Tag { case gpx, segment, point, time, ele, hr, name, trk, metadata, rte, other }

    private var point: GPXReader.Point?
    private var runs: [Run] = []
    private var stack: [(from: Int, to: Int, tag: Tag)] = []

    /// nil: bu dosya `XMLParser`'ın işi (başka karakter kümesi, kendi tanımları olan belge).
    init?(_ data: Data) {
        let ok = data.withUnsafeBytes { scan($0.bindMemory(to: UInt8.self)) }
        if !ok { return nil }
    }

    private mutating func scan(_ b: Bytes) -> Bool {
        let n = b.count
        var i = 0
        if n >= 2, b[0] == 0 || b[1] == 0 || b[0] >= 0xFE { return false }
        if n >= 3, b[0] == 0xEF, b[1] == 0xBB, b[2] == 0xBF { i = 3 }
        while let open = Self.find(60, b, i), open + 1 < n {
            if open > i, !stack.isEmpty { runs.append(Run(from: i, to: open, plain: false)) }
            let c = b[open + 1]
            if c == 63 { // <? … ?>
                guard let end = Self.find([63, 62], b, open + 2) else { return true }
                if Self.starts(b, open + 2, "xml"), !Self.utf8(b, open, end) { return false }
                i = end + 2
            } else if c == 33 {
                if Self.starts(b, open + 2, "--") {
                    guard let end = Self.find([45, 45, 62], b, open + 4) else { return true }
                    i = end + 3
                } else if Self.starts(b, open + 2, "[CDATA[") {
                    guard let end = Self.find([93, 93, 62], b, open + 9) else { return true }
                    runs.append(Run(from: open + 9, to: end, plain: true))
                    i = end + 3
                } else { return false }
            } else if c == 47 {
                guard let end = Self.find(62, b, open + 2) else { return true }
                var to = end
                while to > open + 2, Self.space(b[to - 1]) { to -= 1 }
                // Açılanla kapanan aynı değilse dosya buradan sonra bozuktur.
                guard let top = stack.last, top.to - top.from == to - open - 2, memcmp(b.baseAddress! + top.from, b.baseAddress! + open + 2, to - open - 2) == 0 else { return true }
                stack.removeLast()
                close(top.tag, b)
                if stack.isEmpty { return true }
                i = end + 1
            } else {
                guard let end = Self.tagEnd(b, open + 1) else { return true }
                var to = open + 1
                while to < end, !Self.space(b[to]), b[to] != 47 { to += 1 }
                let tag = Self.tag(b, open + 1, to), alone = b[end - 1] == 47
                runs.removeAll(keepingCapacity: true)
                switch tag {
                case .gpx: creator = attribute("creator", b, to, end).map { Self.text($0, b, attribute: true) }
                case .segment, .rte: segments.append([])
                case .point:
                    if let la = attribute("lat", b, to, end).flatMap({ Self.double($0, b) }), let lo = attribute("lon", b, to, end).flatMap({ Self.double($0, b) }),
                       abs(la) <= 90, abs(lo) <= 180, la != 0 || lo != 0 { point = GPXReader.Point(lat: la, lon: lo, t: nil) }
                default: break
                }
                if alone { close(tag, b); if stack.isEmpty { return true } } else { stack.append((open + 1, to, tag)) }
                i = end + 1
            }
        }
        return true
    }

    private mutating func close(_ tag: Tag, _ b: Bytes) {
        switch tag {
        case .time where point != nil:
            if let r = simple(b) { point!.t = GPXReader.time(Bytes(rebasing: b[r.from..<r.to])) } else { point!.t = GPXReader.time(joined(b)) }
        case .ele where point != nil: point!.ele = number()
        case .hr where point != nil: point!.hr = number()
        case .name where name == nil:
            if let t = stack.last?.tag, t == .trk || t == .metadata || t == .rte { name = joined(b) }
        case .point:
            if let p = point { if segments.isEmpty { segments.append([]) }; segments[segments.count - 1].append(p) }
            point = nil
        default: break
        }

        func number() -> Float? {
            let x = if let r = simple(b) { Self.float(r, b) } else { Float(joined(b)) }
            return x.flatMap { $0.isFinite ? $0 : nil }
        }
    }

    /// Yazı çoğunlukla tek ve sadedir: nesne kurmadan, yerinde okunur. nil: önce `joined` gerekir.
    private func simple(_ b: Bytes) -> Run? {
        guard runs.count == 1 else { return nil }
        var r = runs[0]
        while r.from < r.to, Self.space(b[r.from]) { r.from += 1 }
        while r.to > r.from, Self.space(b[r.to - 1]) { r.to -= 1 }
        for k in r.from..<r.to where b[k] == 38 || b[k] >= 128 { return nil }
        return r
    }

    private func joined(_ b: Bytes) -> String { runs.map { Self.text($0, b) }.joined().trimmingCharacters(in: .whitespacesAndNewlines) }

    /// Etiketin içindeki özellik.
    private func attribute(_ key: StaticString, _ b: Bytes, _ from: Int, _ end: Int) -> Run? {
        var i = from
        while i < end {
            while i < end, Self.space(b[i]) || b[i] == 47 { i += 1 }
            let a = i
            while i < end, b[i] != 61, !Self.space(b[i]) { i += 1 }
            let z = i
            while i < end, b[i] != 34, b[i] != 39 { i += 1 }
            guard i < end, let close = Self.find(b[i], b, i + 1), close < end else { return nil }
            if z - a == key.utf8CodeUnitCount, memcmp(b.baseAddress! + a, key.utf8Start, z - a) == 0 { return Run(from: i + 1, to: close, plain: false) }
            i = close + 1
        }
        return nil
    }

    // MARK: Baytlar

    private static func space(_ c: UInt8) -> Bool { c == 32 || c >= 9 && c <= 13 }

    private static func find(_ c: UInt8, _ b: Bytes, _ from: Int) -> Int? {
        guard from < b.count, let p = memchr(b.baseAddress! + from, Int32(c), b.count - from) else { return nil }
        return UnsafeRawPointer(p) - UnsafeRawPointer(b.baseAddress!)
    }

    private static func find(_ w: [UInt8], _ b: Bytes, _ from: Int) -> Int? {
        var i = from
        while let k = find(w[0], b, i), k + w.count <= b.count {
            if w.indices.allSatisfy({ b[k + $0] == w[$0] }) { return k }
            i = k + 1
        }
        return nil
    }

    private static func starts(_ b: Bytes, _ at: Int, _ w: StaticString) -> Bool {
        at + w.utf8CodeUnitCount <= b.count && memcmp(b.baseAddress! + at, w.utf8Start, w.utf8CodeUnitCount) == 0
    }

    /// Etiketi kapatan `>`; tırnak içindeki sayılmaz.
    private static func tagEnd(_ b: Bytes, _ from: Int) -> Int? {
        var i = from
        while i < b.count {
            switch b[i] {
            case 62: return i
            case 60: return nil
            case 34, 39:
                guard let q = find(b[i], b, i + 1) else { return nil }
                i = q + 1
            default: i += 1
            }
        }
        return nil
    }

    /// Belgenin başında yazan karakter kümesi.
    private static func utf8(_ b: Bytes, _ from: Int, _ to: Int) -> Bool {
        let s = String(decoding: b[from..<to], as: UTF8.self).lowercased()
        guard let r = s.range(of: "encoding") else { return true }
        let v = s[r.upperBound...].drop { $0 == "=" || $0 == "\"" || $0 == "'" || $0.isWhitespace }.prefix { $0 != "\"" && $0 != "'" }
        return ["utf-8", "utf8", "us-ascii", "ascii"].contains(String(v))
    }

    /// Ad alanı öneki sayılmaz: `gpxtpx:hr` → `hr`.
    private static func tag(_ b: Bytes, _ from: Int, _ to: Int) -> Tag {
        var a = to
        while a > from, b[a - 1] != 58 { a -= 1 }
        func it(_ w: StaticString) -> Bool { to - a == w.utf8CodeUnitCount && memcmp(b.baseAddress! + a, w.utf8Start, to - a) == 0 }
        switch to - a {
        case 2: return it("hr") ? .hr : .other
        case 3: return it("ele") ? .ele : it("rte") ? .rte : it("trk") ? .trk : it("gpx") ? .gpx : .other
        case 4: return it("time") ? .time : it("name") ? .name : .other
        case 5: return it("trkpt") || it("rtept") ? .point : .other
        case 6: return it("trkseg") ? .segment : .other
        case 8: return it("metadata") ? .metadata : .other
        default: return .other
        }
    }

    /// `41.0123456` gibi sade sayı: rakamları ve virgülden sonraki hane sayısı.
    private static func digits(_ r: Run, _ b: Bytes) -> (minus: Bool, value: UInt64, places: Int)? {
        var i = r.from, v: UInt64 = 0, places = -1, n = 0
        let minus = i < r.to && b[i] == 45
        if minus { i += 1 }
        while i < r.to {
            let c = b[i]
            if c == 46, places < 0, n > 0 { places = 0 } else if c >= 48, c <= 57, n < 18 {
                v = v * 10 + UInt64(c - 48); n += 1
                if places >= 0 { places += 1 }
            } else { return nil }
            i += 1
        }
        return n > 0 && places != 0 ? (minus, v, max(0, places)) : nil
    }

    private static let tens: [Double] = (0...22).map { k in (0..<k).reduce(1.0) { x, _ in x * 10 } }

    /// İki tam sayı da ondalıklıya kayıpsız sığınca bölümü, yazıyı okumakla aynı sonucu verir.
    private static func double(_ r: Run, _ b: Bytes) -> Double? {
        if let d = digits(r, b), d.value < 1 << 53 { let x = Double(d.value) / tens[d.places]; return d.minus ? -x : x }
        for k in r.from..<r.to where b[k] == 38 || b[k] < 32 { return Double(text(r, b, attribute: true)) }
        return Double(String(decoding: b[r.from..<r.to], as: UTF8.self))
    }

    private static func float(_ r: Run, _ b: Bytes) -> Float? {
        if let d = digits(r, b), d.value < 1 << 24, d.places <= 10 { let x = Float(d.value) / Float(tens[d.places]); return d.minus ? -x : x }
        return Float(String(decoding: b[r.from..<r.to], as: UTF8.self))
    }

    /// `&amp;` gibi yazılışlar açılır, satır sonları XML kuralına göre tekleşir.
    private static func text(_ r: Run, _ b: Bytes, attribute: Bool = false) -> String {
        var o: [UInt8] = [], i = r.from
        while i < r.to {
            let c = b[i]
            if c == 38, !r.plain, let z = find(59, b, i), z < r.to, let s = entity(String(decoding: b[(i + 1)..<z], as: UTF8.self)) {
                o += s.utf8
                i = z + 1
            } else if c == 13 {
                o.append(attribute ? 32 : 10)
                i += i + 1 < r.to && b[i + 1] == 10 ? 2 : 1
            } else { o.append(attribute && (c == 9 || c == 10) ? 32 : c); i += 1 }
        }
        return String(decoding: o, as: UTF8.self)
    }

    private static func entity(_ s: String) -> String? {
        switch s {
        case "amp": return "&"
        case "lt": return "<"
        case "gt": return ">"
        case "quot": return "\""
        case "apos": return "'"
        default:
            guard s.hasPrefix("#") else { return nil }
            let n = s.hasPrefix("#x") ? UInt32(s.dropFirst(2), radix: 16) : UInt32(s.dropFirst())
            return n.flatMap(Unicode.Scalar.init).map { String(Character($0)) }
        }
    }
}
