//
//  RoutePlanner.swift
//  Sardegna
//
//  Houdt één route bij: de lijn, de punten, hun rollen, en alles wat er
//  gebeurt als je iets verwijdert, vervangt of verplaatst.
//
//  De volgorde is omgedraaid ten opzichte van de oude aanpak: eerst de lijn
//  maken, dán punten zoeken die eraan liggen. Daardoor ligt een gevonden punt
//  per definitie aan de route in plaats van dat de route ernaartoe buigt.
//

import Foundation
import MapKit
import Combine

// MARK: - Ankers

public enum RouteAnchor: Equatable, Sendable {
    case start(Coordinate)
    case end(Coordinate)
    /// Punt waar de route doorheen moet.
    case highlight(UUID, Coordinate)
    /// Hulppunt om een lus te sluiten. Wordt niet uitgesproken.
    case via(Coordinate)

    public var coordinate: CLLocationCoordinate2D {
        switch self {
        case .start(let c), .end(let c), .via(let c): return c.clLocation
        case .highlight(_, let c): return c.clLocation
        }
    }

    public var highlightID: UUID? {
        if case .highlight(let id, _) = self { return id }
        return nil
    }
}

// MARK: - Modus

public enum RouteShapeMode: Sendable {
    /// Route mag herberekend worden (app-routes en nieuwe routes).
    case routable
    /// De lijn is heilig: alleen corridor-ontdekking, nooit herrouteren (GPX).
    case fixedLine
}

// MARK: - Planner

@MainActor
public final class RoutePlanner: ObservableObject {

    // Invoer
    public let routeID: String
    public let mode: RouteShapeMode
    public var transport: MKDirectionsTransportType
    public var taal: String

    /// De onbewerkte punten zoals ze in de route staan. De bewerklaag komt
    /// hier bovenop.
    public private(set) var sourceHighlights: [RouteHighlight]
    /// Vaste beginlijn bij `.fixedLine`, of de basislijn van de stijlgenerator.
    public private(set) var baseLine: [CLLocationCoordinate2D]
    private let start: Coordinate
    private let end: Coordinate

    // Uitvoer
    @Published public private(set) var highlights: [RouteHighlight] = []
    @Published public private(set) var polyline: [CLLocationCoordinate2D] = []
    @Published public private(set) var totalDistance: CLLocationDistance = 0
    @Published public private(set) var totalTime: TimeInterval = 0
    @Published public private(set) var isCalculating = false
    /// Punten die de planner heeft laten vallen, voor de banner.
    @Published public private(set) var skipped: [RouteHighlight] = []

    // Bewerken
    @Published public private(set) var canUndo = false
    private var undoStack: [RouteCustomization] = []
    private let store: CustomizationStore
    private var rebuildTask: Task<Void, Never>?

    public init(routeID: String,
                mode: RouteShapeMode,
                transport: MKDirectionsTransportType = .automobile,
                taal: String = "nl",
                start: Coordinate,
                end: Coordinate,
                baseLine: [CLLocationCoordinate2D] = [],
                highlights: [RouteHighlight],
                store: CustomizationStore = .shared) {
        self.routeID = routeID
        self.mode = mode
        self.transport = transport
        self.taal = taal
        self.start = start
        self.end = end
        self.baseLine = baseLine
        self.sourceHighlights = highlights
        self.store = store
    }

    public var customization: RouteCustomization { store.layer(for: routeID) }
    public var hasCustomizations: Bool { store.hasCustomizations(for: routeID) }

    // MARK: - Bouwen

    /// Volledige doorloop. Debounced, zodat snel achter elkaar bewerken niet
    /// tien keer MapKit aanroept.
    public func rebuild(debounce: Duration = .milliseconds(400)) {
        rebuildTask?.cancel()
        rebuildTask = Task { [weak self] in
            try? await Task.sleep(for: debounce)
            guard !Task.isCancelled else { return }
            await self?.performRebuild()
        }
    }

    public func rebuildNow() async {
        rebuildTask?.cancel()
        await performRebuild()
    }

    private func performRebuild() async {
        isCalculating = true
        defer { isCalculating = false }

        let layer = store.layer(for: routeID)
        var working = layer.apply(to: sourceHighlights)

        switch mode {
        case .fixedLine:
            await buildFixedLine(&working, layer: layer)
        case .routable:
            await buildRoutable(&working, layer: layer)
        }

        highlights = HighlightClassifier.sortedAlongRoute(working)
        skipped = highlights.filter { $0.role == .skipped && $0.placementNote != nil }
        canUndo = !undoStack.isEmpty
    }

    // MARK: GPX: lijn blijft zoals hij is

