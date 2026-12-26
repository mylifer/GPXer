import Foundation
import Observation

/// Uygulamanın telefona yükü: işlemci, bellek, ısı. Ayarlar'da görünür ve
/// saatte bir ham günlüğe yazılır; yavaşlamanın nedeni tahmin edilmez, ölçülür.
@MainActor @Observable
final class LoadMeter {
    static let shared = LoadMeter()

    struct Hour: Codable {
        /// Saatin başı (Unix saati / 3600).
        var hour: Int
        /// Uygulama arkadayken geçen süre ve işlemci süresi (sn).
        var seconds = 0.0
        var cpu = 0.0
        /// En çok bellek (MB).
        var memory = 0.0
        /// `ProcessInfo.ThermalState`: 0 olağan … 3 kritik.
        var heat = 0
        /// Ekran açıkken geçen süre ve işlemci süresi (sn); eski kayıtlarda yok.
        var front: Double?
        var frontCPU: Double?
    }

    private(set) var hours: [Hour] = []
    @ObservationIgnored private var last: (t: Double, cpu: Double, active: Bool)?
    private static let key = "yuk"

    private init() {
        hours = UserDefaults.standard.data(forKey: Self.key).flatMap { try? JSONDecoder().decode([Hour].self, from: $0) } ?? []
    }

    /// Dakikada bir çağrılır. Saat bitince günlüğe yazılacak satırı döner.
    func sample(active: Bool) -> String? {
        let now = Date().timeIntervalSince1970, (cpu, memory) = Self.usage()
        defer { last = (now, cpu, active) }
        let hour = Int(now / 3600)
        var done: String?
        if hours.last?.hour != hour {
            done = hours.last.map(Self.text)
            hours.append(Hour(hour: hour))
            hours.removeAll { $0.hour <= hour - 24 }
        }
        let i = hours.count - 1
        // Ekran açıkken harcanan ayrı tutulur.
        if let l = last, active == l.active, now - l.t < 600 {
            let used = max(0, cpu - l.cpu)
            if active {
                hours[i].front = (hours[i].front ?? 0) + now - l.t
                hours[i].frontCPU = (hours[i].frontCPU ?? 0) + used
            } else {
                hours[i].seconds += now - l.t
                hours[i].cpu += used
            }
        }
        hours[i].memory = max(hours[i].memory, memory)
        hours[i].heat = max(hours[i].heat, ProcessInfo.processInfo.thermalState.rawValue)
        if let d = try? JSONEncoder().encode(hours) { UserDefaults.standard.set(d, forKey: Self.key) }
        return done
    }

    private static func text(_ h: Hour) -> String {
        "yük: arkada \(Int(h.seconds)) sn, işlemci \((h.cpu * 10).rounded() / 10) sn, önde \(Int(h.front ?? 0)) sn, işlemci \(((h.frontCPU ?? 0) * 10).rounded() / 10) sn, bellek \(Int(h.memory)) MB, ısı \(h.heat)"
    }

    /// "İşlemcinin %0,8'i · 64 MB"
    var summary: String {
        let s = hours.reduce(0) { $0 + $1.seconds }, c = hours.reduce(0) { $0 + $1.cpu }, m = hours.map(\.memory).max() ?? 0
        guard s > 60 else { return "Ölçülüyor…" }
        return "İşlemcinin %\((c / s * 100).formatted(.number.precision(.fractionLength(1)))) · \(Int(m)) MB"
    }

    /// Ekran açıkken: "İşlemcinin %6,1'i"
    var frontSummary: String {
        let s = hours.reduce(0) { $0 + ($1.front ?? 0) }, c = hours.reduce(0) { $0 + ($1.frontCPU ?? 0) }
        return s > 50 ? "İşlemcinin %\((c / s * 100).formatted(.number.precision(.fractionLength(1))))" : "Ölçülüyor…"
    }

    var heat: String {
        switch hours.map(\.heat).max() ?? 0 {
        case 0: "Olağan"
        case 1: "Biraz ısındı"
        case 2: "Çok ısındı"
        default: "Aşırı ısındı"
        }
    }

    /// Süreç açıldığından beri işlemci süresi (sn) ve şu anki bellek (MB).
    private static func usage() -> (cpu: Double, memory: Double) {
        var r = rusage()
        getrusage(RUSAGE_SELF, &r)
        func s(_ t: timeval) -> Double { Double(t.tv_sec) + Double(t.tv_usec) / 1e6 }
        var info = task_vm_info_data_t(), n = mach_msg_type_number_t(MemoryLayout<task_vm_info_data_t>.size / MemoryLayout<natural_t>.size)
        let ok = withUnsafeMutablePointer(to: &info) { p in
            p.withMemoryRebound(to: integer_t.self, capacity: Int(n)) { task_info(mach_task_self_, task_flavor_t(TASK_VM_INFO), $0, &n) }
        }
        return (s(r.ru_utime) + s(r.ru_stime), ok == KERN_SUCCESS ? Double(info.phys_footprint) / 1_048_576 : 0)
    }
}
