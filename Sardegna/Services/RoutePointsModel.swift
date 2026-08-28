import Foundation
import Combine
import CoreLocation
import MapKit

/// Everything the points screen needs for one route: where each place sits
/// relative to the planned line, what the line does about it, and what
/// happens to the total when you change something.
@MainActor
final class RoutePointsModel: ObservableObject {

    @Published private(set) var places: [Highlight] = []
    @Published private(set) var placements: [String: Placement] = [:]
    @Published private(set) var line: [GeoPoint] = []
    @Published private(set) var totalMetres: Double = 0
    @Published private(set) var totalSeconds: Double = 0
    @Published private(set) var isWorking = false
    @Published private(set) var progressNote: String?
    @Published private(set) var canUndo = false
    /// Set when the finished line runs back over itself often enough that
    /// the combination of detours has clearly gone wrong.
    @Published private(set) var doublesBack = false

    let route: Route
    private let edits: RouteEditStore
    private let enrichment: EnrichmentService
    private var language: Language
    private var undoStack: [RouteEdits] = []
    private var work: Task<Void, Never>?
    /// The route's own line with no places bending it, which is what a
    /// detour's cost is measured against.
    private var baselineSeconds: Double = 0

    init(route: Route,
         edits: RouteEditStore,
         enrichment: EnrichmentService,
         language: Language) {
        self.route = route
        self.edits = edits
        self.enrichment = enrichment
        self.language = language
    }

    var layer: RouteEdits { edits.layer(for: route.id) }
    var isEdited: Bool { edits.isEdited(route.id) }

    /// A GPX track is a line someone actually rode. Re-routing it would
    /// throw that away, so imported routes only ever get places measured
    /// against them, never moved for.
    var lineIsFixed: Bool { route.geometry != nil && route.isCustom && route.routeStyle == nil }

    var live: [Highlight] { places.filter { placements[$0.id]?.role != .skipped } }
    var skipped: [Highlight] { places.filter { placements[$0.id]?.role == .skipped } }
    var dropped: [Highlight] { skipped.filter { placements[$0.id]?.note != nil } }

    func placement(_ id: String) -> Placement? { placements[id] }
    func isPinned(_ id: String) -> Bool { layer.pinned.contains(id) }

    /// Places in the order you drive past them.
    func sorted(_ list: [Highlight]) -> [Highlight] {
        list.sorted {
            (placements[$0.id]?.alongMetres ?? .infinity)
                < (placements[$1.id]?.alongMetres ?? .infinity)
        }
    }

    // ── Building ──────────────────────────────────────────────────────

    func rebuild(debounced: Bool = true) {
        work?.cancel()
        work = Task { [weak self] in
            if debounced { try? await Task.sleep(for: .milliseconds(400)) }
            guard !Task.isCancelled else { return }
            await self?.build()
        }
    }

