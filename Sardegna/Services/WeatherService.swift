import Foundation

/// Weather for a route, plus a suggested departure time.
///
/// Open-Meteo is free for non-commercial use, needs no key and no account.
/// It also returns sunrise and sunset for the exact spot, which is more
/// accurate than the approximation in `SunTimes`, so where there is a
/// connection these numbers win.
///
/// WeatherKit would be the obvious Apple answer here, and it is better —
/// but it needs a paid developer account with the WeatherKit capability
/// enabled and a per-call quota, and this app should build and run for
/// anyone who opens it. Open-Meteo keeps that true.
actor WeatherService {

    /// One instance, so the half-hour cache survives leaving a route
    /// screen and coming back to it.
    static let shared = WeatherService()

    struct Snapshot {
        var temperatureC: Double
        var windKmh: Double
        var code: Int
        var sunrise: Date?
        var sunset: Date?
        var maxTempC: Double?
        var minTempC: Double?
        var precipitationChance: Int?
        var fetchedAt: Date
    }

    private var cache: [String: Snapshot] = [:]

    func snapshot(at point: GeoPoint) async -> Snapshot? {
        let key = String(format: "%.2f,%.2f", point.lat, point.lon)
        // Weather goes stale; half an hour is plenty fresh for planning.
        if let cached = cache[key], Date().timeIntervalSince(cached.fetchedAt) < 1800 {
            return cached
        }

        var components = URLComponents(string: "https://api.open-meteo.com/v1/forecast")
        components?.queryItems = [
            URLQueryItem(name: "latitude", value: String(format: "%.4f", point.lat)),
            URLQueryItem(name: "longitude", value: String(format: "%.4f", point.lon)),
            URLQueryItem(name: "current", value: "temperature_2m,weather_code,wind_speed_10m"),
            URLQueryItem(name: "daily", value: "weather_code,temperature_2m_max,temperature_2m_min,precipitation_probability_max,sunrise,sunset"),
            URLQueryItem(name: "forecast_days", value: "2"),
            URLQueryItem(name: "timezone", value: "auto"),
            URLQueryItem(name: "wind_speed_unit", value: "kmh")
        ]
        guard let url = components?.url else { return nil }

        var request = URLRequest(url: url)
        request.timeoutInterval = 8

        do {
            let (data, _) = try await URLSession.shared.data(for: request)
            let decoded = try JSONDecoder().decode(Response.self, from: data)
            let offset = TimeInterval(decoded.utc_offset_seconds ?? 0)
            let snapshot = Snapshot(
                temperatureC: decoded.current.temperature_2m,
                windKmh: decoded.current.wind_speed_10m,
                code: decoded.current.weather_code,
                sunrise: decoded.daily.sunrise.first.flatMap { Self.parseLocal($0, offset: offset) },
                sunset: decoded.daily.sunset.first.flatMap { Self.parseLocal($0, offset: offset) },
                maxTempC: decoded.daily.temperature_2m_max.first,
                minTempC: decoded.daily.temperature_2m_min.first,
                precipitationChance: decoded.daily.precipitation_probability_max?.first ?? nil,
                fetchedAt: Date()
            )
            cache[key] = snapshot
            return snapshot
        } catch {
            // Offline, or the service is having a moment. The route screen
            // simply leaves the weather panel out rather than showing an
            // error.
            return nil
        }
    }

    /// Open-Meteo returns local wall-clock times without a zone marker,
    /// alongside the offset that applies. Parsed as UTC and shifted back,
    /// so the instant is right wherever the phone happens to be.
    private static func parseLocal(_ text: String, offset: TimeInterval) -> Date? {
        let formatter = DateFormatter()
        formatter.dateFormat = "yyyy-MM-dd'T'HH:mm"
        formatter.timeZone = TimeZone(secondsFromGMT: 0)
        formatter.locale = Locale(identifier: "en_US_POSIX")
        guard let asUTC = formatter.date(from: text) else { return nil }
        return asUTC.addingTimeInterval(-offset)
    }

    private struct Response: Decodable {
        struct Current: Decodable {
            var temperature_2m: Double
            var weather_code: Int
            var wind_speed_10m: Double
        }
        struct Daily: Decodable {
            var sunrise: [String]
            var sunset: [String]
            var temperature_2m_max: [Double]
            var temperature_2m_min: [Double]
            var precipitation_probability_max: [Int?]?
        }
        var current: Current
        var daily: Daily
        var utc_offset_seconds: Int?
    }
}

