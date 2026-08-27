import Foundation

/// Sunrise and sunset for a date and place.
///
/// The standard sunrise equation with a cosine approximation for solar
/// declination, ignoring the equation of time — so it can be off by up to
/// about a quarter of an hour across the year. For deciding when to switch
/// the app to its dark palette that is completely fine; it would matter for
/// astronomy, not for this. Where there is a connection, the route screen
/// prefers Open-Meteo's exact figures over these.
enum SunTimes {

    enum Result {
        case times(sunrise: Date, sunset: Date)
        case alwaysUp
        case alwaysDown
    }

    static func compute(date: Date, latitude: Double, longitude: Double) -> Result {
        let rad = Double.pi / 180
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(secondsFromGMT: 0) ?? .gmt

        let dayOfYear = Double(calendar.ordinality(of: .day, in: .year, for: date) ?? 1)

        // Solar declination, degrees.
        let declination = -23.44 * cos(rad * (360.0 / 365.0) * (dayOfYear + 10))

        // -0.833° accounts for atmospheric refraction and the sun's disc.
        let numerator = sin(rad * -0.833) - sin(rad * latitude) * sin(rad * declination)
        let denominator = cos(rad * latitude) * cos(rad * declination)
        guard denominator != 0 else { return .alwaysUp }
        let cosH = numerator / denominator

        if cosH > 1 { return .alwaysDown }
        if cosH < -1 { return .alwaysUp }

        let halfDayHours = acos(cosH) / rad / 15
        let solarNoonUTC = 12 - longitude / 15

        let components = calendar.dateComponents([.year, .month, .day], from: date)
        guard let midnightUTC = calendar.date(from: components) else { return .alwaysUp }

        let sunrise = midnightUTC.addingTimeInterval((solarNoonUTC - halfDayHours) * 3600)
        let sunset = midnightUTC.addingTimeInterval((solarNoonUTC + halfDayHours) * 3600)
        return .times(sunrise: sunrise, sunset: sunset)
    }

    /// Whether it is currently daylight where you are.
    static func isDaylight(at point: GeoPoint, date: Date = Date()) -> Bool {
        switch compute(date: date, latitude: point.lat, longitude: point.lon) {
        case .alwaysUp: return true
        case .alwaysDown: return false
        case .times(let sunrise, let sunset): return date >= sunrise && date < sunset
        }
    }
}
