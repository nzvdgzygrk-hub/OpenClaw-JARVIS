import AVFAudio
import Foundation

/// Local, opt-in ambience. Never changes the shared voice audio session or microphone state.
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

    func update(
        phase: TalkPhase,
        enabled: Bool,
        speaking: Bool,
        userSpeaking: Bool,
        microphoneMuted: Bool)
    {
        self.microphoneMuted = microphoneMuted
        guard enabled, !speaking, !userSpeaking, phase == .thinking || phase == .listening else {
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
        // Allow very quiet ambience on the iPhone speaker while thinking only.
        // Never play continuous ambience while listening on an open speaker.
        let outputs = AVAudioSession.sharedInstance().currentRoute.outputs
        let isolatedOutput = !outputs.isEmpty && outputs.allSatisfy {
            [.headphones, .bluetoothA2DP, .bluetoothHFP, .bluetoothLE].contains($0.portType)
        }
        let builtInOutput = !outputs.isEmpty && outputs.allSatisfy {
            [.builtInSpeaker, .builtInReceiver].contains($0.portType)
        }
        guard defaults.bool(forKey: Self.enabledKey),
              let phase = self.requestedPhase,
              isolatedOutput || self.microphoneMuted || (builtInOutput && phase == .thinking)
        else {
            self.stopPlayback()
            return
        }
        let stored = defaults.object(forKey: Self.volumeKey) as? Double ?? Self.defaultVolume
        let limit = builtInOutput && !self.microphoneMuted ? 0.12 : 0.35
        let volume = Float(max(0, min(limit, stored)))
        guard volume > 0 else {
            self.stopPlayback()
            return
        }
        if self.playingPhase == phase, let player = self.player, player.isPlaying {
            player.volume = volume
            return
        }
        self.stopPlayback()
        guard let player = try? AVAudioPlayer(data: Self.wave(thinking: phase == .thinking)) else { return }
        player.volume = volume
        player.numberOfLoops = -1
        guard player.play() else { return }
        self.player = player
        self.playingPhase = phase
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

    /// Original synthesized computer ambience; no external audio or downloads.
    private static func wave(thinking: Bool) -> Data {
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
            let edge = min(1, min(time / 0.045, (2 - time) / 0.045))
            let pulse = pow(0.5 + 0.5 * sin(tau * (thinking ? 2 : 1) * time), 3)
            let base = sin(tau * 164 * time) * 0.12 + sin(tau * 246 * time) * 0.04
            let detail = sin(tau * (thinking ? 740 : 440) * time) * 0.10 * pulse
            let sample = Int16((base + detail) * edge * Double(Int16.max))
            uint16(UInt16(bitPattern: sample))
        }
        return data
    }
}
