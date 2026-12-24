import Foundation

/// Kullanıcının Dosyalar'dan seçtiği klasör (iCloud Drive dahil). Yer imi
/// saklanır; uygulama yalnızca seçilen klasöre erişir.
struct PickedFolder {
    let key: String

    var url: URL? {
        guard let d = UserDefaults.standard.data(forKey: key) else { return nil }
        var stale = false
        guard let u = try? URL(resolvingBookmarkData: d, bookmarkDataIsStale: &stale) else { return nil }
        if stale { try? set(u) }
        return u
    }

    var isSet: Bool { UserDefaults.standard.data(forKey: key) != nil }

    func set(_ u: URL) throws {
        let ok = u.startAccessingSecurityScopedResource()
        defer { if ok { u.stopAccessingSecurityScopedResource() } }
        UserDefaults.standard.set(try u.bookmarkData(), forKey: key)
    }

    static func same(_ a: URL?, _ b: URL?) -> Bool {
        guard let a, let b else { return false }
        return a.resolvingSymlinksInPath().standardizedFileURL.path == b.resolvingSymlinksInPath().standardizedFileURL.path
    }

    func clear() { UserDefaults.standard.removeObject(forKey: key) }

    /// Klasöre erişim açıkken çalıştırır.
    func use<T>(_ body: (URL) throws -> T) throws -> T {
        guard let u = url else { throw FolderError.missing }
        let ok = u.startAccessingSecurityScopedResource()
        defer { if ok { u.stopAccessingSecurityScopedResource() } }
        return try body(u)
    }
}

enum FolderError: LocalizedError {
    case missing
    var errorDescription: String? { "Klasöre ulaşılamıyor; Ayarlar'dan yeniden seçin." }
}

enum Coordinated {
    /// iCloud dosyasını (gerekirse indirerek) okur.
    static func read(_ u: URL) throws -> Data {
        var err: NSError?, out: Result<Data, Error>?
        NSFileCoordinator().coordinate(readingItemAt: u, error: &err) { v in out = Result { try Data(contentsOf: v) } }
        if let err { throw err }
        return try out!.get()
    }

    static func write(_ d: Data, to u: URL) throws {
        var err: NSError?, out: Result<Void, Error>?
        NSFileCoordinator().coordinate(writingItemAt: u, options: .forReplacing, error: &err) { v in out = Result { try d.write(to: v, options: .atomic) } }
        if let err { throw err }
        try out!.get()
    }
}
