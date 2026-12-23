import AVFoundation
import Observation

/// Sesli not kaydı ve dinleme.
@MainActor @Observable
final class VoiceNote: NSObject, AVAudioPlayerDelegate {
    private(set) var recording = false
    private(set) var playing = false
    private(set) var denied = false
    @ObservationIgnored private var recorder: AVAudioRecorder?
    @ObservationIgnored private var player: AVAudioPlayer?

    func start() async -> String? {
        guard await AVAudioApplication.requestRecordPermission() else { denied = true; return nil }
        let name = "not-\(Int(Date().timeIntervalSince1970)).m4a"
        do {
            try FileManager.default.createDirectory(at: AppData.audioFolder, withIntermediateDirectories: true)
            try AVAudioSession.sharedInstance().setCategory(.playAndRecord, mode: .default, options: [.duckOthers, .defaultToSpeaker])
            try AVAudioSession.sharedInstance().setActive(true)
            let r = try AVAudioRecorder(url: AppData.audioFolder.appending(path: name), settings: [
                AVFormatIDKey: kAudioFormatMPEG4AAC, AVSampleRateKey: 22_050, AVNumberOfChannelsKey: 1, AVEncoderBitRateKey: 48_000,
            ])
            guard r.record(forDuration: 300) else { return nil }
            recorder = r
            recording = true
            return name
        } catch { return nil }
    }

    func stop() {
        recorder?.stop()
        recorder = nil
        recording = false
        try? AVAudioSession.sharedInstance().setActive(false, options: .notifyOthersOnDeactivation)
    }

    func toggle(_ file: String) {
        if playing { player?.stop(); playing = false; return }
        try? AVAudioSession.sharedInstance().setCategory(.playback)
        player = try? AVAudioPlayer(contentsOf: AppData.audioFolder.appending(path: file))
        player?.delegate = self
        playing = player?.play() ?? false
    }

    nonisolated func audioPlayerDidFinishPlaying(_ p: AVAudioPlayer, successfully: Bool) {
        Task { @MainActor in self.playing = false }
    }
}
