import CoreLocation
import Photos
import TrackerCore
import UIKit

struct DayPhoto: Identifiable {
    let asset: PHAsset
    let lat: Double
    let lon: Double
    var id: String { asset.localIdentifier }
}

/// O günün fotoğrafları: konumu olan oraya, olmayan çekim saatine göre ize.
enum DayPhotos {
    static var allowed: Bool { [.authorized, .limited].contains(PHPhotoLibrary.authorizationStatus(for: .readWrite)) }
    static var canAsk: Bool { PHPhotoLibrary.authorizationStatus(for: .readWrite) == .notDetermined }
    static func ask() async { _ = await PHPhotoLibrary.requestAuthorization(for: .readWrite) }

    static func load(from: Double, to: Double, track: [Segment]) async -> [DayPhoto]? {
        let s = await PHPhotoLibrary.requestAuthorization(for: .readWrite)
        guard s == .authorized || s == .limited else { return nil }
        return await Task.detached {
            let o = PHFetchOptions()
            o.predicate = NSPredicate(format: "creationDate >= %@ AND creationDate < %@", Date(timeIntervalSince1970: from) as NSDate, Date(timeIntervalSince1970: to) as NSDate)
            o.sortDescriptors = [NSSortDescriptor(key: "creationDate", ascending: true)]
            o.fetchLimit = 200
            var out: [DayPhoto] = []
            PHAsset.fetchAssets(with: .image, options: o).enumerateObjects { a, _, _ in
                if let c = a.location?.coordinate { out.append(DayPhoto(asset: a, lat: c.latitude, lon: c.longitude)) }
                else if let t = a.creationDate?.timeIntervalSince1970, let p = track.position(at: t) { out.append(DayPhoto(asset: a, lat: p.lat, lon: p.lon)) }
            }
            return out
        }.value
    }

    static func image(_ a: PHAsset, side: CGFloat) async -> UIImage? {
        await withCheckedContinuation { c in
            let o = PHImageRequestOptions()
            o.deliveryMode = .highQualityFormat
            o.isNetworkAccessAllowed = true
            PHImageManager.default().requestImage(for: a, targetSize: CGSize(width: side, height: side), contentMode: .aspectFill, options: o) { i, _ in c.resume(returning: i) }
        }
    }
}
