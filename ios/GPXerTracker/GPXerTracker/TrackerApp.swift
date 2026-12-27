import SwiftUI
import UIKit

@main
struct TrackerApp: App {
    @UIApplicationDelegateAdaptor(AppDelegate.self) private var delegate
    @Environment(\.scenePhase) private var phase

    var body: some Scene {
        WindowGroup {
            RootView().environment(delegate.recorder)
        }
        .onChange(of: phase) { _, p in
            delegate.recorder.sceneChanged(active: p == .active)
        }
    }
}

/// Sistem uygulamayı konum için arka planda açtığında pencere oluşmayabilir;
/// kayıt bu yüzden pencereye değil uygulamanın açılışına bağlıdır.
final class AppDelegate: NSObject, UIApplicationDelegate {
    let recorder = Recorder.shared

    func application(_ application: UIApplication, didFinishLaunchingWithOptions options: [UIApplication.LaunchOptionsKey: Any]? = nil) -> Bool {
        Splash.shared.start()
        Lock.shared.start()
        SystemReport.shared.start()
        Alerts.start()
        LoadMeter.shared.watch()
        recorder.appLaunched(byLocation: options?[.location] != nil)
        #if targetEnvironment(simulator)
        // Klasör seçme penceresi benzetici denemesinde kullanılamıyor: GPXer
        // klasörü kodla seçilir, arşiv de onunla açılır.
        if UserDefaults.standard.bool(forKey: "deneme") {
            let d = LogStore.documents.appending(path: "deneme", directoryHint: .isDirectory)
            try? FileManager.default.createDirectory(at: d, withIntermediateDirectories: true)
            Transfer.shared.choose(d)
            let y = d.appending(path: "yedek", directoryHint: .isDirectory)
            try? FileManager.default.createDirectory(at: y, withIntermediateDirectories: true)
            // `-parolasiz YES`: yedek GPXer klasörüne kendiliğinden yazılır. Klasör
            // seçilince başlayan yedek bitmeden parola konamaz ya da kaldırılamaz.
            Task {
                while Backup.shared.busy { try? await Task.sleep(for: .milliseconds(300)) }
                if !UserDefaults.standard.bool(forKey: "parolasiz") { await Backup.shared.enable(folder: y, password: "deneme-parola") } else if Backup.shared.sealed { Backup.shared.unseal() }
            }
        }
        if UserDefaults.standard.bool(forKey: "rota") {
            recorder.startGuide(name: "Deneme rotası", line: [(41.0082, 28.9784), (41.0122, 28.9760), (41.0170, 28.9740), (41.0400, 28.9800)])
        }
        if UserDefaults.standard.bool(forKey: "pdf") {
            Task {
                guard let j = AppData.shared.journeys.first else { return }
                let c = await JourneyContent.load(j), to = LogStore.documents.appending(path: "deneme")
                for u in [try await JourneyExport.pdf(c), try await JourneyExport.image(c)] { try Data(contentsOf: u).write(to: to.appending(path: "gezi.\(u.pathExtension)")) }
            }
        }
        if UserDefaults.standard.bool(forKey: "geriyukleAcik") {
            Task {
                for _ in 0..<60 where !AppData.shared.ready || Backup.shared.busy { try? await Task.sleep(for: .seconds(1)) }
                _ = await Backup.shared.restoreOpen()
            }
        }
        if UserDefaults.standard.bool(forKey: "geriyukle") {
            Task { _ = await Backup.shared.restore(folder: LogStore.documents.appending(path: "deneme/yedek"), password: "deneme-parola") }
        }
        #endif
        return true
    }

    func applicationWillTerminate(_ application: UIApplication) {
        recorder.appWillTerminate()
    }
}
