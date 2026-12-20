import Foundation

struct JarvisSoundState {
    enum Phase {
        case inactive, listening, thinking, speaking
    }

    enum Output: Equatable {
        case silent
        case startup(Float)
        case ambience(Float)
    }

    private(set) var live = false
    private var startPending = false
    private var mutedUntil: TimeInterval = 0

    mutating func setLive(_ active: Bool) {
        guard active != self.live else { return }
        self.live = active
        self.startPending = active
        self.mutedUntil = 0
    }

    mutating func noteSpeech(now: TimeInterval, hold: TimeInterval = 0.65) {
        guard self.live else { return }
        self.startPending = false
        self.mutedUntil = max(self.mutedUntil, now + hold)
    }

    mutating func output(
        phase: Phase,
        enabled: Bool,
        startupEnabled: Bool,
        available: Bool,
        userSpeaking: Bool,
        microphoneActive: Bool,
        volume: Double,
        now: TimeInterval) -> Output
    {
        guard self.live else { return .silent }
        guard enabled else {
            self.startPending = false
            return .silent
        }
        if phase == .speaking || userSpeaking {
            self.noteSpeech(now: now)
            return .silent
        }
        guard available, phase != .inactive, now >= self.mutedUntil else { return .silent }
        let level = volume.isFinite ? max(0, min(1, volume)) : 0
        guard level > 0 else {
            self.startPending = false
            return .silent
        }
        if self.startPending {
            self.startPending = false
            if startupEnabled {
                return .startup(Float(level * (microphoneActive ? 0.18 : 0.35)))
            }
        }
        let gain = phase == .thinking ? (microphoneActive ? 0.28 : 0.45) : 0.08
        return .ambience(Float(level * gain))
    }
}
