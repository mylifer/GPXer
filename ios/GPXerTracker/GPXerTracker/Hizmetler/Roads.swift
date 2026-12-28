import Foundation
import TrackerCore

/// Araçla gidilen yolu telefonun içindeki yol verisine oturtur; hiçbir yere sorulmaz.
/// Ham günlük değişmez. Ana iş parçacığında çağrılmamalı.
enum Roads {
    private static let matcher = Bundle.main.url(forResource: "yollar", withExtension: "bin")
        .flatMap { try? Data(contentsOf: $0, options: .alwaysMapped) }.flatMap(RoadNet.init).map(RoadMatcher.init)

    static func fit(_ track: [Segment]) -> [Segment] { let t = track.sane(); return matcher?.apply(t) ?? t }
}
