import HealthKit
import SwiftUI
import WatchConnectivity
import WatchKit

@main
struct WatchApp: App {
    @WKApplicationDelegateAdaptor(WatchDelegate.self) private var delegate
    var body: some Scene { WindowGroup { WorkoutView(workout: delegate.workout) } }
}

final class WatchDelegate: NSObject, WKApplicationDelegate {
    let workout = Workout()
    func applicationDidFinishLaunching() { workout.activate() }
    /// Uygulama antrenman sırasında çöktüyse sistem buradan geri verir.
    func handleActiveWorkoutRecovery() { workout.recover() }
}

/// Antrenmanı saat kaydeder (Sağlık'a yazılır); nabız telefondaki ize işlenir.
@MainActor @Observable
final class Workout: NSObject {
    private(set) var running = false
    private(set) var paused = false
    private(set) var heart: Double?
    private(set) var energy = 0.0
    private(set) var distance = 0.0
    private(set) var error: String?
    private(set) var builder: HKLiveWorkoutBuilder?

    @ObservationIgnored private let store = HKHealthStore()
    @ObservationIgnored private var session: HKWorkoutSession?
    /// Telefona gönderilmeyi bekleyen (zaman, nabız) çiftleri.
    @ObservationIgnored private var beats: [Double] = []
    @ObservationIgnored private var lastBeat = 0.0

    private static let heartType = HKQuantityType(.heartRate), energyType = HKQuantityType(.activeEnergyBurned)
    private static let walkType = HKQuantityType(.distanceWalkingRunning), bikeType = HKQuantityType(.distanceCycling)

    func activate() {
        guard WCSession.isSupported() else { return }
        WCSession.default.delegate = self
        WCSession.default.activate()
    }

    func start(_ type: HKWorkoutActivityType) async {
        error = nil
        do {
            try await store.requestAuthorization(toShare: [.workoutType(), Self.energyType, Self.walkType, Self.bikeType],
                                                 read: [Self.heartType, Self.energyType, Self.walkType, Self.bikeType])
            let c = HKWorkoutConfiguration()
            c.activityType = type
            c.locationType = .outdoor
            let s = try HKWorkoutSession(healthStore: store, configuration: c)
            let b = s.associatedWorkoutBuilder()
            b.dataSource = HKLiveWorkoutDataSource(healthStore: store, workoutConfiguration: c)
            energy = 0; distance = 0; heart = nil
            attach(s, b)
            let now = Date()
            s.startActivity(with: now)
            try await b.beginCollection(at: now)
        } catch {
            session?.end()
            session = nil; builder = nil; running = false
            self.error = error.localizedDescription
        }
    }

    func recover() {
        store.recoverActiveWorkoutSession { s, _ in
            guard let s else { return }
            Task { @MainActor in
                let b = s.associatedWorkoutBuilder()
                b.dataSource = HKLiveWorkoutDataSource(healthStore: self.store, workoutConfiguration: s.workoutConfiguration)
                self.attach(s, b)
                self.paused = s.state == .paused
            }
        }
    }

    private func attach(_ s: HKWorkoutSession, _ b: HKLiveWorkoutBuilder) {
        s.delegate = self
        b.delegate = self
        session = s
        builder = b
        running = true
        paused = false
    }

    func togglePause() { if paused { session?.resume() } else { session?.pause() } }

    func end() async {
        guard let s = session, let b = builder else { return }
        s.end()
        do {
            try await b.endCollection(at: Date())
            _ = try await b.finishWorkout()
        } catch { self.error = "Antrenman Sağlık'a yazılamadı." }
        send()
        session = nil; builder = nil; running = false; heart = nil
    }

    fileprivate func collect(_ b: HKLiveWorkoutBuilder) {
        let bpm = HKUnit.count().unitDivided(by: .minute())
        if let q = b.statistics(for: Self.heartType), let v = q.mostRecentQuantity()?.doubleValue(for: bpm), let t = q.mostRecentQuantityDateInterval()?.end.timeIntervalSince1970 {
            heart = v
            if t - lastBeat >= 5 { lastBeat = t; beats += [t.rounded(), v.rounded()] }
        }
        energy = b.statistics(for: Self.energyType)?.sumQuantity()?.doubleValue(for: .kilocalorie()) ?? energy
        distance = (b.statistics(for: Self.walkType) ?? b.statistics(for: Self.bikeType))?.sumQuantity()?.doubleValue(for: .meter()) ?? distance
        // Dakikada bir toplu gönderilir; telefon uzaktaysa sırada bekler.
        if beats.count >= 24 { send() }
    }

    private func send() {
        guard !beats.isEmpty, WCSession.default.activationState == .activated else { return }
        WCSession.default.transferUserInfo(["nabiz": beats])
        beats = []
    }
}

extension Workout: HKWorkoutSessionDelegate, HKLiveWorkoutBuilderDelegate, WCSessionDelegate {
    nonisolated func workoutSession(_ s: HKWorkoutSession, didChangeTo to: HKWorkoutSessionState, from: HKWorkoutSessionState, date: Date) {
        Task { @MainActor in self.paused = to == .paused }
    }

    nonisolated func workoutSession(_ s: HKWorkoutSession, didFailWithError e: Error) {
        Task { @MainActor in self.error = e.localizedDescription; await self.end() }
    }

    nonisolated func workoutBuilder(_ b: HKLiveWorkoutBuilder, didCollectDataOf types: Set<HKSampleType>) {
        Task { @MainActor in self.collect(b) }
    }

    nonisolated func workoutBuilderDidCollectEvent(_ b: HKLiveWorkoutBuilder) {}
    nonisolated func session(_ s: WCSession, activationDidCompleteWith state: WCSessionActivationState, error: Error?) {}
}

struct WorkoutView: View {
    let workout: Workout

    var body: some View {
        if workout.running { live } else { menu }
    }

    private var menu: some View {
        NavigationStack {
            List {
                if let e = workout.error { Text(e).font(.footnote).foregroundStyle(.orange) }
                button("Yürüyüş", "figure.walk", .walking)
                button("Koşu", "figure.run", .running)
                button("Bisiklet", "bicycle", .cycling)
            }
            .navigationTitle("GPXer")
        }
    }

    private func button(_ title: String, _ icon: String, _ type: HKWorkoutActivityType) -> some View {
        Button { Task { await workout.start(type) } } label: { Label(title, systemImage: icon) }
    }

    private var live: some View {
        TimelineView(.periodic(from: .now, by: 1)) { c in
            VStack(alignment: .leading, spacing: 4) {
                Text(Duration.seconds(workout.builder?.elapsedTime(at: c.date) ?? 0).formatted(.time(pattern: .hourMinuteSecond)))
                    .font(.title2.monospacedDigit()).foregroundStyle(workout.paused ? .secondary : .primary)
                Label(workout.heart.map { "\(Int($0))" } ?? "–", systemImage: "heart.fill").font(.title2.monospacedDigit()).foregroundStyle(.red)
                Text("\(Int(workout.energy)) kcal · \((workout.distance / 1000).formatted(.number.precision(.fractionLength(2)))) km").font(.footnote)
                Spacer()
                HStack {
                    Button { workout.togglePause() } label: { Image(systemName: workout.paused ? "play.fill" : "pause.fill") }
                        .accessibilityLabel(workout.paused ? "Sürdür" : "Duraklat")
                    Button(role: .destructive) { Task { await workout.end() } } label: { Image(systemName: "stop.fill") }.tint(.red)
                        .accessibilityLabel("Bitir")
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
        }
        .padding(.horizontal)
    }
}
