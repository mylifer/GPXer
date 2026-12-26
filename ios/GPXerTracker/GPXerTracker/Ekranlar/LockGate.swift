import LocalAuthentication
import SwiftUI
import UIKit

/// Face ID kilidi. Ayrı ve en üstteki bir pencere örter; böylece açık not ya da
/// paylaşma sayfası da uygulama değiştiricide görünmez. Kayıt kilitten etkilenmez.
@MainActor
final class Lock {
    static let shared = Lock()
    static let key = "kilit"
    private var enabled: Bool { UserDefaults.standard.bool(forKey: Self.key) }
    private var locked = true
    private var asking = false
    private var window: UIWindow?

    func start() {
        let c = NotificationCenter.default
        c.addObserver(forName: UIScene.willDeactivateNotification, object: nil, queue: .main) { [weak self] n in
            MainActor.assumeIsolated { self?.cover(n.object as? UIWindowScene) }
        }
        c.addObserver(forName: UIScene.didEnterBackgroundNotification, object: nil, queue: .main) { [weak self] _ in
            MainActor.assumeIsolated { self?.locked = true }
        }
        c.addObserver(forName: UIScene.didActivateNotification, object: nil, queue: .main) { [weak self] n in
            MainActor.assumeIsolated { self?.activated(n.object as? UIWindowScene) }
        }
    }

    private func cover(_ scene: UIWindowScene?) {
        guard enabled, window == nil, let scene else { return }
        let w = UIWindow(windowScene: scene)
        w.windowLevel = .alert + 1
        w.overrideUserInterfaceStyle = scene.windows.first?.overrideUserInterfaceStyle ?? .unspecified
        w.rootViewController = UIHostingController(rootView: LockView { [weak self] in self?.unlock() })
        w.isHidden = false
        window = w
    }

    private func activated(_ scene: UIWindowScene?) {
        guard enabled else { locked = false; window = nil; Splash.shared.play(); return }
        if locked { cover(scene); unlock() } else { window = nil; Splash.shared.play() }
    }

    private func unlock() {
        guard locked else { window = nil; return }
        guard !asking else { return }
        asking = true
        Task {
            if await Self.ask("Kayıtlarınızı görmek için") { locked = false; window = nil; Splash.shared.play() }
            asking = false
        }
    }

    static func ask(_ why: String) async -> Bool {
        (try? await LAContext().evaluatePolicy(.deviceOwnerAuthentication, localizedReason: why)) ?? false
    }
}

private struct LockView: View {
    let open: () -> Void
    var body: some View {
        VStack(spacing: 16) {
            Image(systemName: "lock.fill").font(.largeTitle).foregroundStyle(.secondary)
            Button("Kilidi Aç", action: open).buttonStyle(.borderedProminent)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(.background)
    }
}
