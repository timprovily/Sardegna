//
//  Taal.swift
//  Sardegna
//
//  Piepklein hulpje zodat de nieuwe bestanden dezelfde taalinstelling volgen
//  als de rest van de app, zonder dat ze weten hoe die is opgeslagen.
//
//  KOPPELEN: zet in `AppLanguage.provider` een closure die de bestaande
//  instelling teruggeeft, bijvoorbeeld in de app-start:
//
//      AppLanguage.provider = { settings.language == .dutch ? "nl" : "en" }
//

import Foundation

public enum AppLanguage {

    /// Levert "nl" of "en".
    public static var provider: () -> String = {
        Locale.preferredLanguages.first?.hasPrefix("nl") == true ? "nl" : "en"
    }

    public static var current: String { provider() }

    public static var isDutch: Bool { current == "nl" }
}

/// Korte hulpvorm voor tweetalige teksten in de nieuwe schermen.
public func T(_ nl: String, _ en: String) -> String {
    AppLanguage.isDutch ? nl : en
}

// MARK: - Opmaak

public enum Format {

    public static func distance(_ meters: CLLocationDistanceValue) -> String {
        if meters >= 10_000 { return "\(Int((meters / 1_000).rounded())) km" }
        if meters >= 1_000 { return String(format: "%.1f km", meters / 1_000) }
        return "\(Int(meters.rounded())) m"
    }

    public static func duration(_ seconds: Double) -> String {
        let total = Int(seconds.rounded())
        let hours = total / 3600
        let minutes = (total % 3600) / 60
        if hours > 0 { return "\(hours) u \(minutes) min" }
        return "\(minutes) min"
    }

    public static func signedDuration(_ seconds: Double) -> String {
        let minutes = Int((seconds / 60).rounded())
        if minutes == 0 { return "±0 min" }
        return minutes > 0 ? "+\(minutes) min" : "\(minutes) min"
    }
}

public typealias CLLocationDistanceValue = Double