    private func buildFixedLine(_ working: inout [RouteHighlight],
                                layer: RouteCustomization) async {
        polyline = baseLine
        let index = PolylineIndex(baseLine)
        totalDistance = index.length
        totalTime = estimateTime(distance: index.length)

        let classifier = HighlightClassifier(index: index)
        working = classifier.measure(working)

        // Bij een vaste lijn bestaat er geen omweg: alles is vertellen of niets.
        for i in working.indices {
            if let forced = layer.roleOverrides[working[i].id] {
                working[i].role = forced
                continue
            }
            guard let offset = working[i].offset else {
                working[i].role = .skipped
                working[i].placementNote = "buiten de route"
                continue
            }
            if offset <= HighlightTuning.visible {
                working[i].role = .driveBy
                working[i].placementNote = nil
            } else if working[i].isPinned {
                working[i].role = .driveBy
                working[i].placementNote = String(format: "%.1f km van de lijn", offset / 1000)
            } else {
                working[i].role = .skipped
                working[i].placementNote = String(format: "%.1f km van de lijn", offset / 1000)
            }
        }
    }

    // MARK: Herberekenbare route

    private func buildRoutable(_ working: inout [RouteHighlight],
                               layer: RouteCustomization) async {

        // 1 — Basislijn: de doorgaande route zonder highlights, of de lijn die
        //     de stijlgenerator (snelste / bochtig) heeft opgeleverd.
        var line = baseLine
        var legs: [RouteLeg] = []
        if line.isEmpty {
            legs = await LegRouter.shared.chain([start.clLocation, end.clLocation],
                                                transport: transport)
            line = legs.joinedPolyline
        }
        var index = PolylineIndex(line)
        var baselineDuration = legs.isEmpty ? estimateTime(distance: index.length) : legs.totalTime

        // 2 — Meten tegen die lijn.
        var classifier = HighlightClassifier(index: index)
        working = classifier.classify(working, respectingOverrides: layer.roleOverrides)

        // 3 — Punten die de route moeten vormen, op volgorde langs de lijn.
        var shapers = HighlightClassifier
            .sortedAlongRoute(working.filter { $0.shapesRoute })

        // 4 — Elke vormgever beoordelen tussen zijn buren.
        var anchors: [RouteAnchor] = [.start(start)]
        var previous = start.clLocation

        let planner = DetourPlanner(transport: transport)

        for i in shapers.indices {
            let next = (i + 1 < shapers.count) ? shapers[i + 1].location : end.clLocation
            let segmentBaseline = await baselineTime(from: previous, to: next,
                                                     fallback: baselineDuration)

            let placement = await planner.evaluate(highlight: shapers[i],
                                                   from: previous,
                                                   to: next,
                                                   baselineDuration: segmentBaseline)
            shapers[i].apply(placement)

            switch placement {
            case .detour, .spur:
                anchors.append(.highlight(shapers[i].id, shapers[i].coordinate))
                previous = shapers[i].location
            case .loop(_, _, let via):
                anchors.append(.highlight(shapers[i].id, shapers[i].coordinate))
                anchors.append(.via(Coordinate(via)))
                previous = via
            case .driveBy, .skip:
                break   // route ongemoeid
            }
        }
        anchors.append(.end(end))

        // 5 — De uiteindelijke lijn opnieuw laten routeren over de ankers.
        let points = anchors.map(\.coordinate)
        legs = await LegRouter.shared.chain(points, transport: transport)
        line = legs.joinedPolyline
        if line.isEmpty { line = baseLine }
        index = PolylineIndex(line)
        baselineDuration = legs.totalTime

        polyline = line
        totalDistance = legs.isEmpty ? index.length : legs.totalDistance
        totalTime = legs.isEmpty ? estimateTime(distance: index.length) : legs.totalTime

        // 6 — Alles opnieuw meten tegen de definitieve lijn. Zonder deze pas
        //     klopt de zijde niet meer: door de omweg is de rijrichting bij
        //     sommige punten omgedraaid.
        classifier = HighlightClassifier(index: index)
        let shaperResults = Dictionary(uniqueKeysWithValues: shapers.map { ($0.id, $0) })
        working = working.map { h in
            var updated = shaperResults[h.id] ?? h
            updated = classifier.measure(updated)
            // Een punt dat na het herrouteren tóch aan de weg blijkt te liggen,
            // hoeft geen waypoint te zijn.
            if updated.role == .detour,
               let offset = updated.offset,
               offset <= HighlightTuning.roadside,
               updated.spur == nil,
               layer.roleOverrides[updated.id] == nil {
                updated.role = .driveBy
                updated.detourCost = nil
            }
            return updated
        }

        // 7 — Loopt de hele route nu over zichzelf heen, dan is er iets mis
        //     met de combinatie van omwegen. Melden, niet stilzwijgend laten.
        let selfOverlap = RouteOverlap.selfOverlapFraction(line)
        if selfOverlap > 0.35 {
            skippedNoticeSelfOverlap = selfOverlap
        } else {
            skippedNoticeSelfOverlap = nil
        }
    }

