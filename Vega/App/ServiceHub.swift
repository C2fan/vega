import Foundation
import UIKit

/// Alle Fähigkeiten an einem Ort. Befehle und KI benutzen dieselben Funktionen.
@MainActor
final class ServiceHub {
    let weather = WeatherService()
    let calendar = CalendarService()
    let home = HomeService()
    private var settings: AppSettings { .shared }

    /// Ausgeführte Aktionen der laufenden Anfrage. Verhindert doppelte Termine, wenn die KI abbricht.
    private(set) var performed: [String] = []
    func beginRequest() { performed = [] }

    private func did(_ text: String) -> String {
        performed.append(text)
        return text
    }

    func run(_ command: Command) async throws -> String {
        switch command {
        case .briefing: return await briefing()
        case .time: return "Es ist \(DateWords.format(Date(), "H:mm")) Uhr."
        case .date: return "Heute ist \(DateWords.format(Date(), "EEEE, 'der' d. MMMM yyyy"))."
        case .help:
            return "Frag mich nach Wetter, Terminen oder deinem Briefing. Ich lege Termine, Erinnerungen und Timer an, schalte dein Licht und starte Kurzbefehle. Und du kannst mich einfach alles fragen."
        case .weather(let city, let day): return try await weatherReply(city: city, day: day)
        case .events(let day): return try await eventsReply(day: day)
        case .reminders: return try await remindersReply()
        case .addReminder(let title, let date, let hasTime): return try await addReminder(title, date: date, hasTime: hasTime)
        case .addEvent(let title, let date, let hasTime): return try await addEvent(title, date: date, hasTime: hasTime)
        case .timer(let seconds): return try await timer(seconds)
        case .home(let action, let target): return try await control(action, target: target)
        case .scene(let name): return try await scene(name)
        case .shortcut(let name): return await shortcut(name)
        }
    }

    // MARK: Wetter

    func weatherReply(city: String?, day: Int) async throws -> String {
        let (f, place) = try await weather.forecast(city: city)
        let date = Calendar.current.date(byAdding: .day, value: day, to: Date()) ?? Date()
        return WeatherText.sentence(f, place: place, day: day, dayName: DateWords.dayName(date))
    }

    // MARK: Kalender

    func eventsReply(day: Int) async throws -> String {
        let items = try await calendar.events(day: day)
        let date = Calendar.current.date(byAdding: .day, value: day, to: Date()) ?? Date()
        let name = DateWords.dayName(date)
        guard !items.isEmpty else { return "Du hast \(name) keine Termine." }
        let list = items.prefix(6).map { $0.allDay ? "\($0.title), ganztägig" : "um \(DateWords.format($0.start, "H:mm")) Uhr \($0.title)" }
        let more = items.count > 6 ? " Dazu kommen \(items.count - 6) weitere." : ""
        return "Du hast \(name) \(items.count == 1 ? "einen Termin" : "\(items.count) Termine"): \(list.joined(separator: "; "))." + more
    }

    func addEvent(_ title: String, date: Date?, hasTime: Bool) async throws -> String {
        guard !title.isEmpty else { return "Wie soll der Termin heißen? Sag zum Beispiel: Termin Zahnarzt morgen um 15 Uhr." }
        guard let date else { return "Wann ist der Termin? Sag zum Beispiel: Termin \(title) morgen um 15 Uhr." }
        try await calendar.addEvent(title, at: date, allDay: !hasTime)
        return did("Eingetragen: \(title), \(DateWords.dayName(date))\(hasTime ? " um \(DateWords.format(date, "H:mm")) Uhr" : ", ganztägig").")
    }

    func remindersReply() async throws -> String {
        let items = try await calendar.reminders()
        guard !items.isEmpty else { return "Du hast keine offenen Erinnerungen." }
        let list = items.prefix(5).map { item in
            item.due.map { "\(item.title), \($0 < Calendar.current.startOfDay(for: Date()) ? "überfällig" : DateWords.dayName($0))" } ?? item.title
        }
        let more = items.count > 5 ? " Und \(items.count - 5) weitere." : ""
        return "Offen \(items.count == 1 ? "ist" : "sind"): \(list.joined(separator: "; "))." + more
    }

    func addReminder(_ title: String, date: Date?, hasTime: Bool) async throws -> String {
        guard !title.isEmpty else { return "Woran soll ich dich erinnern?" }
        try await calendar.addReminder(title, at: date, hasTime: hasTime)
        guard let date else { return did("Notiert: \(title). Ohne Uhrzeit, es kommt also keine Mitteilung.") }
        return did("Ich erinnere dich \(DateWords.dayName(date))\(hasTime ? " um \(DateWords.format(date, "H:mm")) Uhr" : "") an: \(title).")
    }