    func build() async {
        isWorking = true
        defer { isWorking = false; progressNote = nil }

        let layer = self.layer
        places = layer.apply(to: route.highlights)

        // 1 — The line as it stands, before any place bends it.
        progressNote = Strings.text(.pointsMeasuring, language)
        let geometry = await RoutePlanner.shared.geometry(for: route)
        line = geometry.points
        totalMetres = geometry.distanceMetres
        totalSeconds = geometry.travelTimeSeconds
        baselineSeconds = geometry.travelTimeSeconds

        // 2 — Measure everything against it.
        placements = RouteShaper.measure(places, along: line, overrides: layer.forcedRoles)

        guard !lineIsFixed else {
            // Fixed line: nothing can be a detour, so anything outside the
            // corridor is either pinned and told anyway, or left out.
            for place in places where layer.forcedRole(for: place.id) == nil {
                guard var placement = placements[place.id] else { continue }
                if placement.isVisible {
                    placement.role = .driveBy
                    placement.note = nil
                } else if layer.pinned.contains(place.id) {
                    placement.role = .driveBy
                    placement.note = Geo.formatDistance(placement.offRouteMetres, language)
                } else {
                    placement.role = .skipped
                    placement.note = language == .nl
                        ? "\(Geo.formatDistance(placement.offRouteMetres, language)) van de lijn"
                        : "\(Geo.formatDistance(placement.offRouteMetres, language)) off the track"
                }
                placements[place.id] = placement
            }
            doublesBack = false
            canUndo = !undoStack.isEmpty
            return
        }

        // 3 — Weigh up everything that is not already on the line.
        let candidates = sorted(places).filter { place in
            guard let placement = placements[place.id] else { return false }
            if layer.forcedRole(for: place.id) == .skipped { return false }
            if layer.forcedRole(for: place.id) == .driveBy { return false }
            return !placement.isVisible
        }

        var previous = route.start ?? line.first ?? GeoPoint(lat: 0, lon: 0)
        for (index, place) in candidates.enumerated() {
            if Task.isCancelled { return }
            progressNote = Strings.text(.pointsWeighing, language, [
                "n": "\(index + 1)", "total": "\(candidates.count)"
            ])

            let next = index + 1 < candidates.count
                ? candidates[index + 1].point
                : (route.finish ?? line.last ?? previous)

            let stretch = await RoutePlanner.shared.leg(
                from: previous, to: next, mode: route.mode, style: route.routeStyle
            )?.seconds ?? baselineSeconds

            let decision = await RouteShaper.decide(
                place,
                between: previous, and: next,
                offRoute: placements[place.id]?.offRouteMetres ?? .infinity,
                baselineSeconds: stretch,
                mode: route.mode,
                style: route.routeStyle,
                budget: layer.pinned.contains(place.id) ? Double.infinity : nil
            )

            placements[place.id]?.apply(decision)
            if case .skip = decision {} else { previous = place.point }
        }

        // 4 — Re-route through everything that shapes the line, then
        //     measure everything again. Without the second pass the side a
        //     place passes on is wrong: the detour turned the car round.
        let shaping = sorted(places).filter { placements[$0.id]?.role.shapesRoute == true }
        if !shaping.isEmpty {
            progressNote = Strings.text(.pointsRouting, language)
            var shaped = route
            shaped.waypoints = mergedWaypoints(with: shaping)
            let regeometry = await RoutePlanner.shared.geometry(for: shaped, forceRefresh: true)
            if regeometry.points.count > 2 {
                line = regeometry.points
                totalMetres = regeometry.distanceMetres
                totalSeconds = regeometry.travelTimeSeconds

                let remeasured = RouteShaper.measure(places, along: line, overrides: layer.forcedRoles)
                for (id, fresh) in remeasured {
                    guard var existing = placements[id] else { continue }
                    existing.alongMetres = fresh.alongMetres
                    existing.offRouteMetres = fresh.offRouteMetres
                    existing.side = fresh.side
                    // A place that turns out to sit on the road after the
                    // re-route does not need to be a waypoint any more.
                    if existing.role == .detour, existing.isRoadside, existing.spur == nil,
                       layer.forcedRole(for: id) == nil {
                        existing.role = .driveBy
                        existing.detourSeconds = nil
                    }
                    placements[id] = existing
                }
            }
        }

        doublesBack = RouteShaper.selfOverlap(line) > 0.35
        canUndo = !undoStack.isEmpty
    }

    /// Slots the shaping places into the route's own waypoints, in the
    /// order you reach them, so the line still follows the route's shape
    /// and merely visits a few extra points on the way.
    private func mergedWaypoints(with shaping: [Highlight]) -> [GeoPoint] {
        var points = route.waypoints
        guard points.count > 1 else { return shaping.map(\.point) }

        for place in shaping {
            let (index, _) = Geo.nearestIndex(place.point, points)
            // Insert after the nearest waypoint unless the place comes
            // before it along the line.
            let insertAt = min(index + 1, points.count)
            points.insert(place.point, at: insertAt)
        }
        // MapKit routes leg by leg, so a long list is a long wait. Twelve
        // is the same ceiling the planner uses.
        if points.count > 14 {
            let ends = [points[0], points[points.count - 1]]
            let middle = Geo.thinEvenly(Array(points.dropFirst().dropLast()), to: 12)
            points = [ends[0]] + middle + [ends[1]]
        }
        return points
    }

    // ── Editing ───────────────────────────────────────────────────────

