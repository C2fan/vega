import Foundation

enum HomeAction: Equatable {
    case on, off
    case brightness(Int)
    case temperature(Double)
}

/// Befehle, die ohne KI sofort und zuverlässig ausgeführt werden.
enum Command: Equatable {
    case briefing, time, date, help, reminders
    case weather(city: String?, day: Int)
    case events(day: Int)
    case addReminder(title: String, date: Date?, hasTime: Bool)
    case addEvent(title: String, date: Date?, hasTime: Bool)
    case timer(seconds: Int)
    case home(HomeAction, target: String)
    case scene(String)
    case shortcut(String)
}

struct CommandParser {
    var assistantName = "Vega"
    var now = Date()
    var calendar = Calendar.current

    /// Liefert nil, wenn der Satz kein klarer Befehl ist. Dann übernimmt die KI.
    func parse(_ raw: String) -> Command? {
        let text = clean(raw)
        guard !text.isEmpty else { return nil }
        let words = text.split(separator: " ").count

        if text.matches("^(guten morgen|(?:mein |das |starte (?:das |mein )?)?(?:tages)?briefing|tagesüberblick|gib mir (?:ein|das|mein) briefing)$") { return .briefing }
        if text.matches("^(wie spät ist es|wie viel uhr ist es|wieviel uhr ist es|uhrzeit)( jetzt| gerade)?$") { return .time }
        if text.matches("^(welcher tag ist heute|welchen tag haben wir( heute)?|welches datum (haben wir|ist)( heute)?|der wievielte ist heute|den wievielten haben wir( heute)?)$") { return .date }
        if text.matches("^(hilfe|was kannst du( alles)?)$") { return .help }

        if let c = timer(text) { return c }
        if let c = reminder(text) { return c }
        if let c = question(text, words: words) { return c }
        if let c = event(text) { return c }
        if let c = launch(text) { return c }
        return home(text, words: words)
    }

    private func clean(_ raw: String) -> String {
        var t = raw.tidied
        let name = NSRegularExpression.escapedPattern(for: assistantName)
        if let m = t.firstMatch("^(?:(?:hey|hallo|okay|ok) )?\(name)\\b[ ,]*") {
            let rest = String(t[m.range.upperBound...]).tidied
            if !rest.isEmpty { t = rest }
        }
        for p in ["^bitte ", " bitte$", "^(?:kannst|könntest) du (?:mir )?(?:bitte )?(?=.*(?:schalten|machen)$)", "\\bbitte "] {
            if let m = t.firstMatch(p) { t.replaceSubrange(m.range, with: "") }
        }
        // "das Licht ausschalten" -> "schalte das Licht aus"
        if let m = t.firstMatch("^(.+?) (an|ein|aus)(?:schalten|machen)$"), let what = m[1], let dir = m[2] {
            t = "schalte \(what) \(dir)"
        }
        return t.tidied
    }

    private func timer(_ t: String) -> Command? {
        guard t.matches("\\b(timer|countdown)\\b"),
              let m = t.firstMatch("\\b\(DateWords.number)[ -]?(sekunden?|minuten?|stunden?)\\b"),
              let n = DateWords.value(m[1]), n > 0, let unit = m[2]?.lowercased() else { return nil }
        let factor = unit.hasPrefix("se") ? 1 : unit.hasPrefix("m") ? 60 : 3600
        return .timer(seconds: n * factor)
    }

    private func reminder(_ t: String) -> Command? {
        guard let m = t.firstMatch("^erinner[ne]? mich\\b(.*)$") ?? t.firstMatch("^(?:neue erinnerung|erstell[e]? (?:mir )?eine erinnerung)\\b(.*)$") else { return nil }
        let r = DateWords.parse(m[1] ?? "", now: now, calendar: calendar)
        var title = r.rest
        if let d = title.firstMatch("^(?:daran|dran)\\b[ ,]*(?:dass )?") {
            title.removeSubrange(d.range)
        } else if let d = title.firstMatch("^(?:an|für) (?:(?:den|die|das|meine|meinen|mein) )?") {
            title.removeSubrange(d.range)
        }
        return .addReminder(title: capitalized(title), date: r.date, hasTime: r.hasTime)
    }

