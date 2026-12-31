import SwiftUI
import AVFoundation
import Combine

struct GameView: View {

    @StateObject var vm: GameViewModel
    @FocusState private var isFocused: Bool

    var body: some View {
        VStack {
            Text(vm.emoji)
                .font(.system(size: 110))
                .padding()

            Text(vm.phrase)
                .font(.largeTitle)
                .fontWeight(.bold)
                .padding()

            TextField("", text: $vm.textFieldText)
                .multilineTextAlignment(.center)
                .font(.largeTitle)
                .textInputAutocapitalization(.never) // .textCase doesn't affect TextField input
                .disableAutocorrection(true)
                .focused($isFocused)

            Spacer()
        }
        .onAppear {
            vm.startNewGame()
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.7) {
                isFocused = true
            }
        }
    }
}

@MainActor
final class GameViewModel: NSObject, ObservableObject, AVSpeechSynthesizerDelegate {

    // UI state
    @Published var emoji: String = ""
    @Published var phrase: String = ""
    @Published var textFieldText: String = ""  // bind TextField directly to this

    // Services
    let vs: VocabularyService
    let ss: SpeechService
    let ps: PhraseService

    // Data
    private var words: [String] = []
    private var emojis: [String] = []

    // Typing pipeline
    private var typingCancellable: AnyCancellable?
    private var lastAcceptedInput: String = "" // to rollback invalid chars quickly

    init(vs: VocabularyService, ss: SpeechService, ps: PhraseService) {
        self.vs = vs
        self.ss = ss
        self.ps = ps
        super.init()
        setupTypingPipeline()
    }

    func startNewGame() {
        // If you want original order, use an index; if you want stack-style, reverse for popLast()
        words = vs.words.reversed()
        emojis = vs.emojis.reversed()

        ss.setDelegate(self)
        ss.flushAndSpeakSlowly(ps.lessonStarted, addition: vs.topicTitle) // clears queue then speaks
    }

    // MARK: - Next phrase

    private func goToNextPhrase() {
        guard let next = words.popLast() else {
            // Finished
            ss.flushAndSpeakSlowly(ps.farewell)
            UserDefaults.standard.set(true, forKey: "\(vs.topic.id)_\(vs.language)")
            // Don’t crash the app. If you need to exit, call a coordinator / callback.
            return
        }

        phrase = next
        let e = emojis.popLast() ?? ""
        emoji = e.isEmpty ? "?" : e

        lastAcceptedInput = ""
        textFieldText = ""
    }

    // MARK: - Typing handling (debounced)

    private func setupTypingPipeline() {
        typingCancellable = $textFieldText
            .removeDuplicates()
            .debounce(for: .milliseconds(120), scheduler: RunLoop.main)
            .sink { [weak self] newValue in
                guard let self = self else { return }
                self.handleUserInput(newValue)
            }
    }

    private func handleUserInput(_ newValue: String) {
        let target = phrase.lowercased()
        let typed  = newValue.lowercased()

        // empty => just reset accepted input
        if typed.isEmpty {
            lastAcceptedInput = ""
            return
        }

        if target.hasPrefix(typed) {
            // Accept the new text
            // Speak only the newly typed part (coalesced by debounce)
            let delta = String(typed.dropFirst(lastAcceptedInput.count))
            if !delta.isEmpty {
                ss.flushAndSpeak(delta) // clears queued utterances before speaking
            }
            lastAcceptedInput = typed

            // Completed the phrase
            if typed == target {
                ss.flushAndSpeakSlowly(phrase, addition: ps.encouragement)
            }
        } else {
            // Invalid char(s): roll back UI instantly
            textFieldText = lastAcceptedInput
        }
    }

    // MARK: - AVSpeechSynthesizerDelegate

    func speechSynthesizer(_ synthesizer: AVSpeechSynthesizer, didFinish utterance: AVSpeechUtterance) {
        // When a "slow" utterance finishes, move on
        if utterance.rate == 0.4 {
            goToNextPhrase()
        }
    }

    deinit {
        typingCancellable?.cancel()
    }
}
