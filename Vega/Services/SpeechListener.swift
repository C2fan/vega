import AVFoundation
import Foundation
import Observation
import Speech

struct SpokenError: LocalizedError {
    let message: String
    init(_ message: String) { self.message = message }
    var errorDescription: String? { message }
}

/// Hört zu, bis eine Sprechpause kommt, und liefert dann den Text.
@MainActor @Observable
final class SpeechListener {
    private(set) var partial = ""
    private(set) var level: Double = 0

    @ObservationIgnored private var engine: AVAudioEngine?
    @ObservationIgnored private var request: SFSpeechAudioBufferRecognitionRequest?
    @ObservationIgnored private var task: SFSpeechRecognitionTask?
    @ObservationIgnored private var recognizer: SFSpeechRecognizer?
    @ObservationIgnored private var silence: Task<Void, Never>?
    @ObservationIgnored private var continuation: CheckedContinuation<String, Never>?
    @ObservationIgnored private var run = 0

    /// Liefert den erkannten Satz. Leer, wenn nichts gesagt oder abgebrochen wurde.
    func listen(hints: [String]) async throws -> String {
        cancel()
        guard await Self.askSpeechPermission() else {
            throw SpokenError("Ich darf Sprache noch nicht erkennen. Erlaube es in den iPhone-Einstellungen unter Apps.")
        }
        guard await AVAudioApplication.requestRecordPermission() else {
            throw SpokenError("Ich habe keinen Zugriff auf das Mikrofon. Erlaube es in den iPhone-Einstellungen unter Apps.")
        }
        guard let recognizer = SFSpeechRecognizer(locale: Locale(identifier: "de-DE")), recognizer.isAvailable else {
            throw SpokenError("Die deutsche Spracherkennung ist gerade nicht verfügbar.")
        }
        try AudioSession.activate()

        let request = SFSpeechAudioBufferRecognitionRequest()
        request.shouldReportPartialResults = true
        request.requiresOnDeviceRecognition = recognizer.supportsOnDeviceRecognition
        request.contextualStrings = hints

        let engine = AVAudioEngine()
        let format = engine.inputNode.outputFormat(forBus: 0)
        guard format.sampleRate > 0, format.channelCount > 0 else {
            throw SpokenError("Das Mikrofon ist gerade belegt.")
        }
        run += 1
        let id = run
        Self.installTap(on: engine.inputNode, format: format, request: request) { [weak self] value in
            Task { @MainActor in
                guard let self, self.run == id else { return }
                self.level = self.level * 0.6 + value * 0.4
            }
        }
        engine.prepare()
        do { try engine.start() } catch {
            engine.inputNode.removeTap(onBus: 0)
            throw SpokenError("Das Mikrofon ließ sich nicht starten.")
        }

        self.recognizer = recognizer
        self.request = request
        self.engine = engine
        partial = ""
        task = Self.startTask(recognizer, request) { [weak self] text, finished in
            Task { @MainActor in self?.received(text, finished: finished, id: id) }
        }
        waitForSilence(seconds: 7, id: id)
        return await withCheckedContinuation { continuation = $0 }
    }

    /// Sofort auswerten, was bisher gesagt wurde.
    func finish() { end(with: partial) }

    func cancel() { end(with: "") }

    private func received(_ text: String?, finished: Bool, id: Int) {
        guard id == run, continuation != nil else { return }
        if let text, !text.isEmpty, text != partial {
            partial = text
            waitForSilence(seconds: 1.5, id: id)
        }
        if finished { end(with: partial) }
    }

    private func waitForSilence(seconds: Double, id: Int) {
        silence?.cancel()
        silence = Task { [weak self] in
            try? await Task.sleep(for: .seconds(seconds))
            guard !Task.isCancelled, let self, self.run == id else { return }
            self.end(with: self.partial)
        }
    }

    private func end(with text: String) {
        run += 1
        silence?.cancel()
        engine?.inputNode.removeTap(onBus: 0)
        engine?.stop()
        request?.endAudio()
        task?.cancel()
        engine = nil; request = nil; task = nil; recognizer = nil
        level = 0
        partial = ""
        let waiting = continuation
        continuation = nil
        waiting?.resume(returning: text)
    }

    // Diese Rückrufe kommen auf Hintergrund-Threads an, deshalb nonisolated.

    private nonisolated static func askSpeechPermission() async -> Bool {
        await withCheckedContinuation { c in
            SFSpeechRecognizer.requestAuthorization { c.resume(returning: $0 == .authorized) }
        }
    }

    private nonisolated static func startTask(_ recognizer: SFSpeechRecognizer,
                                              _ request: SFSpeechAudioBufferRecognitionRequest,
                                              update: @escaping @Sendable (String?, Bool) -> Void) -> SFSpeechRecognitionTask {
        recognizer.recognitionTask(with: request) { result, error in
            update(result?.bestTranscription.formattedString, error != nil || result?.isFinal == true)
        }
    }

    private nonisolated static func installTap(on node: AVAudioInputNode, format: AVAudioFormat,
                                               request: SFSpeechAudioBufferRecognitionRequest,
                                               level: @escaping @Sendable (Double) -> Void) {
        node.installTap(onBus: 0, bufferSize: 1024, format: format) { buffer, _ in
            request.append(buffer)
            guard let samples = buffer.floatChannelData?[0], buffer.frameLength > 0 else { return }
            var sum: Float = 0
            for i in 0..<Int(buffer.frameLength) { sum += samples[i] * samples[i] }
            let rms = (sum / Float(buffer.frameLength)).squareRoot()
            level(min(1, Double(rms) * 9))
        }
    }
}

enum AudioSession {
    static func activate() throws {
        let s = AVAudioSession.sharedInstance()
        try s.setCategory(.playAndRecord, mode: .default, options: [.defaultToSpeaker, .allowBluetoothHFP, .duckOthers])
        try s.setActive(true)
    }

    /// Gibt Musik und Podcasts wieder frei.
    static func release() {
        try? AVAudioSession.sharedInstance().setActive(false, options: .notifyOthersOnDeactivation)
    }
}
