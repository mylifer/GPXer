import Foundation
import TrackerCore

/// Bilgisayardan gelen kaydın ayrıntıları (hız, rakım, nabız). Yalnızca ekranı
/// açılan kayıt okunur; sonuç saklanır, dosya değişmedikçe yeniden okunmaz.
enum DetailCache {
    private struct Saved<T: Codable>: Codable { var key: String; var detail: T }
    private static let folder = URL.cachesDirectory.appending(path: "ayrinti", directoryHint: .isDirectory)

    /// Göreli yolun kısa ve her açılışta aynı kalan adı (FNV-1a).
    private static func file(_ id: String) -> URL {
        let h = id.utf8.reduce(UInt64(0xcbf2_9ce4_8422_2325)) { ($0 ^ UInt64($1)) &* 0x100_0000_01b3 }
        return folder.appending(path: String(h, radix: 36) + ".json")
    }

    /// Ana iş parçacığında çağrılmamalı.
    static func load(_ id: String, stamp: String, from source: PickedFolder?) -> TrackDetail? {
        read(id, name: id, stamp: stamp, from: source) { $0.detail() }
    }

    /// Çok günlük kaydın tek günü.
    static func load(_ id: String, day: String, stamp: String, from source: PickedFolder?) -> DayPart? {
        read(id, name: id + "#" + day, stamp: stamp, from: source) { $0.day(day) }
    }

    /// Çok günlük kaydın gün gün ilçeleri ve uçuşları.
    static func days(_ id: String, stamp: String, from source: PickedFolder?, _ districts: Districts?, _ airports: Airports?) -> RecordDays? {
        // Grafiklerin kuralı değişince aylar süren dosyalar yeniden okunmasın: kendi sayısı adındadır.
        read(id, name: id + "#gunler1-\(districts != nil)", stamp: stamp, from: source, rule: 1) { $0.days(districts: districts, airports: airports) }
    }

    private static func read<T: Codable>(_ id: String, name: String, stamp: String, from source: PickedFolder?, rule: Int = TrackDetail.rule, _ make: (GPXReader) -> T?) -> T? {
        let key = "\(rule)|\(TimeZone.current.identifier)|\(name)|\(stamp)", at = file(name)
        if let d = try? Data(contentsOf: at), let s = try? JSONDecoder().decode(Saved<T>.self, from: d), s.key == key { return s.detail }
        return autoreleasepool {
            guard let data = try? source?.use({ try Coordinated.read($0.appending(path: id)) }), let g = GPXReader(data: data), let out = make(g) else { return nil }
            if let d = try? JSONEncoder().encode(Saved(key: key, detail: out)) {
                try? FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
                try? d.write(to: at, options: .atomic)
            }
            return out
        }
    }
}
