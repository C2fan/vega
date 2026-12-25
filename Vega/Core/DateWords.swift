import Foundation

/// Kleine Regex-Hilfe, damit der Rest lesbar bleibt.
struct Match {
    let range: Range<String.Index>
    let groups: [String?]
    subscript(_ i: Int) -> String? { i < groups.count ? groups[i] : nil }
}

extension String {
    func firstMatch(_ pattern: String, caseSensitive: Bool = false) -> Match? {
        let options: NSRegularExpression.Options = caseSensitive ? [] : [.caseInsensitive]
        guard let regex = try? NSRegularExpression(pattern: pattern, options: options),
              let m = regex.firstMatch(in: self, range: NSRange(startIndex..., in: self)),
              let full = Range(m.range, in: self) else { return nil }
        let groups: [String?] = (0..<m.numberOfRanges).map { i in
            Range(m.range(at: i), in: self).map { String(self[$0]) }
        }
        return Match(range: full, groups: groups)
    }

    func matches(_ pattern: String) -> Bool { firstMatch(pattern) != nil }

    /// Mehrfache Leerzeichen und Satzzeichen am Rand entfernen.
    var tidied: String {
        components(separatedBy: .whitespacesAndNewlines).filter { !$0.isEmpty }
            .joined(separator: " ")
            .trimmingCharacters(in: CharacterSet(charactersIn: " ,.;:!?"))
    }
}

/// Versteht deutsche Zeitangaben wie "morgen um halb acht" oder "in 20 Minuten".
struct DateWords {
    struct Result {
        var date: Date?
        var hasTime: Bool
        /// Der Text ohne die erkannten Zeitangaben.
        var rest: String
    }

    static let numberWords: [String: Int] = [
        "ein": 1, "eine": 1, "einem": 1, "einen": 1, "einer": 1, "eins": 1, "zwei": 2, "drei": 3,
        "vier": 4, "fünf": 5, "sechs": 6, "sieben": 7, "acht": 8, "neun": 9, "zehn": 10,
        "elf": 11, "zwölf": 12, "fünfzehn": 15, "zwanzig": 20, "dreißig": 30, "vierzig": 40,
        "fünfzig": 50, "sechzig": 60
    ]
    static let number = "(\\d+|einem|einen|einer|eine|eins|ein|zwei|drei|vierzig|vier|fünfzehn|fünfzig|fünf|sechzig|sechs|sieben|acht|neun|zehn|elf|zwölf|zwanzig|dreißig)"
    static let weekdays = ["sonntag": 1, "montag": 2, "dienstag": 3, "mittwoch": 4,
                           "donnerstag": 5, "freitag": 6, "samstag": 7, "sonnabend": 7]
    static let months = ["januar": 1, "februar": 2, "märz": 3, "april": 4, "mai": 5, "juni": 6,
                         "juli": 7, "august": 8, "september": 9, "oktober": 10, "november": 11, "dezember": 12]

    static func value(_ text: String?) -> Int? {
        guard let t = text?.lowercased() else { return nil }
        return Int(t) ?? numberWords[t]
    }

