//
//  DetourPlanner.swift
//  Sardegna
//
//  Beslist per punt of de route ernaartoe buigt, of het punt alleen wordt
//  verteld, of dat het wordt overgeslagen. En vooral: voorkomt dat je erheen
//  rijdt en over dezelfde weg terugkomt.
//

import Foundation
import MapKit

public struct DetourPlanner {

    public let transport: MKDirectionsTransportType
    public let router: LegRouter

    public init(transport: MKDirectionsTransportType,
                router: LegRouter = .shared) {
        self.transport = transport
        self.router = router
    }

    // MARK: - Uitkomst

    public enum Placement: Sendable {
        /// Route ongewijzigd, punt wordt verteld bij het passeren.
        case driveBy
        /// Route buigt via het punt om, binnen budget en zonder terugsteek.
        case detour(cost: TimeInterval, legs: [RouteLeg])
        /// Route maakt een lus via het punt en een extra viapunt.
        case loop(cost: TimeInterval, legs: [RouteLeg], via: CLLocationCoordinate2D)
        /// Doodlopend, maar kort genoeg om aan te bieden.
        case spur(RouteOverlap.Spur, legs: [RouteLeg])
        /// Niet meegenomen.
        case skip(reason: String)
    }

    // MARK: - Beoordelen

    /// Beoordeelt één punt binnen het traject van `a` naar `b`.
    /// `baselineDuration` is de reistijd van dat traject zonder het punt.
    public func evaluate(highlight: RouteHighlight,
                         from a: CLLocationCoordinate2D,
                         to b: CLLocationCoordinate2D,
                         baselineDuration: TimeInterval,
                         budget: TimeInterval? = nil) async -> Placement {

        let target = highlight.location
        let allowance = budget ?? HighlightTuning.budget(forLegDuration: baselineDuration)

        // Ligt het punt binnen de corridor, dan is er niets te routeren.
        if let offset = highlight.offset, offset <= HighlightTuning.visible {
            return .driveBy
        }

        let toward = await router.leg(from: a, to: target, transport: transport)
        let onward = await router.leg(from: target, to: b, transport: transport)

        if toward.isBridged || onward.isBridged {
            return .skip(reason: "geen route naar dit punt")
        }

        let cost = (toward.expectedTravelTime + onward.expectedTravelTime) - baselineDuration
        let overlap = RouteOverlap.fraction(toward.polyline, onward.polyline)

        // Geen steek en binnen budget: klaar.
        if overlap < HighlightTuning.spurOverlapThreshold {
            guard cost <= allowance else {
                return await fallback(for: highlight,
                                      cost: cost,
                                      allowance: allowance,
                                      spur: nil)
            }
            return .detour(cost: cost, legs: [toward, onward])
        }

        // Wel een steek: eerst proberen er een lus van te maken.
        if let loop = await findLoop(target: target,
                                     from: a, to: b,
                                     baselineDuration: baselineDuration,
                                     allowance: allowance) {
            return loop
        }

        // Geen lus. Korte steek is vaak de moeite waard.
        let oneWay = min(toward.distance, onward.distance)
        let spur = RouteOverlap.Spur(oneWayDistance: oneWay, extraTime: cost, overlap: overlap)

        if oneWay <= HighlightTuning.acceptableSpurDistance, cost <= allowance {
            return .spur(spur, legs: [toward, onward])
        }
        if highlight.isPinned {
            // Vastgezet wint van het budget, maar je ziet wél wat het kost.
            return .spur(spur, legs: [toward, onward])
        }
        return await fallback(for: highlight, cost: cost, allowance: allowance, spur: spur)
    }

    // MARK: - Lus zoeken

