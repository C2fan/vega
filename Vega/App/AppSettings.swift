import Foundation
import Observation

@MainActor @Observable
final class AppSettings {
    static let shared = AppSettings()
    @ObservationIgnored private let store = UserDefaults.standard

    var assistantName: String { didSet { store.set(assistantName, forKey: "assistantName") } }
    var userName: String { didSet { store.set(userName, forKey: "userName") } }
    var homeCity: String { didSet { store.set(homeCity, forKey: "homeCity") } }
    var voiceID: String { didSet { store.set(voiceID, forKey: "voiceID") } }
    var speechRate: Double { didSet { store.set(speechRate, forKey: "speechRate") } }
    var speakReplies: Bool { didSet { store.set(speakReplies, forKey: "speakReplies") } }
    var keepListening: Bool { didSet { store.set(keepListening, forKey: "keepListening") } }
    var homeEnabled: Bool { didSet { store.set(homeEnabled, forKey: "homeEnabled") } }
    var shortcuts: [String] { didSet { store.set(shortcuts, forKey: "shortcuts") } }
    var briefingEnabled: Bool { didSet { store.set(briefingEnabled, forKey: "briefingEnabled") } }
    var briefingMinutes: Int { didSet { store.set(briefingMinutes, forKey: "briefingMinutes") } }

    /// Fällt auf "Vega" zurück, wenn das Feld leer ist.
    var name: String {
        let t = assistantName.trimmingCharacters(in: .whitespaces)
        return t.isEmpty ? "Vega" : t
    }

    private init() {
        let s = UserDefaults.standard
        assistantName = s.string(forKey: "assistantName") ?? "Vega"
        userName = s.string(forKey: "userName") ?? ""
        homeCity = s.string(forKey: "homeCity") ?? ""
        voiceID = s.string(forKey: "voiceID") ?? ""
        speechRate = s.object(forKey: "speechRate") as? Double ?? 0.52
        speakReplies = s.object(forKey: "speakReplies") as? Bool ?? true
        keepListening = s.bool(forKey: "keepListening")
        homeEnabled = s.bool(forKey: "homeEnabled")
        shortcuts = s.stringArray(forKey: "shortcuts") ?? []
        briefingEnabled = s.bool(forKey: "briefingEnabled")
        briefingMinutes = s.object(forKey: "briefingMinutes") as? Int ?? 7 * 60
    }
}