    func timer(_ seconds: Int) async throws -> String {
        let text: String
        switch seconds {
        case let s where s % 3600 == 0: text = s == 3600 ? "eine Stunde" : "\(s / 3600) Stunden"
        case let s where s % 60 == 0: text = s == 60 ? "eine Minute" : "\(s / 60) Minuten"
        default: text = "\(seconds) Sekunden"
        }
        try await Notifications.shared.timer(seconds: seconds, label: text)
        return did("Timer läuft: \(text).")
    }

    // MARK: Zuhause

    func control(_ action: HomeAction, target: String) async throws -> String {
        if settings.homeEnabled {
            let result = await home.perform(action, target: target)
            if !result.done.isEmpty {
                let what = result.done.count <= 3 ? result.done.map { "\($0.name) (\($0.room))" }.joined(separator: ", ") : "\(result.done.count) Geräte"
                let state: String
                switch action {
                case .on: state = "an"
                case .off: state = "aus"
                case .brightness(let p): state = "auf \(p) Prozent"
                case .temperature(let t): state = "auf \(t.formatted(.number.locale(Locale(identifier: "de_DE")))) Grad"
                }
                let missed = result.failed.isEmpty ? "" : " Nicht erreichbar: \(result.failed.map(\.name).joined(separator: ", "))."
                return did("\(what) \(state)." + missed)
            }
            if !result.failed.isEmpty { return "\(result.failed.map(\.name).joined(separator: ", ")) reagiert nicht." }
        }
        // Ohne Treffer in Apple Home: passender Kurzbefehl, zum Beispiel "Licht aus".
        let word = action == .on ? " an" : action == .off ? " aus" : ""
        if let name = HomeMatcher.shortcut(for: target + word, in: settings.shortcuts) { return await shortcut(name) }
        return settings.homeEnabled
            ? "Dazu finde ich kein Gerät in Apple Home. Im Bereich Zuhause siehst du, was ich kenne."
            : "Dein Zuhause ist noch nicht verbunden. Öffne den Bereich Zuhause und verbinde Apple Home oder einen Kurzbefehl."
    }

    func scene(_ name: String) async throws -> String {
        if settings.homeEnabled, let started = try await home.runScene(name) { return did("Szene \(started) läuft.") }
        if let s = HomeMatcher.shortcut(for: name, in: settings.shortcuts) { return await shortcut(s) }
        return "Eine Szene namens \(name) kenne ich nicht."
    }

    func shortcut(_ name: String) async -> String {
        guard let known = settings.shortcuts.first(where: { $0.localizedCaseInsensitiveCompare(name) == .orderedSame })
                ?? HomeMatcher.shortcut(for: name, in: settings.shortcuts) else {
            return "Den Kurzbefehl \(name) kenne ich noch nicht. Trag ihn im Bereich Zuhause ein."
        }
        var c = URLComponents(string: "shortcuts://x-callback-url/run-shortcut")!
        c.queryItems = [URLQueryItem(name: "name", value: known), URLQueryItem(name: "x-success", value: "vega://zurueck"),
                        URLQueryItem(name: "x-cancel", value: "vega://zurueck"), URLQueryItem(name: "x-error", value: "vega://fehler")]
        guard let url = c.url, await UIApplication.shared.open(url) else { return "Die App Kurzbefehle ließ sich nicht öffnen." }
        return did("Kurzbefehl \(known) gestartet.")
    }

    // MARK: Briefing

    /// Fehlt etwas (kein Netz, keine Erlaubnis), wird der Teil genannt statt verschwiegen.
    func briefing() async -> String {
        let hour = Calendar.current.component(.hour, from: Date())
        let hello = hour < 11 ? "Guten Morgen" : hour < 18 ? "Hallo" : "Guten Abend"
        let who = settings.userName.trimmingCharacters(in: .whitespaces)
        var parts = ["\(hello)\(who.isEmpty ? "" : ", \(who)"). Es ist \(DateWords.format(Date(), "EEEE, 'der' d. MMMM"))."]
        // Abends ist der nächste Tag interessanter.
        let day = hour >= 19 ? 1 : 0
        do { parts.append(try await weatherReply(city: nil, day: day)) } catch { parts.append(error.localizedDescription) }
        do { parts.append(try await eventsReply(day: day)) } catch { parts.append(error.localizedDescription) }
        do {
            let end = Calendar.current.date(byAdding: .day, value: day + 1, to: Calendar.current.startOfDay(for: Date())) ?? Date()
            let due = try await calendar.reminders().filter { ($0.due ?? .distantFuture) < end }
            if !due.isEmpty { parts.append("Zu erledigen: \(due.prefix(5).map(\.title).joined(separator: "; ")).") }
        } catch { parts.append(error.localizedDescription) }
        return parts.joined(separator: " ")
    }
}
