import Foundation
import Observation

struct Message: Identifiable, Equatable {
    let id = UUID()
    let fromUser: Bool
    let text: String
}

/// Ablauf eines Gesprächs: zuhören, verstehen, handeln, antworten.
@MainActor @Observable
final class Assistant {
    enum Phase { case idle, listening, thinking, speaking }

    private(set) var phase: Phase = .idle
    private(set) var messages: [Message] = []
    let listener = SpeechListener()
    let speaker = Speaker()
    let hub = ServiceHub()

    @ObservationIgnored private lazy var brain = Brain(hub: hub)
    @ObservationIgnored private var turn = 0
    private var settings: AppSettings { .shared }

    init() {
        if settings.homeEnabled { hub.home.start() }
    }

    /// Der große Knopf: starten, Eingabe abschließen oder unterbrechen.
    func toggle() {
        switch phase {
        case .idle: listen()
        case .listening: listener.finish()
        case .thinking, .speaking: stop()
        }
    }

    func stop() {
        turn += 1
        listener.cancel()
        speaker.stop()
        phase = .idle
        AudioSession.release()
    }

    func newConversation() {
        stop()
        messages = []
        brain.reset()
    }

    func listen() {
        stop()
        turn += 1
        let id = turn
        phase = .listening
        Task {
            do {
                let hints = settings.shortcuts + hub.home.scenes + hub.home.devices.flatMap { [$0.name, $0.room] }
                let text = try await listener.listen(hints: Array(Set(hints).prefix(100)))
                guard id == turn else { return }
                if text.isEmpty { stop() } else { await handle(text, spoken: true, id: id) }
            } catch {
                guard id == turn else { return }
                messages.append(Message(fromUser: false, text: error.localizedDescription))
                stop()
            }
        }
    }

    func send(_ text: String) {
        let text = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !text.isEmpty else { return }
        stop()
        turn += 1
        let id = turn
        Task { await handle(text, spoken: false, id: id) }
    }

    private func handle(_ text: String, spoken: Bool, id: Int) async {
        phase = .thinking
        messages.append(Message(fromUser: true, text: text))
        hub.beginRequest()
        let answer: String
        if let command = CommandParser(assistantName: settings.name).parse(text) {
            do { answer = try await hub.run(command) } catch { answer = error.localizedDescription }
        } else {
            answer = await brain.answer(text)
        }
        guard id == turn else {
            // Unterbrochen: Erledigtes trotzdem anzeigen.
            if !hub.performed.isEmpty { messages.append(Message(fromUser: false, text: answer)) }
            return
        }
        messages.append(Message(fromUser: false, text: answer))
        if settings.speakReplies {
            phase = .speaking
            await speaker.speak(answer, voiceID: settings.voiceID, rate: settings.speechRate)
            guard id == turn else { return }
        }
        if spoken && settings.keepListening { listen() } else { stop() }
    }
}
