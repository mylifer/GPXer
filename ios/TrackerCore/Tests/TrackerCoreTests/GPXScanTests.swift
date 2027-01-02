import Foundation
import Testing
@testable import TrackerCore

/// Kendi okuyucumuz `XMLParser` ile aynı sonucu vermeli.
struct GPXScanTests {
    private func same(_ text: String, _ note: String = "") { same(Data(text.utf8), note) }

    private func same(_ d: Data, _ note: String = "") {
        let a = GPXReader(data: d), b = GPXReader(xml: d)
        #expect(a?.segments == b?.segments, "\(note)")
        #expect(a?.name == b?.name, "\(note)")
        #expect(a?.creator == b?.creator, "\(note)")
    }

    @Test func plainFile() throws {
        let t = """
        <?xml version="1.0" encoding="UTF-8"?>
        <gpx version="1.1" creator="A &amp; B" xmlns="http://www.topografix.com/GPX/1/1" xmlns:x="y">
          <metadata><name> Gezi &lt;1&gt; &#x131;ş </name><time>2020-05-01T00:00:00Z</time></metadata>
          <!-- <trkpt lat="1" lon="1"/> -->
          <wpt lat="5" lon="5"><name>Durak</name><ele>3</ele></wpt>
          <trk><name>İkinci</name><trkseg>
            <trkpt lat="41.1234567" lon='-29.5'><ele> 100.25 </ele><time>2020-05-01T08:00:00.5Z</time>
              <extensions><x:TPX><x:hr>120</x:hr></x:TPX></extensions></trkpt>
            <trkpt lon = "29.0000001" lat = "41"/>
            <trkpt lat="41e0" lon="+29"><ele>1e2</ele><time><![CDATA[2020-05-01T08:00:02Z]]></time></trkpt>
            <trkpt lat="0" lon="0"></trkpt><trkpt lat="91" lon="2"/><trkpt lat="x" lon="2"><ele>7</ele></trkpt><trkpt lon="2"/>
            <trkpt lat="41.2" lon="29.2"><ele>nan</ele><time>dün</time></trkpt >
          </trkseg><trkseg/><trkseg></trkseg></trk>
          <rte><rtept lat="42" lon="30"><name>x</name></rtept></rte>
        </gpx>
        <!-- son -->
        """
        let g = try #require(GPXReader(data: Data(t.utf8)))
        #expect(g.name == "Gezi <1> ış")
        #expect(g.creator == "A & B")
        #expect(g.segments.map(\.count) == [4, 1])
        #expect(g.segments[0][0] == .init(lat: 41.1234567, lon: -29.5, t: 1_588_320_000.5, ele: 100.25, hr: 120))
        #expect(g.segments[0][2].t == 1_588_320_002)
        same(t)
        same(t.replacingOccurrences(of: "\n", with: "\r\n"))
        same(Data([0xEF, 0xBB, 0xBF] + Array(t.utf8)), "BOM")
    }

    /// Okuyamadığı belgeyi `XMLParser`'a bırakır.
    @Test func otherEncodings() {
        let t = "<?xml version=\"1.0\" encoding=\"ISO-8859-9\"?><gpx><trk><name>\u{FD}</name><trkseg><trkpt lat=\"1\" lon=\"2\"/></trkseg></trk></gpx>"
        #expect(GPXScan(t.data(using: .isoLatin1)!) == nil)
        #expect(GPXScan(Data("<!DOCTYPE gpx [<!ENTITY a \"b\">]><gpx/>".utf8)) == nil)
        let wide = "<?xml version=\"1.0\" encoding=\"UTF-16\"?><gpx><trk><trkseg><trkpt lat=\"1\" lon=\"2\"/></trkseg></trk></gpx>".data(using: .utf16)!
        #expect(GPXScan(wide) == nil)
        #expect(GPXScan(Data())?.segments.isEmpty != false)
        #expect(GPXReader(data: Data()) == nil)
        #expect(GPXReader(data: Data("merhaba".utf8)) == nil)
        #expect(GPXReader(data: Data("<".utf8)) == nil)
    }

    /// Sayıyı yerinde okumak, yazıdan okumakla bit bit aynıdır.
    @Test func numbers() throws {
        var r = Rng(s: 7)
        var t = "<gpx><trk><trkseg>", want: [(Double?, Float?)] = []
        for _ in 0..<20_000 {
            let places = Int.random(in: 0...17, using: &r), e = Int.random(in: 0...9, using: &r)
            let la = String(format: "%.\(places)f", Double.random(in: -90...90, using: &r)), el = String(format: "%.\(e)f", Double.random(in: -500...9000, using: &r))
            t += "<trkpt lat=\"\(la)\" lon=\"1\"><ele>\(el)</ele></trkpt>"
            want.append((Double(la), Float(el)))
        }
        let g = try #require(GPXReader(data: Data((t + "</trkseg></trk></gpx>").utf8)))
        #expect(g.segments[0].count == want.count)
        #expect(zip(g.segments[0], want).allSatisfy { $0.lat == $1.0 && $0.ele == $1.1 })
    }

