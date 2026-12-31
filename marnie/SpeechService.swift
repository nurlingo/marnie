import Foundation
import AVFoundation

@MainActor
final class SpeechService {

    let language: String
    private let synthesizer = AVSpeechSynthesizer()
    private let voice: AVSpeechSynthesisVoice

    init(language: String) {
        self.language = language
        self.voice = AVSpeechSynthesisVoice(language: language)
            ?? AVSpeechSynthesisVoice(language: AVSpeechSynthesisVoice.currentLanguageCode())!
        configureAudioSession()
    }

    func setDelegate(_ delegate: AVSpeechSynthesizerDelegate) {
        synthesizer.delegate = delegate
    }

    // --- Public API (compat) ---

    func utter(_ text: String) {
        speak(text, rate: 0.5)
    }

    func utterSlowly(_ text: String, addition: String = "") {
        let full = addition.isEmpty ? text : (text + ". " + addition)
        speak(full, rate: 0.4)
    }

    // --- Fast path helpers used by the new ViewModel ---

    func flushAndSpeak(_ text: String) {
        stopSpeakingImmediately()
        speak(text, rate: 0.5)
    }

    func flushAndSpeakSlowly(_ text: String, addition: String? = nil) {
        stopSpeakingImmediately()
        if let add = addition, !add.isEmpty {
            speak(text + "... " + add, rate: 0.4)
        } else {
            speak(text, rate: 0.4)
        }
    }

    func stop() {
        stopSpeakingImmediately()
    }

    // --- Internals ---

    private func speak(_ text: String, rate: Float) {
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return }

        let u = AVSpeechUtterance(string: trimmed)
        u.voice = voice
        u.rate = rate
        synthesizer.speak(u)  // main actor => no background dispatch needed
    }

    private func stopSpeakingImmediately() {
        if synthesizer.isSpeaking {
            synthesizer.stopSpeaking(at: .immediate)
        }
    }

    private func configureAudioSession() {
        // Helps reduce TTS start latency and avoids repeated setup costs
        let session = AVAudioSession.sharedInstance()
        do {
            try session.setCategory(.playback, mode: .default, options: [.duckOthers])
            try session.setActive(true, options: [])
        } catch {
            // Non-fatal; keep silent in production or log if you have a logger
        }
    }
}
