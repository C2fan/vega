import AppIntents
import Observation

/// Merkt sich, womit die App geöffnet wurde: Siri, Kurzbefehl oder Mitteilung.
@MainActor @Observable
final class Launch {
    enum Request { case listen, briefing }
    static let shared = Launch()
    var request: Request?
}

struct ListenIntent: AppIntent {
    static let title: LocalizedStringResource = "Zuhören"
    static let description: IntentDescription? = IntentDescription("Öffnet den Assistenten und hört sofort zu.")
    static let openAppWhenRun = true

    @MainActor func perform() async throws -> some IntentResult {
        Launch.shared.request = .listen
        return .result()
    }
}

struct BriefingIntent: AppIntent {
    static let title: LocalizedStringResource = "Briefing vorlesen"
    static let description: IntentDescription? = IntentDescription("Liest Wetter, Termine und Erinnerungen vor.")
    static let openAppWhenRun = true

    @MainActor func perform() async throws -> some IntentResult {
        Launch.shared.request = .briefing
        return .result()
    }
}

struct VegaShortcuts: AppShortcutsProvider {
    static var appShortcuts: [AppShortcut] {
        AppShortcut(intent: ListenIntent(), phrases: ["Starte \(.applicationName)", "Sprich mit \(.applicationName)"],
                    shortTitle: "Zuhören", systemImageName: "mic.fill")
        AppShortcut(intent: BriefingIntent(), phrases: ["\(.applicationName) Briefing", "Briefing von \(.applicationName)"],
                    shortTitle: "Briefing", systemImageName: "sun.horizon.fill")
    }
}
