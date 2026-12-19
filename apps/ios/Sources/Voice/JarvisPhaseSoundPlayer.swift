import AVFAudio
import Foundation

/// Generates a quiet, local JARVIS-style status tone. It never owns or changes
/// the shared voice audio session.
@MainActor
final class JarvisPhaseSoundPlayer {
    static let enabledKey = "jarvis.sounds.enabled"
    static let volumeKey = "jarvis.sounds.volume"
    static let defaultVolume = 0.12

    private var player: AVAudioPlayer?
    private var task: Task<Void, Never>?
    private var requestedPhase: TalkPhase?
    private var microphoneMuted = false
    private var playingPhase: TalkPhase?
    private var routeObserver: NSObjectProtocol?

    init() {
        self.routeObserver = NotificationCenter.default.addObserver(
            forName: AVAudioSession.routeChangeNotification,
            object: AVAudioSession.sharedInstance(),
            queue: .main
        ) { [weak self] _ in
            Task { @MainActor in self?.refresh() }
        }
    }

    deinit {
        if let routeObserver {
            NotificationCenter.default.removeObserver(routeObserver)
        }
    }

    func update(
        phase: TalkPhase,
        enabled: Bool,
        speaking: Bool,
        userSpeaking: Bool,
        microphoneMuted: Bool)
    {
        self.microphoneMuted = microphoneMuted
        guard enabled, !speaking, !userSpeaking, phase == .thinking else {
            // Thinking ambience only. Silence while listening prevents the
            // iPhone speaker from feeding the speech recognizer.
            self.stop()
            return
        }
        self.requestedPhase = phase
        self.refresh()
        if self.task == nil {
            self.task = Task { [weak self] in
                while !Task.isCancelled {
                    try? await Task.sleep(for: .milliseconds(150))
                    guard !Task.isCancelled, let self else { return }
                    self.refresh()
                }
            }
        }
    }

    private func refresh() {
        let defaults = UserDefaults.standard
        let outputs = AVAudioSession.sharedInstance().currentRoute.outputs
        let builtInOutput = !outputs.isEmpty && outputs.allSatisfy {
            [.builtInSpeaker, .builtInReceiver].contains($0.portType)
        }
        let privateOutput = !outputs.isEmpty && outputs.allSatisfy {
            [.headphones, .bluetoothA2DP, .bluetoothHFP, .bluetoothLE].contains($0.portType)
        }
        guard defaults.bool(forKey: Self.enabledKey),
              self.requestedPhase == .thinking,
              builtInOutput || privateOutput
        else {
            self.stopPlayback()
            return
        }

        let stored = defaults.object(forKey: Self.volumeKey) as? Double ?? Self.defaultVolume
        let ceiling = builtInOutput ? 0.12 : 0.35
        let volume = Float(max(0, min(ceiling, stored)))
        guard volume > 0 else {
            self.stopPlayback()
            return
        }
        if let player = self.player, player.isPlaying {
            player.volume = volume
            return
        }
        self.stopPlayback()
        guard let player = try? AVAudioPlayer(data: Self.wave()),
              player.prepareToPlay()
        else { return }
        player.volume = volume
        player.numberOfLoops = -1
        guard player.play() else { return }
        self.player = player
        self.playingPhase = .thinking
    }

    func stop() {
        self.requestedPhase = nil
        self.task?.cancel()
        self.task = nil
        self.stopPlayback()
    }

    private func stopPlayback() {
        self.player?.stop()
        self.player = nil
        self.playingPhase = nil
    }

    /// Original two-second synthesized electronic pulse; no bundled assets,
    /// downloads, or external services.
    private static func wave() -> Data {
        let rate = 22050
        let count = rate * 2
        var data = Data()
        func ascii(_ value: String) {
            data.append(contentsOf: value.utf8)
        }
        func uint16(_ value: UInt16) {
            var little = value.littleEndian
            withUnsafeBytes(of: &little) { data.append(contentsOf: $0) }
        }
        func uint32(_ value: UInt32) {
            var little = value.littleEndian
            withUnsafeBytes(of: &little) { data.append(contentsOf: $0) }
        }

        ascii("RIFF")
        uint32(UInt32(36 + count * 2))
        ascii("WAVEfmt ")
        uint32(16)
        uint16(1)
        uint16(1)
        uint32(UInt32(rate))
        uint32(UInt32(rate * 2))
        uint16(2)
        uint16(16)
        ascii("data")
        uint32(UInt32(count * 2))

        let tau = 2 * Double.pi
        for index in 0 ..< count {
            let time = Double(index) / Double(rate)
            let fade = min(1, min(time / 0.05, (2 - time) / 0.05))
            let pulse = pow(0.5 + 0.5 * sin(tau * time), 3)
            let carrier = sin(tau * 164 * time) * 0.12
                + sin(tau * 246 * time) * 0.04
                + sin(tau * 740 * time) * 0.10 * pulse
            let sample = Int16(carrier * fade * Double(Int16.max))
            uint16(UInt16(bitPattern: sample))
        }
        return data
    }
}