/// When to set off so the last stretch falls in the golden hour.
///
/// The best light on a coast road is the hour before sunset, and every one
/// of these routes ends somewhere worth seeing in that light. So: work
/// backwards from sunset, land you at the end about twenty minutes before
/// it, and allow a generous margin for the stops you will actually make.
struct GoldenHour {
    var depart: Date
    var arrive: Date
    var sunset: Date

    var isPast: Bool { depart < Date() }

    init?(sunset: Date?, durationMinutes: Int) {
        guard let sunset else { return nil }
        self.sunset = sunset
        self.arrive = sunset.addingTimeInterval(-20 * 60)
        // Real driving always takes longer than the raw estimate: photos,
        // coffee, a herd of goats. Half again is about right on these
        // roads.
        self.depart = arrive.addingTimeInterval(-Double(durationMinutes) * 1.5 * 60)
    }
}

/// WMO weather codes, condensed to what a traveller actually cares about.
enum WeatherCode {
    static func describe(_ code: Int, _ language: Language) -> (symbol: String, text: String) {
        switch code {
        case 0: return ("sun.max.fill", language == .nl ? "Onbewolkt" : "Clear")
        case 1: return ("sun.min.fill", language == .nl ? "Overwegend zonnig" : "Mainly clear")
        case 2: return ("cloud.sun.fill", language == .nl ? "Half bewolkt" : "Partly cloudy")
        case 3: return ("cloud.fill", language == .nl ? "Bewolkt" : "Overcast")
        case 45: return ("cloud.fog.fill", language == .nl ? "Mist" : "Fog")
        case 48: return ("cloud.fog.fill", language == .nl ? "Aanvriezende mist" : "Rime fog")
        case 51: return ("cloud.drizzle.fill", language == .nl ? "Lichte motregen" : "Light drizzle")
        case 53: return ("cloud.drizzle.fill", language == .nl ? "Motregen" : "Drizzle")
        case 55: return ("cloud.drizzle.fill", language == .nl ? "Dichte motregen" : "Dense drizzle")
        case 61: return ("cloud.rain.fill", language == .nl ? "Lichte regen" : "Light rain")
        case 63: return ("cloud.rain.fill", language == .nl ? "Regen" : "Rain")
        case 65: return ("cloud.heavyrain.fill", language == .nl ? "Zware regen" : "Heavy rain")
        case 71: return ("cloud.snow.fill", language == .nl ? "Lichte sneeuw" : "Light snow")
        case 73: return ("cloud.snow.fill", language == .nl ? "Sneeuw" : "Snow")
        case 75: return ("cloud.snow.fill", language == .nl ? "Zware sneeuw" : "Heavy snow")
        case 80: return ("cloud.sun.rain.fill", language == .nl ? "Buien" : "Showers")
        case 81: return ("cloud.rain.fill", language == .nl ? "Stevige buien" : "Heavy showers")
        case 82: return ("cloud.heavyrain.fill", language == .nl ? "Zware buien" : "Violent showers")
        case 95: return ("cloud.bolt.rain.fill", language == .nl ? "Onweer" : "Thunderstorm")
        case 96, 99: return ("cloud.bolt.rain.fill", language == .nl ? "Onweer met hagel" : "Thunderstorm with hail")
        default: return ("thermometer.medium", language == .nl ? "Onbekend" : "Unknown")
        }
    }
}
