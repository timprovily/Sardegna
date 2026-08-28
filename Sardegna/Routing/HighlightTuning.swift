//
//  HighlightTuning.swift
//  Sardegna
//
//  Alle drempels bij elkaar. Bijstellen doe je hier, niet verspreid door de
//  planner.
//

import Foundation
import CoreLocation

public enum HighlightTuning {

    // MARK: Corridor

    /// Binnen deze afstand ligt het punt praktisch aan de weg.
    public static var roadside: CLLocationDistance = 60

    /// Tot hier is een punt tijdens het rijden zichtbaar; noem zijde en afstand.
    public static var visible: CLLocationDistance = 300

    /// Zoekbreedte weerszijden van de lijn bij ontdekken.
    public static var discoveryCorridor: CLLocationDistance = 250

    /// Ruimere corridor voor "de moeite van een omweg waard"-kandidaten.
    public static var detourCandidateRadius: CLLocationDistance = 4_000

    // MARK: Omwegbudget

    /// Harde bovengrens voor de extra tijd van één omweg.
    public static var maxDetourTime: TimeInterval = 8 * 60

    /// Of, als dat minder is, dit aandeel van het traject waarin het punt valt.
    public static var maxDetourFraction: Double = 0.20

    public static func budget(forLegDuration duration: TimeInterval) -> TimeInterval {
        min(maxDetourTime, duration * maxDetourFraction)
    }

    // MARK: Steken en lussen

    /// Boven dit aandeel gedeeld wegdek noemen we het een steek.
    public static var spurOverlapThreshold: Double = 0.60

    /// Een steek tot deze enkele-reisafstand is het vaak waard. Daarboven
    /// degraderen of overslaan.
    public static var acceptableSpurDistance: CLLocationDistance = 2_000

    /// Afstanden waarop lus-viapunten loodrecht worden gegenereerd.
    public static var loopProbeDistances: [CLLocationDistance] = [1_000, 2_000, 3_000]

    // MARK: Aankondigen

    /// Zoveel seconden vóór het punt beginnen met vertellen.
    public static var announceLeadTime: TimeInterval = 25

    /// Ondergrens, voor als je stilstaat of heel langzaam rijdt.
    public static var announceMinimumLead: CLLocationDistance = 150

    /// Bovengrens, zodat je op de snelweg niet drie kilometer te vroeg begint.
    public static var announceMaximumLead: CLLocationDistance = 900

    /// Twee punten binnen deze afstand van elkaar worden niet over elkaar heen
    /// uitgesproken.
    public static var announceSpacing: CLLocationDistance = 250

    // MARK: Ontdubbelen

    /// Twee kandidaten dichter dan dit bij elkaar met een gelijkende naam
    /// gelden als hetzelfde punt.
    public static var duplicateRadius: CLLocationDistance = 120

    // MARK: Groeperen

    /// Landen waarvan de dichtstbijzijnde route verder weg ligt, beginnen
    /// ingeklapt.
    public static var autoCollapseDistance: CLLocationDistance = 250_000
}