    private func snapshot() {
        undoStack.append(layer)
        if undoStack.count > 30 { undoStack.removeFirst() }
        canUndo = true
    }

    func remove(_ id: String) {
        snapshot()
        edits.update(route.id) { $0.remove(id) }
        rebuild()
    }

    func restore(_ id: String) {
        snapshot()
        edits.update(route.id) { $0.restore(id) }
        rebuild()
    }

    func setRole(_ role: HighlightRole, for id: String) {
        snapshot()
        edits.update(route.id) { $0.setRole(role, for: id) }
        rebuild()
    }

    func setPinned(_ value: Bool, for id: String) {
        snapshot()
        edits.update(route.id) { $0.setPinned(value, for: id) }
        rebuild()
    }

    func rename(_ id: String, to name: String) {
        snapshot()
        edits.update(route.id) { $0.rename(id, to: name) }
        rebuild()
    }

    func replace(_ id: String, with candidate: Highlight) {
        snapshot()
        edits.update(route.id) { $0.replace(id, with: candidate) }
        rebuild()
    }

    func add(_ candidate: Highlight) {
        snapshot()
        edits.update(route.id) { $0.add(candidate) }
        rebuild()
    }

    func undo() {
        guard let previous = undoStack.popLast() else { return }
        edits.set(previous)
        canUndo = !undoStack.isEmpty
        rebuild(debounced: false)
    }

    func restoreOriginal() {
        snapshot()
        edits.reset(route.id)
        rebuild(debounced: false)
    }

    // ── Finding something else ────────────────────────────────────────

    /// What else is worth stopping for near a place, for the replace sheet.
    ///
    /// Reuses `HighlightFinder`, so a replacement is built exactly the same
    /// way an imported route's places are — same Wikipedia lookup, same
    /// shortening, same category guess.
    func alternatives(near place: Highlight, radius: Int = 3_000) async -> [Highlight] {
        let hits = await HighlightFinder.geosearch(place.point, language: language, radius: radius)
        var out: [Highlight] = []
        for hit in hits.prefix(12) {
            let point = GeoPoint(lat: hit.lat, lon: hit.lon)
            // Do not offer something already on the route.
            if places.contains(where: { Geo.distance($0.point, point) < 120 }) { continue }
            guard let extract = await enrichment.fullExtract(title: hit.title, language: language)
            else { continue }
            out.append(
                Highlight(
                    id: "wiki-\(hit.pageid)",
                    kind: HighlightFinder.guessKind(hit.title),
                    lat: hit.lat,
                    lon: hit.lon,
                    radius: route.mode.highlightRadius,
                    name: LocalizedText(both: hit.title),
                    wikipedia: LocalizedText(both: hit.title),
                    script: LocalizedText(both: HighlightFinder.shorten(extract)),
                    scriptSource: .wikipedia
                )
            )
        }
        // Closest to the line first: that is the whole point of swapping.
        return out.sorted {
            Geo.distanceToPolyline($0.point, line) < Geo.distanceToPolyline($1.point, line)
        }
    }

    /// Searches the map for somewhere to add by name.
    func search(_ query: String) async -> [Highlight] {
        guard !query.isEmpty else { return [] }
        let request = MKLocalSearch.Request()
        request.naturalLanguageQuery = query
        if let middle = route.midpoint {
            request.region = MKCoordinateRegion(center: middle.coordinate,
                                                latitudinalMeters: 80_000,
                                                longitudinalMeters: 80_000)
        }
        guard let response = try? await MKLocalSearch(request: request).start() else { return [] }
        return response.mapItems.compactMap { item in
            guard let name = item.name,
                  let coordinate = item.placemark.location?.coordinate else { return nil }
            return Highlight(
                id: "map-\(Int(Date().timeIntervalSince1970))-\(name.hashValue)",
                kind: HighlightFinder.guessKind(name),
                lat: coordinate.latitude,
                lon: coordinate.longitude,
                radius: route.mode.highlightRadius,
                name: LocalizedText(both: name),
                wikipedia: nil,
                script: LocalizedText(both: name),
                scriptSource: .wikipedia
            )
        }
        .sorted {
            Geo.distanceToPolyline($0.point, line) < Geo.distanceToPolyline($1.point, line)
        }
    }
}
