import Foundation

/// Belleğin neye gittiği: bizim verimiz mi, haritanın çizimi mi. Sistemin `footprint`
/// aracının yaptığını uygulama kendi için yapar; telefonda başka türlü görülemiyor.
enum MemoryMap {
    /// "yığın 84 (boş 20), çizim 310, 100: 290, 2: 60": MB; sayılar sistemin bölge
    /// numaralarıdır (100 ekran kartı, 88 yüzey, 1-12 yığın).
    static func text() -> String {
        var m = malloc_statistics_t()
        malloc_zone_statistics(nil, &m)
        let mb = { (n: Double) in Int((n / 1_048_576).rounded()) }
        var info = task_vm_info_data_t(), n = mach_msg_type_number_t(MemoryLayout<task_vm_info_data_t>.size / MemoryLayout<natural_t>.size)
        _ = withUnsafeMutablePointer(to: &info) { p in
            p.withMemoryRebound(to: integer_t.self, capacity: Int(n)) { task_info(mach_task_self_, task_flavor_t(TASK_VM_INFO), $0, &n) }
        }
        let used = Double(m.size_in_use), held = Double(m.size_allocated)
        let top = regions().sorted { $0.value > $1.value }.prefix(5).filter { mb($0.value) > 3 }.map { "\($0.key): \(mb($0.value))" }
        return (["yığın \(mb(used)) (boş \(mb(held - used)))", "çizim \(mb(Double(info.ledger_tag_graphics_footprint)))"] + top).joined(separator: ", ")
    }

    /// Bölge numarası → kirlenmiş ve sıkıştırılmış bayt.
    private static func regions() -> [UInt32: Double] {
        var out: [UInt32: Double] = [:], at: vm_address_t = 0, size: vm_size_t = 0, depth: natural_t = 0
        let page = Double(vm_kernel_page_size)
        // Bölge sayısı birkaç bindir; sınır, beklenmedik durumda takılmamak içindir.
        for _ in 0..<20_000 {
            var i = vm_region_submap_info_64(), n = mach_msg_type_number_t(MemoryLayout<vm_region_submap_info_64>.size / MemoryLayout<natural_t>.size)
            let ok = withUnsafeMutablePointer(to: &i) { p in
                p.withMemoryRebound(to: Int32.self, capacity: Int(n)) { vm_region_recurse_64(mach_task_self_, &at, &size, &depth, $0, &n) }
            }
            guard ok == KERN_SUCCESS else { break }
            if i.is_submap != 0 { depth += 1; continue }
            out[i.user_tag, default: 0] += Double(i.pages_dirtied + i.pages_swapped_out) * page
            at += size
        }
        return out
    }
}