    @Published public private(set) var skippedNoticeSelfOverlap: Double?

    private func baselineTime(from a: CLLocationCoordinate2D,
                              to b: CLLocationCoordinate2D,
                              fallback: TimeInterval) async -> TimeInterval {
        let leg = await LegRouter.shared.leg(from: a, to: b, transport: transport)
        return leg.isBridged ? fallback : leg.expectedTravelTime
    }

    private func estimateTime(distance: CLLocationDistance) -> TimeInterval {
        let speed: CLLocationSpeed
        switch transport {
        case .walking: speed = 1.4
        case .transit: speed = 8
        default:       speed = 16
        }
        return distance / speed
    }

    // MARK: - Bewerkingen

    private func snapshotForUndo() {
        undoStack.append(store.layer(for: routeID))
        if undoStack.count > 30 { undoStack.removeFirst() }
        canUndo = true
    }

    public func remove(_ id: UUID) {
        snapshotForUndo()
        store.update(routeID) { $0.remove(id) }
        rebuild()
    }

    public func restore(_ id: UUID) {
        snapshotForUndo()
        store.update(routeID) { $0.restore(id) }
        rebuild()
    }

    public func setRole(_ role: HighlightRole, for id: UUID) {
        snapshotForUndo()
        store.update(routeID) { $0.setRole(role, for: id) }
        rebuild()
    }

    public func setPinned(_ value: Bool, for id: UUID) {
        snapshotForUndo()
        store.update(routeID) { $0.setPinned(value, for: id) }
        rebuild()
    }

    public func replace(_ id: UUID, with candidate: HighlightCandidate) {
        snapshotForUndo()
        let replacement = candidate.asHighlight(role: .driveBy)
        store.update(routeID) { $0.replace(id, with: replacement) }
        rebuild()
    }

    public func add(_ candidate: HighlightCandidate, role: HighlightRole = .driveBy) {
        snapshotForUndo()
        store.update(routeID) { $0.add(candidate.asHighlight(role: role)) }
        rebuild()
    }

    public func rename(_ id: UUID, to name: String) {
        snapshotForUndo()
        store.update(routeID) { $0.renamed[id] = name }
        rebuild()
    }

    public func move(fromOffsets: IndexSet, toOffset: Int) {
        snapshotForUndo()
        var ordered = highlights
        ordered.move(fromOffsets: fromOffsets, toOffset: toOffset)
        store.update(routeID) { $0.setOrder(ordered.map(\.id)) }
        highlights = ordered
        rebuild()
    }

    public func undo() {
        guard let previous = undoStack.popLast() else { return }
        store.set(previous)
        canUndo = !undoStack.isEmpty
        rebuild()
    }

    /// Zet de route terug naar zoals hij is meegeleverd.
    public func resetToOriginal() {
        snapshotForUndo()
        store.reset(routeID)
        rebuild()
    }

    // MARK: - Ontdekken

    /// Vult de route aan met punten uit de corridor rond de huidige lijn.
    public func discover(using discovery: CorridorDiscovery) async {
        guard !polyline.isEmpty else { return }
        let found = await discovery.discover(along: polyline, taal: taal)
        let classifier = HighlightClassifier(polyline: polyline)
        let measured = found.map { classifier.measure($0) }
        let fresh = HighlightClassifier.deduplicate(measured, against: highlights)
        guard !fresh.isEmpty else { return }
        snapshotForUndo()
        store.update(routeID) { layer in
            for c in fresh { layer.add(c.asHighlight(role: .driveBy)) }
        }
        await rebuildNow()
    }

    /// Kandidaten voor het vervangen van een punt: wat ligt er nog meer rond
    /// diezelfde plek op de route?
    public func replacementCandidates(for id: UUID,
                                      using discovery: CorridorDiscovery,
                                      radius: CLLocationDistance = 3_000) async -> [HighlightCandidate] {
        guard let target = highlights.first(where: { $0.id == id }) else { return [] }
        let found = await discovery.discover(around: target.location,
                                             radius: radius,
                                             taal: taal)
        let classifier = HighlightClassifier(polyline: polyline)
        let measured = found.map { classifier.measure($0) }
        return HighlightClassifier
            .deduplicate(measured, against: highlights)
            .sorted { ($0.offset ?? .infinity) < ($1.offset ?? .infinity) }
    }
}
