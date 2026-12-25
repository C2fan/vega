import CoreLocation
import Foundation
import Observation

/// Wetter von Open-Meteo: kostenlos und ohne API-Schlüssel.
@MainActor @Observable
final class WeatherService: NSObject {
    private(set) var latest: Forecast?
    private(set) var latestPlace = ""

    @ObservationIgnored private let manager = CLLocationManager()
    @ObservationIgnored private var waiting: CheckedContinuation<CLLocation, Error>?

    override init() {
        super.init()
        manager.delegate = self
        manager.desiredAccuracy = kCLLocationAccuracyKilometer
    }

    /// `city` leer: Heimatort aus den Einstellungen, sonst der aktuelle Standort.
    func forecast(city: String?) async throws -> (Forecast, String) {
        let asked = city?.trimmingCharacters(in: .whitespaces) ?? ""
        let home = AppSettings.shared.homeCity.trimmingCharacters(in: .whitespaces)
        let wanted = asked.isEmpty ? home : asked
        let lat: Double, lon: Double, place: String
        if wanted.isEmpty {
            let l = try await location()
            (lat, lon) = (l.coordinate.latitude, l.coordinate.longitude)
            place = await Self.placeName(l) ?? "deiner Nähe"
        } else {
            let url = Self.url("https://geocoding-api.open-meteo.com/v1/search",
                               ["name": wanted, "count": "1", "language": "de", "format": "json"])
            guard let p = try await Self.load(Geocoding.self, url).results?.first else {
                throw SpokenError("Den Ort \(wanted) habe ich nicht gefunden.")
            }
            (lat, lon, place) = (p.latitude, p.longitude, p.name)
        }
        let url = Self.url("https://api.open-meteo.com/v1/forecast", [
            // Auf zwei Nachkommastellen gerundet, damit der genaue Standort das iPhone nicht verlässt.
            "latitude": String(format: "%.2f", lat), "longitude": String(format: "%.2f", lon),
            "current": "temperature_2m,apparent_temperature,weather_code,wind_speed_10m",
            "daily": "weather_code,temperature_2m_max,temperature_2m_min,precipitation_probability_max",
            "timezone": "auto", "forecast_days": "7"
        ])
        let f = try await Self.load(Forecast.self, url)
        if asked.isEmpty { latest = f; latestPlace = place }
        return (f, place)
    }

    private func location() async throws -> CLLocation {
        if let l = manager.location, abs(l.timestamp.timeIntervalSinceNow) < 1800 { return l }
        guard waiting == nil else { throw SpokenError("Ich bestimme gerade noch deinen Standort.") }
        return try await withCheckedThrowingContinuation { c in
            waiting = c
            switch manager.authorizationStatus {
            case .notDetermined: manager.requestWhenInUseAuthorization()
            case .authorizedAlways, .authorizedWhenInUse: manager.requestLocation()
            default: denied()
            }
        }
    }

    private func denied() {
        finish(.failure(SpokenError("Ich kenne deinen Standort nicht. Trag in den Einstellungen einen Heimatort ein.")))
    }

    private func finish(_ r: Result<CLLocation, Error>) {
        let c = waiting
        waiting = nil
        c?.resume(with: r)
    }

    private func authorizationChanged() {
        guard waiting != nil else { return }
        switch manager.authorizationStatus {
        case .notDetermined: break
        case .authorizedAlways, .authorizedWhenInUse: manager.requestLocation()
        default: denied()
        }
    }

    private nonisolated static func placeName(_ l: CLLocation) async -> String? {
        try? await CLGeocoder().reverseGeocodeLocation(l, preferredLocale: Locale(identifier: "de_DE")).first?.locality
    }

    private nonisolated static func url(_ base: String, _ query: [String: String]) -> URL {
        var c = URLComponents(string: base)!
        c.queryItems = query.map { URLQueryItem(name: $0.key, value: $0.value) }
        return c.url!
    }

    private nonisolated static func load<T: Decodable>(_ type: T.Type, _ url: URL) async throws -> T {
        do {
            let (data, response) = try await URLSession.shared.data(for: URLRequest(url: url, timeoutInterval: 12))
            guard (response as? HTTPURLResponse)?.statusCode == 200 else { throw URLError(.badServerResponse) }
            return try JSONDecoder().decode(type, from: data)
        } catch {
            throw SpokenError("Der Wetterdienst antwortet gerade nicht. Prüf deine Internetverbindung.")
        }
    }
}

extension WeatherService: CLLocationManagerDelegate {
    nonisolated func locationManagerDidChangeAuthorization(_ manager: CLLocationManager) {
        Task { @MainActor in self.authorizationChanged() }
    }
    nonisolated func locationManager(_ manager: CLLocationManager, didUpdateLocations locations: [CLLocation]) {
        guard let l = locations.last else { return }
        Task { @MainActor in self.finish(.success(l)) }
    }
    nonisolated func locationManager(_ manager: CLLocationManager, didFailWithError error: Error) {
        Task { @MainActor in
            self.finish(.failure(SpokenError("Ich konnte deinen Standort nicht bestimmen. Trag in den Einstellungen einen Heimatort ein.")))
        }
    }
}