    /// Uydurma belgeler; kimi rastgele yerinden kesik ya da bozuk.
    @Test func randomFiles() {
        for seed in 0..<1500 {
            var r = Rng(s: UInt64(seed) &+ 99)
            func pick(_ a: [String]) -> String { a.randomElement(using: &r)! }
            func gap() -> String { pick(["", "", " ", "\n  ", "\r\n", "<!-- a > b <x> -->", "<?pi a?>"]) }
            var t = pick(["<?xml version='1.0'?>", "<?xml version=\"1.0\" encoding='utf-8' standalone=\"no\"?>\n", ""])
            let p = pick(["", "", "gpx:"]), ns = p.isEmpty ? "" : " xmlns:gpx='u'"
            t += "<\(p)gpx\(ns) creator=\(pick(["\"a>b\"", "'x \"y\"'", "\"&#65;&quot;\n\"", "\"\""]))>" + gap()
            for _ in 0..<Int.random(in: 0...3, using: &r) {
                let kind = pick(["trk", "trk", "rte"])
                t += "<\(p)\(kind)>" + gap()
                if Bool.random(using: &r) { t += "<\(p)name>\(pick(["Ad", " çok  uzun\r\n ad ", "a<b>x</b>c", "a<!-- y -->b", "<![CDATA[<&]]>z", "&lt;&#x11F;", ""]))</\(p)name>" + gap() }
                for _ in 0..<(kind == "trk" ? Int.random(in: 0...3, using: &r) : 1) {
                    if kind == "trk" { t += "<\(p)trkseg>" + gap() }
                    for _ in 0..<Int.random(in: 0...5, using: &r) {
                        let q = pick(["\"", "'"]), tag = p + (kind == "trk" ? "trkpt" : "rtept")
                        let la = pick(["41.\(Int.random(in: 0...9_999_999, using: &r))", "-12", "0", "95", " 4", "", "1e1", "41.00000000000000012"]), lo = pick(["29.\(Int.random(in: 0...999, using: &r))", "0", "-0.5", ".5", "5."])
                        t += "<\(tag) \(pick(["", "x='lat=\"3\"' "]))lat=\(q)\(la)\(q)\(pick([" ", "\n\t", "  "]))lon=\(q)\(lo)\(q)"
                        if Int.random(in: 0..<4, using: &r) == 0 { t += pick(["/>", " />"]) + gap(); continue }
                        t += ">" + gap()
                        for _ in 0..<Int.random(in: 0...4, using: &r) {
                            t += pick(["<\(p)ele>\(pick(["12.5", " 7 ", "-3", "x", "", "inf", "1234567.891", "4<!--c-->2"]))</\(p)ele>", "<\(p)time>2020-0\(Int.random(in: 1...9, using: &r))-11T10:1\(Int.random(in: 0...9, using: &r)):00\(pick(["Z", ".25Z", "+03:00", ""]))</\(p)time>",
                                       "<extensions><a:hr>\(Int.random(in: 40...200, using: &r))</a:hr></extensions>", "<\(p)ele/>", "<desc>a &amp; b</desc>", "<time></time>"]) + gap()
                        }
                        t += "</\(tag)>" + gap()
                    }
                    if kind == "trk" { t += "</\(p)trkseg>" + gap() }
                }
                t += "</\(p)\(kind)>" + gap()
            }
            t += "</\(p)gpx>" + pick(["", "\n", "<!-- z -->"])
            let d = Array(t.utf8)
            same(Data(d), "tohum \(seed)")
            // Etiketin bittiği yerde kesilen dosya da birebir aynıdır. Etiketin ortasında kesilince
            // `XMLParser` yarım etiketi kimi zaman tam sayar: en çok son nokta ayrılır.
            let ends = d.indices.filter { d[$0] == 62 }
            same(Data(d.prefix(ends.randomElement(using: &r)! + 1)), "kesik \(seed)")
            let cut = Data(d.prefix(Int.random(in: 0...d.count, using: &r)))
            let a = GPXReader(data: cut)?.segments.flatMap { $0 } ?? [], b = GPXReader(xml: cut)?.segments.flatMap { $0 } ?? []
            #expect(a == b || a == b.dropLast(), "yarım \(seed): \(String(decoding: cut.suffix(60), as: UTF8.self))")
        }
    }
}
