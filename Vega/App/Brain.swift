import Foundation
import FoundationModels

/// Apples Sprachmodell direkt auf dem iPhone. Kein Konto, keine Kosten, kein Server.
@MainActor
final class Brain {
    private let hub: ServiceHub
    private var session: LanguageModelSession?

    init(hub: ServiceHub) { self.hub = hub }

    /// nil, wenn die KI bereit ist, sonst der Grund in einem Satz.
    static var problem: String? {
        switch SystemLanguageModel.default.availability {
        case .available: return nil
        case .unavailable(.deviceNotEligible): return "Dieses iPhone unterstützt Apple Intelligence nicht. Feste Befehle funktionieren trotzdem."
        case .unavailable(.appleIntelligenceNotEnabled): return "Schalte Apple Intelligence in den iPhone-Einstellungen ein, dann kann ich frei antworten."
        case .unavailable(.modelNotReady): return "Das KI-Modell wird noch geladen. Lass das iPhone am WLAN und am Strom."
        case .unavailable: return "Die KI ist gerade nicht verfügbar. Feste Befehle funktionieren trotzdem."
        }
    }

    func reset() { session = nil }

    func answer(_ text: String) async -> String {
        if let problem = Self.problem { return problem }
        do {
            return try await respond(text)
        } catch LanguageModelSession.GenerationError.exceededContextWindowSize {
            session = nil
            // Nur wiederholen, wenn noch nichts ausgeführt wurde, sonst gäbe es Termine doppelt.
            if !hub.performed.isEmpty { return hub.performed.joined(separator: " ") }
            return (try? await respond(text)) ?? "Das war mir zu lang. Frag es bitte kürzer."
        } catch LanguageModelSession.GenerationError.guardrailViolation {
            session = nil
            return "Dazu kann ich nichts sagen. Frag es gern anders."
        } catch LanguageModelSession.GenerationError.unsupportedLanguageOrLocale {
            return "Das KI-Modell unterstützt die eingestellte Sprache nicht. Stell iPhone und Siri auf Deutsch."
        } catch {
            session = nil
            if !hub.performed.isEmpty { return hub.performed.joined(separator: " ") }
            return "Da ist etwas schiefgelaufen. Versuch es bitte noch einmal."
        }
    }

    private func respond(_ text: String) async throws -> String {
        let s = session ?? makeSession()
        session = s
        let now = Date()
        let prompt = "[Jetzt: \(DateWords.format(now, "EEEE, yyyy-MM-dd HH:mm")). Morgen: \(DateWords.format(now.addingTimeInterval(86400), "EEEE, yyyy-MM-dd"))]\n\(text)"
        let reply = try await s.respond(to: prompt)
        // Sternchen und Rauten würden vorgelesen.
        return reply.content.replacingOccurrences(of: "*", with: "").replacingOccurrences(of: "#", with: "")
            .trimmingCharacters(in: .whitespacesAndNewlines)
    }

    private func makeSession() -> LanguageModelSession {
        let settings = AppSettings.shared
        let user = settings.userName.isEmpty ? "" : "Die Person heißt \(settings.userName). "
        let instructions = """
        Du bist \(settings.name), ein persönlicher Sprachassistent auf dem iPhone. \(user)\
        Antworte immer auf Deutsch, per Du, ruhig, höflich und mit trockenem Humor. \
        Deine Antwort wird vorgelesen: höchstens drei kurze Sätze, keine Listen, keine Emojis, keine Formatierung. \
        Nutze die Werkzeuge für Wetter, Termine, Erinnerungen, Timer, Zuhause und Kurzbefehle. \
        Behaupte nie, etwas erledigt zu haben, wenn kein Werkzeug es bestätigt hat. \
        Wenn du etwas nicht weißt oder es aktuelle Nachrichten betrifft, sag das ehrlich.
        """
        let tools: [any Tool] = [WeatherTool(hub: hub), CalendarTool(hub: hub), AddEventTool(hub: hub),
                                 AddReminderTool(hub: hub), HomeTool(hub: hub), ShortcutTool(hub: hub)]
        return LanguageModelSession(tools: tools, instructions: instructions)
    }
}

// MARK: Werkzeuge der KI

/// Fehler gehen als Text an das Modell, damit es sie erklären kann.
private func reply(_ work: () async throws -> String) async -> String {
    do { return try await work() } catch { return "Fehler: \(error.localizedDescription)" }
}

