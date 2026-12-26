import Foundation
import MetricKit
import TrackerCore

/// iOS'un uygulama hakkında tuttuğu raporları (günde bir; takılma ve çökmede
/// sonraki açılışta) ham günlüğe kısa satır olarak yazar. Hiçbir yere gönderilmez.
final class SystemReport: NSObject, MXMetricManagerSubscriber, @unchecked Sendable {
    static let shared = SystemReport()

    func start() { MXMetricManager.shared.add(self) }

    func didReceive(_ payloads: [MXMetricPayload]) { write(payloads.compactMap { Diagnosis.metrics($0.jsonRepresentation()) }) }

    func didReceive(_ payloads: [MXDiagnosticPayload]) {
        let app = Bundle.main.executableURL?.lastPathComponent ?? "GPXerTracker"
        func text(_ kind: String, _ d: MXDiagnostic, _ t: MXCallStackTree) -> String? {
            Diagnosis.stack(t.jsonRepresentation(), app: app).map { "\(kind) (\(d.applicationVersion), \(d.metaData.applicationBuildVersion)): \($0)" }
        }
        write(payloads.flatMap { p in
            (p.hangDiagnostics ?? []).prefix(5).compactMap { text("takılma \($0.hangDuration)", $0, $0.callStackTree) }
                + (p.cpuExceptionDiagnostics ?? []).prefix(5).compactMap { text("çok işlemci \($0.totalCPUTime)/\($0.totalSampledTime)", $0, $0.callStackTree) }
                + (p.crashDiagnostics ?? []).prefix(5).compactMap { text("çökme \($0.exceptionType?.intValue ?? 0)/\($0.signal?.intValue ?? 0) \($0.terminationReason ?? "")", $0, $0.callStackTree) }
        })
    }

    private func write(_ lines: [String]) {
        guard !lines.isEmpty else { return }
        Task { @MainActor in for l in lines { Recorder.shared.jot(String(l.prefix(1500))) } }
    }
}
