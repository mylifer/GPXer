import Foundation
import TrackerCore

/// Bilgisayardan gelen kaydın ayrıntıları (hız, rakım, nabız). Yalnızca ekranı
/// açılan kayıt okunur; sonuç saklanır, dosya değişmedikçe yeniden okunmaz.
enum DetailCache {
    private struct Saved: Codable { var key: String; var detail: TrackDetail }
    private static let folder = URL.cachesDirectory.appending(path: "ayrinti", directoryHint: .isDirectory)

    /// Göreli yolun kısa ve her açılışta aynı kalan adı (FNV-1a).
    private static func file(_ id: String) -> URL {
        let h = id.utf8.reduce(UInt64(0xcbf2_9ce4_8422_2325)) { ($0 ^ UInt64($1)) &* 0x100_0000_01b3 }
        return folder.appending(path: String(h, radix: 36) + ".json")
    }

    /// Ana iş parçacığında çağrılmamalı.
    static func load(_ id: String, stamp: String, from source: PickedFolder?) -> TrackDetail? {
        let key = "\(TrackDetail.rule)|\(TimeZone.current.identifier)|\(id)|\(stamp)", at = file(id)
        if let d = try? Data(contentsOf: at), let s = try? JSONDecoder().decode(Saved.self, from: d), s.key == key { return s.detail }
        return autoreleasepool {
            guard let data = try? source?.use({ try Coordinated.read($0.appending(path: id)) }), let g = GPXReader(data: data) else { return nil }
            let out = g.detail()
            if let d = try? JSONEncoder().encode(Saved(key: key, detail: out)) {
                try? FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
                try? d.write(to: at, options: .atomic)
            }
            return out
        }
    }
}
