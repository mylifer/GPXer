// GPX okumanın belleği ve süresi (Mac'te): uydurma, uzun bir dosya okunur. Yazan ve okuyan ayrı
// süreçlerdir, yoksa yazarkenki doruk okumanınkini gizler.
//   okuma-olcu yaz NOKTA dosya.gpx
//   okuma-olcu oku dosya.gpx [eski]      eski: XMLParser
// Çekirdekle birlikte derlenir: swiftc -O -module-name TrackerCore -parse-as-library okuma-olcu.swift TrackerCore/Sources/TrackerCore/*.swift
import Foundation

@main enum Olcu {
    /// Şimdiki ve o ana dek en büyük ayak izi (MB).
    static func bellek() -> (now: Int, peak: Int) {
        var i = task_vm_info_data_t(), n = mach_msg_type_number_t(MemoryLayout<task_vm_info_data_t>.size / MemoryLayout<natural_t>.size)
        _ = withUnsafeMutablePointer(to: &i) { p in p.withMemoryRebound(to: integer_t.self, capacity: Int(n)) { task_info(mach_task_self_, task_flavor_t(TASK_VM_INFO), $0, &n) } }
        return (Int(i.phys_footprint) / 1_048_576, Int(i.ledger_phys_footprint_peak) / 1_048_576)
    }

    /// İşlemci süresi (ms): makine başka işlerle doluyken de doğru.
    static func sure() -> Int {
        var u = rusage()
        getrusage(RUSAGE_SELF, &u)
        return (Int(u.ru_utime.tv_sec) + Int(u.ru_stime.tv_sec)) * 1000 + (Int(u.ru_utime.tv_usec) + Int(u.ru_stime.tv_usec)) / 1000
    }

    static func main() {
        let a = CommandLine.arguments
        if a[1] == "yaz" { yaz(Int(a[2])!, URL(fileURLWithPath: a[3])) } else { oku(URL(fileURLWithPath: a[2]), eski: a.contains("eski")) }
    }

    static func yaz(_ points: Int, _ file: URL) {
        var s = "<?xml version=\"1.0\"?><gpx version=\"1.1\" creator=\"deneme\"><trk><trkseg>\n"
        for k in 0..<points {
            // Bilgisayardaki kayıtlar çoğu kez yedi sekiz haneli yazılır.
            let la = Double(Int((40 + Double(k % 90_000) * 0.00002) * 1e7)) / 1e7, lo = Double(Int((29 + sin(Double(k) / 900) * 0.2) * 1e7)) / 1e7
            s += "<trkpt lat=\"\(la)\" lon=\"\(lo)\"><ele>\(100 + k % 50).5</ele><time>2020-05-\(10 + k / 86_400 % 20)T\(String(format: "%02d:%02d:%02d", k / 3600 % 24, k / 60 % 60, k % 60))Z</time></trkpt>\n"
        }
        try! Data((s + "</trkseg></trk></gpx>").utf8).write(to: file)
    }

    static func oku(_ file: URL, eski: Bool) {
        let once = bellek().now, t = sure()
        var n = 0, okuma = 0, okunca = (now: 0, peak: 0)
        autoreleasepool {
            let d = try! Data(contentsOf: file), g = eski ? GPXReader(xml: d)! : GPXReader(data: d)!
            n = g.segments.reduce(0) { $0 + $1.count }
            okuma = sure() - t
            okunca = bellek()
            // Uygulamanın Yolculuklar'da yaptığı iş.
            _ = g.trace()
        }
        let son = bellek()
        print("OKUMA \(eski ? "XMLParser" : "GPXScan") \(n) nokta: \(okuma) ms işlemci, duraklarla \(sure() - t); önce \(once) MB, okurken en çok \(okunca.peak), duraklarla \(son.peak), bırakınca \(son.now)")
    }
}
