import AVFAudio
import Foundation

/// Generates a quiet, local JARVIS-style thinking ambience. It never owns or changes
/// the shared voice audio session.
@MainActor
final class JarvisPhaseSoundPlayer {
    static let enabledKey = "jarvis.sounds.enabled"
    static let volumeKey = "jarvis.sounds.volume"
    static let styleKey = "jarvis.sounds.style"
    static let defaultVolume = 0.12
    static let defaultStyle = "reactor"

    private enum Style: String {
        case reactor
        case hologram
        case core
    }

    private var player: AVAudioPlayer?
    private var playingStyle: Style?
    private var task: Task<Void, Never>?
    private var requestedPhase: TalkPhase?

    func update(
        phase: TalkPhase,
        enabled: Bool,
        speaking: Bool,
        userSpeaking: Bool)
    {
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
        let builtInSpeaker = !outputs.isEmpty && outputs.allSatisfy {
            $0.portType == .builtInSpeaker
        }
        let enabled = defaults.object(forKey: Self.enabledKey) as? Bool ?? true
        guard enabled,
              self.requestedPhase == .thinking,
              builtInSpeaker
        else {
            self.stopPlayback()
            return
        }

        let storedVolume = defaults.object(forKey: Self.volumeKey) as? Double ?? Self.defaultVolume
        let volume = Float(max(0, min(0.12, storedVolume)))
        guard volume > 0 else {
            self.stopPlayback()
            return
        }

        let rawStyle = defaults.string(forKey: Self.styleKey) ?? Self.defaultStyle
        let style = Style(rawValue: rawStyle) ?? .reactor
        if let player = self.player, player.isPlaying, self.playingStyle == style {
            player.volume = volume
            return
        }

        self.stopPlayback()
        guard let player = try? AVAudioPlayer(data: Self.wave(for: style)),
              player.prepareToPlay()
        else { return }
        player.volume = volume
        player.numberOfLoops = -1
        guard player.play() else { return }
        self.player = player
        self.playingStyle = style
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
        self.playingStyle = nil
    }

    /// Smooth, original synthesized ambiences with no short repeating beeps.
    private static func wave(for style: Style) -> Data {
        let rate = 22050
        let duration = 4.0
        let count = Int(Double(rate) * duration)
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
            let fade = min(1, min(time / 0.18, (duration - time) / 0.18))
            let slowBreath = 0.78 + 0.22 * sin(tau * 0.25 * time)
            let sample: Double

            switch style {
            case .reactor:
                // Warm, layered low tones with a slowly moving glassy overtone.
                let drift = 5 * sin(tau * 0.125 * time)
                sample = slowBreath * (
                    0.19 * sin(tau * 82.4 * time)
                        + 0.11 * sin(tau * 123.5 * time)
                        + 0.07 * sin(tau * 164.8 * time)
                        + 0.035 * sin(tau * (329.6 + drift) * time))

            case .hologram:
                // Airy, spacious chord with gentle movement and no percussive attack.
                let shimmer = 1 + 0.06 * sin(tau * 0.18 * time)
                sample = slowBreath * (
                    0.12 * sin(tau * 196 * time)
                        + 0.10 * sin(tau * 247 * time)
                        + 0.08 * sin(tau * 294 * time)
                        + 0.045 * shimmer * sin(tau * 392 * time))

            case .core:
                // A deeper continuous computer hum with a slow spectral sweep.
                let sweep = 410 + 105 * sin(tau * 0.25 * time)
                sample = slowBreath * (
                    0.18 * sin(tau * 73.4 * time)
                        + 0.08 * sin(tau * 110 * time)
                        + 0.045 * sin(tau * sweep * time))
            }

            let pcm = Int16(max(-1, min(1, sample * fade)) * Double(Int16.max))
            uint16(UInt16(bitPattern: pcm))
        }
        return data
    }
}
