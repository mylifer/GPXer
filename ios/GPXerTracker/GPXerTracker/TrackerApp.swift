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

struct RootView: View {
    @Environment(Recorder.self) private var recorder
    /// Benzetici denemesi: `-sekme 1` o sekmeyle açar.
    @State private var tab = UserDefaults.standard.integer(forKey: "sekme")

    var body: some View {
        TabView(selection: $tab) {
            LiveView().tabItem { Label("Kayıt", systemImage: "location.fill") }.tag(0)
            DaysView().tabItem { Label("Günler", systemImage: "calendar") }.tag(1)
            ArchiveView().tabItem { Label("Arşiv", systemImage: "map") }.tag(2)
            SettingsView().tabItem { Label("Ayarlar", systemImage: "gearshape") }.tag(3)
        }
        // Rota izleme başlayınca kayıt ekranına dönülür.
        .onChange(of: recorder.guide?.id) { _, g in if g != nil { tab = 0 } }
    }
}

/// Sistem uygulamayı konum için arka planda açtığında pencere oluşmayabilir;
/// kayıt bu yüzden pencereye değil uygulamanın açılışına bağlıdır.
final class AppDelegate: NSObject, UIApplicationDelegate {
    let recorder = Recorder.shared

    func application(_ application: UIApplication, didFinishLaunchingWithOptions options: [UIApplication.LaunchOptionsKey: Any]? = nil) -> Bool {
        Lock.shared.start()
        recorder.appLaunched(byLocation: options?[.location] != nil)
        #if targetEnvironment(simulator)
        // Klasör seçme penceresi benzetici denemesinde kullanılamıyor: aktarma
        // ve arşiv aynı deneme klasörüne bağlanır.
        if UserDefaults.standard.bool(forKey: "deneme") {
            let d = LogStore.documents.appending(path: "deneme", directoryHint: .isDirectory)
            try? FileManager.default.createDirectory(at: d, withIntermediateDirectories: true)
            Transfer.shared.choose(d)
            Archive.shared.choose(d)
            let y = d.appending(path: "yedek", directoryHint: .isDirectory)
            try? FileManager.default.createDirectory(at: y, withIntermediateDirectories: true)
            Task { await Backup.shared.enable(folder: y, password: "deneme-parola") }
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
