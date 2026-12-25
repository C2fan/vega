import Foundation

struct Forecast: Decodable, Equatable {
    struct Current: Decodable, Equatable {
        let temperature: Double
        let feelsLike: Double
        let code: Int
        let wind: Double
        enum CodingKeys: String, CodingKey {
            case temperature = "temperature_2m", feelsLike = "apparent_temperature"
            case code = "weather_code", wind = "wind_speed_10m"
        }
    }
    struct Daily: Decodable, Equatable {
        let time: [String]
        let code: [Int?]
        let high: [Double?]
        let low: [Double?]
        let rain: [Int?]
        enum CodingKeys: String, CodingKey {
            case time, code = "weather_code", high = "temperature_2m_max"
            case low = "temperature_2m_min", rain = "precipitation_probability_max"
        }
    }
    let current: Current
    let daily: Daily
}

struct Geocoding: Decodable {
    struct Place: Decodable { let name: String; let latitude: Double; let longitude: Double }
    let results: [Place]?
}

enum WeatherText {
    static func describe(_ code: Int) -> (text: String, symbol: String) {
        switch code {
        case 0: return ("klar", "sun.max.fill")
        case 1, 2: return ("leicht bewölkt", "cloud.sun.fill")
        case 3: return ("bedeckt", "cloud.fill")
        case 45, 48: return ("neblig", "cloud.fog.fill")
        case 51...57: return ("Nieselregen", "cloud.drizzle.fill")
        case 61...67: return ("Regen", "cloud.rain.fill")
        case 71...77: return ("Schneefall", "cloud.snow.fill")
        case 80...82: return ("Regenschauer", "cloud.heavyrain.fill")
        case 85, 86: return ("Schneeschauer", "cloud.snow.fill")
        case 95...99: return ("Gewitter", "cloud.bolt.rain.fill")
        default: return ("wechselhaft", "cloud.fill")
        }
    }

    static func degrees(_ v: Double) -> String {
        let n = Int(v.rounded())
        return n < 0 ? "minus \(-n)" : "\(n)"
    }

    static func sentence(_ f: Forecast, place: String, day: Int, dayName: String) -> String {
        guard f.daily.time.indices.contains(day), let high = f.daily.high[day], let low = f.daily.low[day] else {
            return "Für diesen Tag habe ich keine Vorhersage."
        }
        let state = describe(f.daily.code[day] ?? -1).text
        let rain = f.daily.rain[day] ?? 0
        var s: String
        if day == 0 {
            s = "In \(place) sind es gerade \(degrees(f.current.temperature)) Grad, \(describe(f.current.code).text). "
            s += "Heute liegen die Werte zwischen \(degrees(low)) und \(degrees(high)) Grad."
        } else {
            let name = dayName.prefix(1).uppercased() + dayName.dropFirst()
            s = "\(name) in \(place): \(state), \(degrees(low)) bis \(degrees(high)) Grad."
        }
        if rain >= 30 { s += " Die Regenwahrscheinlichkeit liegt bei \(rain) Prozent" + (rain >= 60 ? ", nimm besser einen Schirm mit." : ".") }
        return s
    }
}