private func parseDate(_ date: String, _ time: String) -> (date: Date, hasTime: Bool)? {
    let f = DateFormatter()
    f.locale = Locale(identifier: "en_US_POSIX")
    f.dateFormat = "yyyy-MM-dd HH:mm"
    if !time.isEmpty, let d = f.date(from: "\(date) \(time)") { return (d, true) }
    f.dateFormat = "yyyy-MM-dd"
    return f.date(from: date).map { ($0, false) }
}

struct WeatherTool: Tool {
    let hub: ServiceHub
    let name = "wetter"
    let description = "Wettervorhersage für heute bis in sechs Tagen"

    @Generable
    struct Arguments {
        @Guide(description: "Ort. Leer lassen für den Ort der Person.")
        var ort: String
        @Guide(description: "Tage ab heute: 0 heute, 1 morgen, höchstens 6")
        var tag: Int
    }

    func call(arguments: Arguments) async throws -> String {
        await reply { try await hub.weatherReply(city: arguments.ort, day: min(max(arguments.tag, 0), 6)) }
    }
}

struct CalendarTool: Tool {
    let hub: ServiceHub
    let name = "termine_lesen"
    let description = "Liest Termine eines Tages und offene Erinnerungen"

    @Generable
    struct Arguments {
        @Guide(description: "Tage ab heute: 0 heute, 1 morgen")
        var tag: Int
    }

    func call(arguments: Arguments) async throws -> String {
        let events = await reply { try await hub.eventsReply(day: min(max(arguments.tag, 0), 365)) }
        let reminders = await reply { try await hub.remindersReply() }
        return events + " " + reminders
    }
}

struct AddEventTool: Tool {
    let hub: ServiceHub
    let name = "termin_anlegen"
    let description = "Trägt einen Termin in den Kalender ein. Nur wenn die Person das ausdrücklich möchte."

    @Generable
    struct Arguments {
        @Guide(description: "Kurzer Titel")
        var titel: String
        @Guide(description: "Datum als yyyy-MM-dd")
        var datum: String
        @Guide(description: "Uhrzeit als HH:mm, leer für ganztägig")
        var uhrzeit: String
    }

    func call(arguments: Arguments) async throws -> String {
        guard let when = parseDate(arguments.datum, arguments.uhrzeit) else { return "Fehler: Datum fehlt. Frag nach dem Datum." }
        return await reply { try await hub.addEvent(arguments.titel, date: when.date, hasTime: when.hasTime) }
    }
}

struct AddReminderTool: Tool {
    let hub: ServiceHub
    let name = "erinnerung_anlegen"
    let description = "Legt eine Erinnerung an. Nur wenn die Person das ausdrücklich möchte."

    @Generable
    struct Arguments {
        @Guide(description: "Woran erinnert werden soll")
        var titel: String
        @Guide(description: "Datum als yyyy-MM-dd, leer wenn keins genannt")
        var datum: String
        @Guide(description: "Uhrzeit als HH:mm, leer wenn keine genannt")
        var uhrzeit: String
    }

    func call(arguments: Arguments) async throws -> String {
        let when = parseDate(arguments.datum, arguments.uhrzeit)
        return await reply { try await hub.addReminder(arguments.titel, date: when?.date, hasTime: when?.hasTime ?? false) }
    }
}

@Generable
enum HomeToolAction { case an, aus, helligkeit, temperatur }

struct HomeTool: Tool {
    let hub: ServiceHub
    let name = "zuhause"
    let description = "Schaltet Lampen und Steckdosen, stellt Helligkeit oder Heizung"

    @Generable
    struct Arguments {
        @Guide(description: "Gerät und Raum, zum Beispiel: Licht Wohnzimmer")
        var ziel: String
        var aktion: HomeToolAction
        @Guide(description: "Prozent oder Grad. 0 bei an und aus.")
        var wert: Int
    }

    func call(arguments: Arguments) async throws -> String {
        let action: HomeAction
        switch arguments.aktion {
        case .an: action = .on
        case .aus: action = .off
        case .helligkeit: action = .brightness(min(max(arguments.wert, 0), 100))
        case .temperatur: action = .temperature(Double(arguments.wert))
        }
        return await reply { try await hub.control(action, target: arguments.ziel) }
    }
}

struct ShortcutTool: Tool {
    let hub: ServiceHub
    let name = "kurzbefehl"
    let description = "Startet einen Kurzbefehl, den die Person beim Namen nennt"

    @Generable
    struct Arguments {
        @Guide(description: "Name des Kurzbefehls")
        var name: String
    }

    func call(arguments: Arguments) async throws -> String { await hub.shortcut(arguments.name) }
}