    private func question(_ t: String, words: Int) -> Command? {
        let isQuestion = t.matches("^(was|welche|welcher|hab|habe|zeig|zeige|wie|wird|regnet|schneit|brauche|brauch|gibt|meine|wetter|termine|liegt)\\b")
        guard isQuestion, words <= 10, !t.matches("\\b(woche|wochenende|warum|wieso)\\b") else { return nil }
        let r = DateWords.parse(t, now: now, calendar: calendar)
        let day = r.date.map { DateWords.dayOffset(of: $0, now: now, calendar: calendar) } ?? 0
        if t.matches("\\b(wetter|wettervorhersage|regnet|regnen|regenschirm|schneit|schneien)\\b"), (0...6).contains(day) {
            let city = t.firstMatch("\\b[Ii]n ([A-ZÄÖÜ][\\p{L}\\-]+(?: (?:am|an der|im) [A-ZÄÖÜ][\\p{L}\\-]+)?(?: [A-ZÄÖÜ][\\p{L}\\-]+)*)", caseSensitive: true)?[1]
            return .weather(city: city, day: day)
        }
        if t.matches("\\b(erinnerungen|aufgaben|to-?dos?)\\b") { return .reminders }
        if t.matches("\\btermine?\\b") || t.matches("^was steht .*\\ban$") || t.matches("\\bkalender\\b") { return .events(day: max(0, day)) }
        return nil
    }

    private func event(_ t: String) -> Command? {
        var body: String?
        if let m = t.firstMatch("^(?:(?:trage?|erstelle?|mache?|lege?|plane?|neuer|neuen) )?(?:mir )?(?:einen |den )?(?:neuen )?termin\\b(.+?)(?: ein| an)?$") {
            body = m[1]
        } else if let m = t.firstMatch("^trage? (?:mir )?(.+?) (?:in den kalender )?ein$") {
            body = m[1]
        }
        guard let body else { return nil }
        let r = DateWords.parse(body, now: now, calendar: calendar)
        var title = r.rest
        for p in ["^(?:für|namens|ein) ", " (?:für|in den kalender|ein)$"] {
            if let m = title.firstMatch(p) { title.removeSubrange(m.range) }
        }
        return .addEvent(title: capitalized(title.tidied), date: r.date, hasTime: r.hasTime)
    }

    private func launch(_ t: String) -> Command? {
        if let m = t.firstMatch("^(?:aktiviere?|starte?) (?:die )?szene (.+)$"), let n = m[1] { return .scene(n) }
        if let m = t.firstMatch("^(?:starte?|führe?|öffne) (?:den |meinen )?kurzbefehl (.+?)(?: aus)?$"), let n = m[1] { return .shortcut(n) }
        return nil
    }

    private func home(_ t: String, words: Int) -> Command? {
        guard words <= 9 else { return nil }
        let verb = "(?:schalte?|mache?|stelle?|drehe?|dimme?|setze?)"
        if let m = t.firstMatch("^(?:\(verb) )?(.+?) auf (\\d{1,3}) ?(?:prozent|%)$"), let what = m[1], let n = Int(m[2] ?? "") {
            return .home(.brightness(min(n, 100)), target: what)
        }
        if let m = t.firstMatch("^\(verb) (.+?) auf (\\d{1,2}(?:[.,]\\d)?) ?(?:grad|°c?)$"), let what = m[1],
           let n = Double((m[2] ?? "").replacingOccurrences(of: ",", with: ".")) {
            return .home(.temperature(n), target: what)
        }
        if let m = t.firstMatch("^\(verb) (.+?) (an|ein|aus)$"), let what = m[1], let dir = m[2] {
            return .home(dir.lowercased() == "aus" ? .off : .on, target: what)
        }
        if words <= 5, let m = t.firstMatch("^(.*(?:licht|lichter|lampe|lampen|steckdose)\\b.*?) (an|aus)$"), let what = m[1], let dir = m[2] {
            return .home(dir.lowercased() == "aus" ? .off : .on, target: what)
        }
        return nil
    }

    private func capitalized(_ s: String) -> String { s.prefix(1).uppercased() + s.dropFirst() }
}
