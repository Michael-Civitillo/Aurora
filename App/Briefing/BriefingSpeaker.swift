import AVFoundation
import Observation

/// Words Aurora reads aloud, and what they are, for the card shown while they are read.
struct Speech: Equatable {
    enum Kind: Equatable {
        case briefing
        case rideAlert
    }

    let kind: Kind
    let text: String
}

/// Reads the briefing and ride alerts aloud with the iPad's own voice, and keeps the
/// words on screen while it does.
@MainActor
@Observable
final class BriefingSpeaker {
    /// What is being read, or nil when nothing is.
    private(set) var speech: Speech?

    var isSpeaking: Bool {
        speech != nil
    }

    @ObservationIgnored private let synthesizer = AVSpeechSynthesizer()
    @ObservationIgnored private let listener = SpeechListener()
    @ObservationIgnored private var closing: Task<Void, Never>?
    @ObservationIgnored private var startedAt = Date.distantPast

    init() {
        synthesizer.delegate = listener
        listener.onFinish = { [weak self] in self?.spokenToTheEnd() }
    }

    func speak(_ text: String, as kind: Speech.Kind = .briefing) {
        stop()
        speech = Speech(kind: kind, text: text)
        startedAt = Date()
        guard !DemoMode.isSilent else { return }
        // Spoken audio plays even with the iPad's sound muted for alerts, and lowers any music.
        let session = AVAudioSession.sharedInstance()
        try? session.setCategory(.playback, mode: .spokenAudio, options: [.duckOthers])
        try? session.setActive(true)
        let utterance = AVSpeechUtterance(string: text)
        utterance.voice = Self.voice()
        utterance.postUtteranceDelay = 0.2
        synthesizer.speak(utterance)
        // If the voice never reports finishing, the words still leave the screen.
        let seconds = Double(text.count) / 10 + 15
        closing = Task { [weak self] in
            try? await Task.sleep(for: .seconds(seconds))
            guard !Task.isCancelled else { return }
            self?.stop()
        }
    }

    func stop() {
        closing?.cancel()
        closing = nil
        if synthesizer.isSpeaking {
            synthesizer.stopSpeaking(at: .immediate)
        }
        guard speech != nil else { return }
        speech = nil
        try? AVAudioSession.sharedInstance().setActive(false, options: .notifyOthersOnDeactivation)
    }

    /// The iPad's voice for its language, or a better one of the same language when the
    /// family has downloaded one (Settings → Accessibility → Spoken Content → Voices).
    /// Novelty voices, such as the robot ones, and Personal Voice are never chosen.
    private static func voice() -> AVSpeechSynthesisVoice? {
        let language = AVSpeechSynthesisVoice.currentLanguageCode()
        let standard = AVSpeechSynthesisVoice(language: language)
        let better = AVSpeechSynthesisVoice.speechVoices()
            .filter { voice in
                voice.language == language
                    && !voice.voiceTraits.contains(.isNoveltyVoice)
                    && !voice.voiceTraits.contains(.isPersonalVoice)
                    && voice.quality.rawValue > (standard?.quality.rawValue ?? 0)
            }
            .max { $0.quality.rawValue < $1.quality.rawValue }
        return better ?? standard
    }

    /// Leaves the words up a moment after the voice stops.
    private func spokenToTheEnd() {
        // Nothing Aurora says is over this soon: this is word of what it said before,
        // which ended just as this began.
        guard Date().timeIntervalSince(startedAt) > 1 else { return }
        closing?.cancel()
        closing = Task { [weak self] in
            try? await Task.sleep(for: .seconds(3))
            guard !Task.isCancelled else { return }
            self?.stop()
        }
    }
}

/// Hears from the speech synthesizer when it finishes.
private final class SpeechListener: NSObject, AVSpeechSynthesizerDelegate {
    var onFinish: (@MainActor () -> Void)?

    func speechSynthesizer(_ synthesizer: AVSpeechSynthesizer, didFinish utterance: AVSpeechUtterance) {
        let onFinish = onFinish
        Task { @MainActor in onFinish?() }
    }
}
