import AVFoundation
import Foundation
import Observation

/// Spricht Antworten mit einer deutschen iOS-Stimme.
@MainActor @Observable
final class Speaker: NSObject {
    private(set) var isSpeaking = false
    @ObservationIgnored private let synth = AVSpeechSynthesizer()
    @ObservationIgnored private var waiting: CheckedContinuation<Void, Never>?
    @ObservationIgnored private var current: ObjectIdentifier?

    override init() {
        super.init()
        synth.delegate = self
    }

    static var germanVoices: [AVSpeechSynthesisVoice] {
        AVSpeechSynthesisVoice.speechVoices()
            .filter { $0.language.hasPrefix("de") }
            .sorted { ($0.quality.rawValue, $1.name) > ($1.quality.rawValue, $0.name) }
    }

    func speak(_ text: String, voiceID: String, rate: Double) async {
        stop()
        try? AudioSession.activate()
        let u = AVSpeechUtterance(string: text)
        u.voice = AVSpeechSynthesisVoice(identifier: voiceID) ?? Self.germanVoices.first ?? AVSpeechSynthesisVoice(language: "de-DE")
        u.rate = Float(rate)
        current = ObjectIdentifier(u)
        isSpeaking = true
        await withCheckedContinuation { c in
            waiting = c
            synth.speak(u)
        }
    }

    func stop() {
        guard waiting != nil else { return }
        synth.stopSpeaking(at: .immediate)
        done()
    }

    private func done() {
        current = nil
        isSpeaking = false
        let c = waiting
        waiting = nil
        c?.resume()
    }

    private func ended(_ id: ObjectIdentifier) {
        if current == id { done() }
    }
}

extension Speaker: AVSpeechSynthesizerDelegate {
    nonisolated func speechSynthesizer(_ s: AVSpeechSynthesizer, didFinish u: AVSpeechUtterance) {
        let id = ObjectIdentifier(u)
        Task { @MainActor in self.ended(id) }
    }
    nonisolated func speechSynthesizer(_ s: AVSpeechSynthesizer, didCancel u: AVSpeechUtterance) {
        let id = ObjectIdentifier(u)
        Task { @MainActor in self.ended(id) }
    }
}