    /// Genereert viapunten loodrecht op de doorgaande lijn, aan beide kanten
    /// en op oplopende afstand, en houdt de goedkoopste route a → punt → via → b
    /// die niet meer over zichzelf heen loopt.
    private func findLoop(target: CLLocationCoordinate2D,
                          from a: CLLocationCoordinate2D,
                          to b: CLLocationCoordinate2D,
                          baselineDuration: TimeInterval,
                          allowance: TimeInterval) async -> Placement? {

        let toward = await router.leg(from: a, to: target, transport: transport)
        guard !toward.isBridged else { return nil }

        // Eerst gratis: laat MapKit zelf een andere terugweg voorstellen.
        let returnOptions = await router.alternates(from: target, to: b, transport: transport)
        for option in returnOptions.sorted(by: { $0.expectedTravelTime < $1.expectedTravelTime }) {
            let overlap = RouteOverlap.fraction(toward.polyline, option.polyline)
            let cost = (toward.expectedTravelTime + option.expectedTravelTime) - baselineDuration
            if overlap < HighlightTuning.spurOverlapThreshold && cost <= allowance {
                return .detour(cost: cost, legs: [toward, option])
            }
        }

        // Dan zelf viapunten verzinnen, loodrecht op de lijn punt → b.
        let axis = target.bearing(to: b)
        var best: (cost: TimeInterval, legs: [RouteLeg], via: CLLocationCoordinate2D)?

        for distance in HighlightTuning.loopProbeDistances {
            for offsetBearing in [axis + 90, axis - 90] {
                let via = target
                    .offset(meters: distance * 0.6, bearing: axis)
                    .offset(meters: distance, bearing: offsetBearing)

                let midLeg = await router.leg(from: target, to: via, transport: transport)
                guard !midLeg.isBridged else { continue }
                let endLeg = await router.leg(from: via, to: b, transport: transport)
                guard !endLeg.isBridged else { continue }

                let cost = (toward.expectedTravelTime
                            + midLeg.expectedTravelTime
                            + endLeg.expectedTravelTime) - baselineDuration
                guard cost <= allowance else { continue }

                let back = [midLeg, endLeg].joinedPolyline
                let overlap = RouteOverlap.fraction(toward.polyline, back)
                guard overlap < HighlightTuning.spurOverlapThreshold else { continue }

                if best == nil || cost < best!.cost {
                    best = (cost, [toward, midLeg, endLeg], via)
                }
            }
            // Zodra er op deze afstand iets bruikbaars is, niet verder zoeken:
            // dichterbij is altijd goedkoper.
            if best != nil { break }
        }

        guard let winner = best else { return nil }
        return .loop(cost: winner.cost, legs: winner.legs, via: winner.via)
    }

    // MARK: - Terugvallen

    /// Past de omweg niet, dan alsnog vertellen als het punt zichtbaar is.
    /// Anders overslaan, met een reden die in de lijst komt te staan.
    private func fallback(for highlight: RouteHighlight,
                          cost: TimeInterval,
                          allowance: TimeInterval,
                          spur: RouteOverlap.Spur?) async -> Placement {
        if let offset = highlight.offset, offset <= HighlightTuning.visible {
            return .driveBy
        }
        if let spur {
            let km = String(format: "%.1f", spur.oneWayDistance / 1000)
            return .skip(reason: "doodlopend, 2 × \(km) km")
        }
        let minutes = Int((cost / 60).rounded())
        let budgetMinutes = Int((allowance / 60).rounded())
        return .skip(reason: "omweg \(minutes) min, budget \(budgetMinutes) min")
    }
}

// MARK: - Toepassen op een highlight

public extension RouteHighlight {
    mutating func apply(_ placement: DetourPlanner.Placement) {
        switch placement {
        case .driveBy:
            role = .driveBy
            detourCost = nil
            spur = nil
            placementNote = nil
        case .detour(let cost, _):
            role = .detour
            detourCost = cost
            spur = nil
            placementNote = nil
        case .loop(let cost, _, _):
            role = .detour
            detourCost = cost
            spur = nil
            placementNote = "lus"
        case .spur(let info, _):
            role = .detour
            detourCost = info.extraTime
            spur = info
            placementNote = nil
        case .skip(let reason):
            role = .skipped
            detourCost = nil
            placementNote = reason
        }
    }
}
