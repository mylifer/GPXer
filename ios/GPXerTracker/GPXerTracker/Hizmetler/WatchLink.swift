import Foundation
import WatchConnectivity

/// Saatten nabız alır. Telefon uygulaması kapalıyken gelenler sırada bekler.
final class WatchLink: NSObject, WCSessionDelegate {
    @MainActor var onHeart: (([(t: Double, bpm: Double)]) -> Void)?

    func activate() {
        guard WCSession.isSupported() else { return }
        WCSession.default.delegate = self
        WCSession.default.activate()
    }

    func session(_ s: WCSession, didReceiveUserInfo info: [String: Any]) {
        guard let a = info["nabiz"] as? [Double], a.count % 2 == 0 else { return }
        let beats = stride(from: 0, to: a.count, by: 2).map { (t: a[$0], bpm: a[$0 + 1]) }.filter { $0.bpm > 20 && $0.bpm < 260 }
        Task { @MainActor in self.onHeart?(beats) }
    }

    func session(_ s: WCSession, activationDidCompleteWith state: WCSessionActivationState, error: Error?) {}
    func sessionDidBecomeInactive(_ s: WCSession) {}
    func sessionDidDeactivate(_ s: WCSession) { s.activate() }
}
