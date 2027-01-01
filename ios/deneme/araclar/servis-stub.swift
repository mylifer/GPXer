import Foundation
import Observation
import TrackerCore
class NSFileCoordinator { struct R: OptionSet { let rawValue: Int; static let forReplacing = R(rawValue: 1) }
 func coordinate(readingItemAt u: URL, error: inout NSError?, _ f: (URL) -> Void) { f(u) }
 func coordinate(writingItemAt u: URL, options: R, error: inout NSError?, _ f: (URL) -> Void) { f(u) } }
extension URL { func startAccessingSecurityScopedResource() -> Bool { true }; func stopAccessingSecurityScopedResource() {}
 init(resolvingBookmarkData d: Data, bookmarkDataIsStale: inout Bool) throws { self = URL(filePath: "") }; func bookmarkData() throws -> Data { Data() } }
func autoreleasepool<T>(_ f: () throws -> T) rethrows -> T { try f() }
extension Data.WritingOptions { static var completeFileProtectionUntilFirstUserAuthentication: Data.WritingOptions { [] } }
enum Alerts { @MainActor static func newDistrict(_ s: String, known: Bool, last: Double?) {}; static func transfer(_ s: String) {}; static func route(_ a: String, _ b: String) {} }
extension URL { static var cachesDirectory: URL { temporaryDirectory }; static var applicationSupportDirectory: URL { temporaryDirectory } }

@MainActor final class Recorder {
    static let shared = Recorder()
    @discardableResult func live(start: Bool = false, again: Bool = false) -> Task<Void, Never>? { nil }
}
@MainActor final class Backup { static let shared = Backup(); func folderChanged() {} }
@MainActor final class HealthRoutes { static let shared = HealthRoutes(); var records: [ArchiveRecord] = []; func load() async {}
 nonisolated static func url(_ id: String) -> URL { URL(filePath: id) } }
