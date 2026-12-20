import AVFAudio
import Combine
import Foundation

@MainActor
final class JarvisPhaseSoundPlayer {
    static let enabledKey = "jarvis.sounds.enabled"
    static let volumeKey = "jarvis.sounds.level.v2"
    static let styleKey = "jarvis.sounds.selection.v2"
    static let startupKey = "jarvis.sounds.startup"
    static let defaultVolume = 0.7
    static let defaultStyle = "digital-h"

    private var state = JarvisSoundState()
    private var phase: JarvisSoundState.Phase = .inactive
    private var available = false
    private var userSpeaking = false
    private var microphoneActive = false
    private var interrupted = false
    private var ambience: AVAudioPlayer?
    private var startup: AVAudioPlayer?
    private var playingStyle: String?
    private var task: Task<Void, Never>?
    private var interruptionSubscription: AnyCancellable?

    init() {
        self.interruptionSubscription = NotificationCenter.default.publisher(
            for: AVAudioSession.interruptionNotification)
            .sink { @Sendable [weak self] notification in
                let rawType = notification.userInfo?[AVAudioSessionInterruptionTypeKey] as? UInt
                let began = rawType == AVAudioSession.InterruptionType.began.rawValue
                Task { @MainActor [weak self] in
                    self?.interrupted = began
                    self?.refresh()
                }
            }
    }

    func update(
        phase: TalkPhase,
        enabled: Bool,
        available: Bool,
        speaking: Bool,
        userSpeaking: Bool,
        microphoneActive: Bool)
    {
        self.state.setLive(enabled)
        self.available = available
        self.userSpeaking = userSpeaking
        self.microphoneActive = microphoneActive
        if speaking || phase == .speaking {
            self.phase = .speaking
        } else if phase == .thinking {
            self.phase = .thinking
        } else if phase == .listening || phase == .connecting {
            self.phase = .listening
        } else {
            self.phase = .inactive
        }
        guard enabled else {
            self.task?.cancel()
            self.task = nil
            self.startup?.stop()
            self.startup = nil
            self.ambience?.stop()
            self.ambience = nil
            self.playingStyle = nil
            return
        }
        self.refresh()
        if self.task == nil {
            self.task = Task { [weak self] in
                while !Task.isCancelled {
                    try? await Task.sleep(for: .milliseconds(50))
                    guard !Task.isCancelled, let self else { return }
                    self.refresh()
                }
            }
        }
    }

    func noteInputActivity(hold: TimeInterval = 0.65) {
        self.state.noteSpeech(now: ProcessInfo.processInfo.systemUptime, hold: hold)
        self.silence()
    }

    private func refresh() {
        let defaults = UserDefaults.standard
        let outputs = AVAudioSession.sharedInstance().currentRoute.outputs
        let speaker = !outputs.isEmpty && outputs.allSatisfy { $0.portType == .builtInSpeaker }
        let output = self.state.output(
            phase: self.phase,
            enabled: defaults.object(forKey: Self.enabledKey) as? Bool ?? true,
            startupEnabled: defaults.object(forKey: Self.startupKey) as? Bool ?? true,
            available: self.available && speaker && !self.interrupted,
            userSpeaking: self.userSpeaking,
            microphoneActive: self.microphoneActive,
            volume: defaults.object(forKey: Self.volumeKey) as? Double ?? Self.defaultVolume,
            now: ProcessInfo.processInfo.systemUptime)
        switch output {
        case .silent:
            self.silence()
        case let .startup(volume):
            self.ambience?.pause()
            self.startup = self.makePlayer("jarvis-start-g", loop: false)
            self.startup?.volume = volume
            _ = self.startup?.play()
        case let .ambience(volume):
            if let startup = self.startup, startup.isPlaying {
                if self.microphoneActive {
                    startup.volume = min(startup.volume, 0.18)
                }
                return
            }
            self.startup = nil
            let selection = defaults.string(forKey: Self.styleKey) ?? Self.defaultStyle
            let style = self.phase == .thinking && selection == "analysis-c" ? "analysis-c" : Self.defaultStyle
            if self.playingStyle != style || self.ambience == nil {
                self.ambience?.stop()
                self.ambience = self.makePlayer(style == "analysis-c" ? "jarvis-analysis-c" : "jarvis-work-h", loop: true)
                self.playingStyle = style
            }
            if let ambience = self.ambience {
                if ambience.isPlaying {
                    if abs(ambience.volume - volume) > 0.001 {
                        ambience.setVolume(volume, fadeDuration: 0.12)
                    }
                } else {
                    ambience.volume = volume
                    _ = ambience.play()
                }
            }
        }
    }

    private func silence() {
        self.startup?.stop()
        self.startup = nil
        self.ambience?.pause()
    }

    private func makePlayer(_ name: String, loop: Bool) -> AVAudioPlayer? {
        guard let url = Bundle.main.url(forResource: name, withExtension: "wav", subdirectory: "JarvisSounds"),
              let player = try? AVAudioPlayer(contentsOf: url),
              player.prepareToPlay()
        else { return nil }
        player.numberOfLoops = loop ? -1 : 0
        return player
    }
}

