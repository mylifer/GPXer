// GPX okumanın belleği ve süresi (Mac'te): uydurma, uzun bir dosya okunur.
// Çekirdekle birlikte derlenir: swiftc -O -module-name TrackerCore -parse-as-library okuma-olcu.swift TrackerCore/Sources/TrackerCore/*.swift
import Foundation

@main enum Olcu {
    /// Şimdiki ve o ana dek en büyük ayak izi (MB).
    static func bellek() -> (now: Int, peak: Int) {
        var i = task_vm_info_data_t(), n = mach_msg_type_number_t(MemoryLayout<task_vm_info_data_t>.size / MemoryLayout<natural_t>.size)
        _ = withUnsafeMutablePointer(to: &i) { p in p.withMemoryRebound(to: integer_t.self, capacity: Int(n)) { task_info(mach_task_self_, task_flavor_t(TASK_VM_INFO), $0, &n) } }
        return (Int(i.phys_footprint) / 1_048_576, Int(i.ledger_phys_footprint_peak) / 1_048_576)
    }

    static func main() {
        let points = Int(CommandLine.arguments[1])!, eski = CommandLine.arguments.contains("eski")
        var s = "<?xml version=\"1.0\"?><gpx version=\"1.1\" creator=\"deneme\"><trk><trkseg>\n"
        for k in 0..<points {
            s += "<trkpt lat=\"\(40 + Double(k % 90_000) * 0.00002)\" lon=\"\(29 + sin(Double(k) / 900) * 0.2)\"><ele>\(100 + k % 50).5</ele><time>2020-05-\(10 + k / 86_400 % 20)T\(String(format: "%02d:%02d:%02d", k / 3600 % 24, k / 60 % 60, k % 60))Z</time></trkpt>\n"
        }
        s += "</trkseg></trk></gpx>"
        let file = URL(fileURLWithPath: NSTemporaryDirectory()).appendingPathComponent("okuma-olcu.gpx")
        try! Data(s.utf8).write(to: file)
        let size = s.utf8.count / 1_048_576
        s = ""
        let a = bellek(), t = Date()
        var n = 0, mid = (now: 0, peak: 0)
        autoreleasepool {
            let g = eski ? GPXReader(xml: try! Data(contentsOf: file))! : GPXReader(data: try! Data(contentsOf: file))!
            n = g.segments.reduce(0) { $0 + $1.count }
            mid = bellek()
        }
        let b = bellek()
        print("OKUMA \(eski ? "XMLParser" : "GPXScan") \(n) nokta, \(size) MB dosya: \(Int(Date().timeIntervalSince(t) * 1000)) ms, önce \(a.now) MB, okurken en çok \(b.peak) MB (önceki en çok \(a.peak)), okununca \(mid.now) MB, bırakınca \(b.now) MB")
    }
}
