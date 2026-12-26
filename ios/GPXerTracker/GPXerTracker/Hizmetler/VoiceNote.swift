import AVFoundation
import Observation

/// Sesli not kaydı ve dinleme.
@MainActor @Observable
final class VoiceNote: NSObject, AVAudioPlayerDelegate, AVAudioRecorderDelegate {
    private(set) var recording = false
    private(set) var playing = false
    private(set) var denied = false
    @ObservationIgnored private var recorder: AVAudioRecorder?
    @ObservationIgnored private var player: AVAudioPlayer?
    @ObservationIgnored private var closed = false

    override init() {
        super.init()
        NotificationCenter.default.addObserver(self, selector: #selector(interrupted), name: AVAudioSession.interruptionNotification, object: nil)
    }

    func start() async -> String? {
        guard await AVAudioApplication.requestRecordPermission() else { denied = true; return nil }
        // İzin sorulurken ekran kapandıysa kayıt başlamaz.
        guard !closed, !recording else { return nil }
        if playing { endPlaying() }
        let name = "not-\(Int(Date().timeIntervalSince1970)).m4a"
        do {
            try FileManager.default.createDirectory(at: AppData.audioFolder, withIntermediateDirectories: true)
            try AVAudioSession.sharedInstance().setCategory(.playAndRecord, mode: .default, options: [.duckOthers, .defaultToSpeaker])
            try AVAudioSession.sharedInstance().setActive(true)
            let r = try AVAudioRecorder(url: AppData.audioFolder.appending(path: name), settings: [
                AVFormatIDKey: kAudioFormatMPEG4AAC, AVSampleRateKey: 22_050, AVNumberOfChannelsKey: 1, AVEncoderBitRateKey: 48_000,
            ])
            r.delegate = self
            guard r.record(forDuration: 300) else { release(); return nil }
            recorder = r
            recording = true
            return name
        } catch { release(); return nil }
    }

    func stop() {
        guard recording else { return }
        recorder?.stop()
        recorder = nil
        recording = false
        release()
    }

    /// Ekran kapanıyor: kayıt da dinleme de biter.
    func close() {
        closed = true
        stop()
        if playing { endPlaying() }
    }

    func toggle(_ file: String) {
        if playing { endPlaying(); return }
        try? AVAudioSession.sharedInstance().setCategory(.playback)
        player = try? AVAudioPlayer(contentsOf: AppData.audioFolder.appending(path: file))
        player?.delegate = self
        playing = player?.play() ?? false
    }

    private func endPlaying() {
        player?.stop()
        player = nil
        playing = false
        release()
    }

    /// Susturulan müzik kaldığı yerden sürsün.
    private func release() {
        try? AVAudioSession.sharedInstance().setActive(false, options: .notifyOthersOnDeactivation)
    }

    nonisolated func audioPlayerDidFinishPlaying(_ p: AVAudioPlayer, successfully: Bool) {
        let id = ObjectIdentifier(p)
        Task { @MainActor in if let q = self.player, ObjectIdentifier(q) == id { self.endPlaying() } }
    }

    /// Beş dakikalık sınır dolunca kayıt kendiliğinden biter.
    nonisolated func audioRecorderDidFinishRecording(_ r: AVAudioRecorder, successfully: Bool) {
        let id = ObjectIdentifier(r)
        Task { @MainActor in if let q = self.recorder, ObjectIdentifier(q) == id { self.stop() } }
    }

    /// Telefon çaldı: kayıt o ana dek olanla biter.
    @objc nonisolated private func interrupted(_ n: Notification) {
        guard n.userInfo?[AVAudioSessionInterruptionTypeKey] as? UInt == AVAudioSession.InterruptionType.began.rawValue else { return }
        Task { @MainActor in
            self.stop()
            if self.playing { self.endPlaying() }
        }
    }
}
