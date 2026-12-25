import Foundation

struct HomeDevice: Identifiable, Equatable {
    enum Kind { case light, plug, thermostat }
    let id: UUID
    let name: String
    let room: String
    let kind: Kind
}

/// Findet zu "Licht im Wohnzimmer" die passenden Geräte.
enum HomeMatcher {
    private static let filler: Set<String> = ["das", "die", "der", "den", "dem", "im", "in", "am", "an", "vom", "von",
                                              "mein", "meine", "meinen", "alle", "alles", "bitte", "zu", "und"]
    private static let lightWords: Set<String> = ["licht", "lichter", "lampe", "lampen", "beleuchtung"]
    private static let plugWords: Set<String> = ["steckdose", "steckdosen", "schalter"]
    private static let heatWords: Set<String> = ["heizung", "heizungen", "thermostat", "temperatur"]

    static func tokens(_ s: String) -> [String] {
        s.lowercased().components(separatedBy: CharacterSet.alphanumerics.inverted).filter { !$0.isEmpty }
    }

    static func find(_ target: String, action: HomeAction, in devices: [HomeDevice]) -> [HomeDevice] {
        let usable = devices.filter { d in
            switch action {
            case .on, .off: return d.kind != .thermostat
            case .brightness: return d.kind == .light
            case .temperature: return d.kind == .thermostat
            }
        }
        // Genauer Name gewinnt immer.
        let all = tokens(target)
        let wanted = all.filter { !filler.contains($0) }
        let exact = usable.filter { tokens($0.name).filter { !filler.contains($0) } == wanted }
        if !wanted.isEmpty, !exact.isEmpty { return exact }

        if wanted.isEmpty { return all.contains("alles") || all.contains("alle") ? usable : [] }

        var kind: HomeDevice.Kind?
        var specific: [String] = []
        for w in wanted {
            if lightWords.contains(w) { kind = .light }
            else if plugWords.contains(w) { kind = .plug }
            else if heatWords.contains(w) { kind = .thermostat }
            else { specific.append(w) }
        }
        let pool = usable.filter { kind == nil || $0.kind == kind }
        if specific.isEmpty { return pool }
        return pool.filter { d in
            let have = tokens(d.name + " " + d.room)
            return specific.allSatisfy { w in have.contains { $0 == w || ($0.count > 4 && w.count > 4 && ($0.hasPrefix(w) || w.hasPrefix($0))) } }
        }
    }

    /// Passender Kurzbefehl: jedes Wort seines Namens muss im Satz vorkommen.
    static func shortcut(for sentence: String, in names: [String]) -> String? {
        let said = Set(tokens(sentence))
        return names.filter { let t = tokens($0); return !t.isEmpty && t.allSatisfy(said.contains) }
            .max { tokens($0).count < tokens($1).count }
    }
}
