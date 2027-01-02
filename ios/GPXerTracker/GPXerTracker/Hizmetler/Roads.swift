import Foundation
import TrackerCore

/// Araçla gidilen yolu telefonun içindeki yol verisine oturtur; hiçbir yere sorulmaz.
/// Ham günlük değişmez. Ana iş parçacığında çağrılmamalı.
enum Roads {
    private static let file = Bundle.main.url(forResource: "yollar", withExtension: "bin").flatMap { try? Data(contentsOf: $0, options: .alwaysMapped) }
    private static let matcher = file.flatMap { RoadNet($0) }.map(RoadMatcher.init)
    /// Haritaya eklenen yollar. Yalnızca ekrandaki yere bakılır, az hücre açık kalır.
    static let ground = file.flatMap { RoadNet($0, most: 16) }.map(RoadGround.init)

    static func fit(_ track: [Segment]) -> [Segment] { let t = track.sane(); return matcher?.apply(t) ?? t }
}