    static func parse(_ text: String, now: Date = Date(), calendar: Calendar = .current) -> Result {
        var rest = text
        func take(_ pattern: String) -> Match? {
            guard let m = rest.firstMatch(pattern) else { return nil }
            rest.replaceSubrange(m.range, with: " ")
            return m
        }

        // "in 20 Minuten", "in einer halben Stunde"
        if take("\\bin (?:einer )?(?:halben|halbe) stunde\\b") != nil {
            return Result(date: now.addingTimeInterval(1800), hasTime: true, rest: rest.tidied)
        }
        if let m = take("\\bin \(number) (minuten?|stunden?)\\b"), let n = value(m[1]) {
            let factor = (m[2] ?? "").lowercased().hasPrefix("m") ? 60 : 3600
            return Result(date: now.addingTimeInterval(Double(n * factor)), hasTime: true, rest: rest.tidied)
        }

        let today = calendar.startOfDay(for: now)
        var day: Date?
        var hour: Int?
        var minute = 0
        func plusDays(_ n: Int) -> Date { calendar.date(byAdding: .day, value: n, to: today) ?? today }

        // Tag
        if take("\\bheute (?:morgen|früh)\\b") != nil { day = today; hour = 8 }
        else if take("\\bübermorgen\\b") != nil { day = plusDays(2) }
        else if take("\\bmorgen\\b") != nil { day = plusDays(1) }
        else if take("\\bheute\\b") != nil { day = today }
        else if let m = take("\\bin \(number) (tagen|tag|wochen|woche)\\b"), let n = value(m[1]) {
            day = plusDays((m[2] ?? "").lowercased().hasPrefix("t") ? n : n * 7)
        } else if let m = take("\\b(?:am )?(?:(?:nächsten|kommenden|diesen) )?(sonntag|montag|dienstag|mittwoch|donnerstag|freitag|samstag|sonnabend)\\b"),
                  let target = weekdays[(m[1] ?? "").lowercased()] {
            var diff = (target - calendar.component(.weekday, from: now) + 7) % 7
            if diff == 0 { diff = 7 }
            day = plusDays(diff)
        } else if let m = take("\\b(?:am )?(\\d{1,2})\\. ?(januar|februar|märz|april|mai|juni|juli|august|september|oktober|november|dezember)(?: (\\d{4}))?\\b"),
                  let d = Int(m[1] ?? ""), let mo = months[(m[2] ?? "").lowercased()] {
            day = date(day: d, month: mo, year: m[3].flatMap { Int($0) }, today: today, calendar: calendar)
        } else if let m = take("\\b(?:am )?(\\d{1,2})\\.(\\d{1,2})\\.(\\d{4})?"),
                  let d = Int(m[1] ?? ""), let mo = Int(m[2] ?? "") {
            day = date(day: d, month: mo, year: m[3].flatMap { Int($0) }, today: today, calendar: calendar)
        }

        // Uhrzeit
        var explicit = false
        if let m = take("\\b(?:um |gegen )?halb \(number)\\b"), let h = value(m[1]), (1...24).contains(h) {
            hour = h - 1; minute = 30; explicit = true
        } else if let m = take("\\b(?:um |gegen )?viertel (vor|nach) \(number)\\b"), let h = value(m[2]), (1...24).contains(h) {
            let before = (m[1] ?? "").lowercased() == "vor"
            hour = before ? h - 1 : h % 24; minute = before ? 45 : 15; explicit = true
        } else if let m = take("\\b(?:um |gegen )?(\\d{1,2})[:.](\\d{2})(?: ?uhr)?\\b"),
                  let h = Int(m[1] ?? ""), let mi = Int(m[2] ?? ""), h < 24, mi < 60 {
            hour = h; minute = mi; explicit = true
        } else if let m = take("\\b(?:um |gegen )?\(number) ?uhr(?: (\\d{1,2}))?\\b"), let h = value(m[1]), h <= 24 {
            hour = h % 24; minute = min(Int(m[2] ?? "") ?? 0, 59); explicit = true
        } else if let m = take("\\b(?:um|gegen) \(number)\\b"), let h = value(m[1]), h <= 24 {
            hour = h % 24; explicit = true
        }

        // Tageszeit: verschiebt "um 7 abends" auf 19 Uhr oder liefert eine Standardzeit
        let parts: [(String, Int, Bool)] = [
            ("\\b(?:am )?(?:nachmittags?)\\b", 15, true), ("\\b(?:am )?abends?\\b", 19, true),
            ("\\b(?:am )?vormittags?\\b", 10, false), ("\\b(?:am )?mittags?\\b", 12, false), ("\\bfrüh\\b", 8, false)
        ]
        for (pattern, fallback, afternoon) in parts where take(pattern) != nil {
            if explicit, let h = hour { if afternoon && h < 12 { hour = h + 12 } } else { hour = fallback }
            break
        }

        guard day != nil || hour != nil else { return Result(date: nil, hasTime: false, rest: rest.tidied) }
        guard let h = hour else { return Result(date: day, hasTime: false, rest: rest.tidied) }
        var result = calendar.date(bySettingHour: h, minute: minute, second: 0, of: day ?? today)
        if day == nil, let r = result, r <= now {
            result = calendar.date(byAdding: .day, value: 1, to: r)
        }
        return Result(date: result, hasTime: true, rest: rest.tidied)
    }

    private static func date(day: Int, month: Int, year: Int?, today: Date, calendar: Calendar) -> Date? {
        var c = DateComponents(year: year ?? calendar.component(.year, from: today), month: month, day: day)
        guard (1...12).contains(month), (1...31).contains(day), var d = calendar.date(from: c),
              calendar.component(.day, from: d) == day else { return nil }
        if year == nil && d < today {
            c.year = (c.year ?? 0) + 1
            d = calendar.date(from: c) ?? d
        }
        return d
    }

    /// Abstand in Kalendertagen, 0 = heute.
    static func dayOffset(of date: Date, now: Date = Date(), calendar: Calendar = .current) -> Int {
        calendar.dateComponents([.day], from: calendar.startOfDay(for: now), to: calendar.startOfDay(for: date)).day ?? 0
    }

    /// "heute", "morgen", "am Freitag" oder "am 3. März"
    static func dayName(_ date: Date, now: Date = Date(), calendar: Calendar = .current) -> String {
        let offset = dayOffset(of: date, now: now, calendar: calendar)
        switch offset {
        case 0: return "heute"
        case 1: return "morgen"
        case 2: return "übermorgen"
        case 3...6: return "am " + format(date, "EEEE", calendar)
        default: return "am " + format(date, "EEEE, d. MMMM", calendar)
        }
    }

    static func format(_ date: Date, _ pattern: String, _ calendar: Calendar = .current) -> String {
        let f = DateFormatter()
        f.locale = Locale(identifier: "de_DE")
        f.calendar = calendar
        f.timeZone = calendar.timeZone
        f.dateFormat = pattern
        return f.string(from: date)
    }
}
