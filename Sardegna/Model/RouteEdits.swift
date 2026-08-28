import Foundation
import Combine

/// What you changed about a route's places, kept apart from the route
/// itself.
///
/// Bundled routes are replaced wholesale by an app update, so writing your
/// edits into them would lose them every release. Keeping them as a layer
/// means the eight shipped routes can keep improving underneath while your
/// changes stay put — and "restore original" is one button rather than a
/// re-download.
struct RouteEdits: Codable, Equatable {

    var routeID: String
    /// Places taken out of the route. They stay in the list, greyed out.
    var removed: Set<String> = []
    /// Roles you set by hand, which win over what the shaper works out.
    var roles: [String: HighlightRole] = [:]
    /// Places you pinned: kept even when the detour blows the budget.
    var pinned: Set<String> = []
    /// Places swapped for something else nearby, keyed by the original.
    var replacements: [String: Highlight] = [:]
    /// Places you added yourself.
    var added: [Highlight] = []
    var renamed: [String: String] = [:]
    var updatedAt = Date()

    init(routeID: String) { self.routeID = routeID }

    var isEmpty: Bool {
        removed.isEmpty && roles.isEmpty && pinned.isEmpty
            && replacements.isEmpty && added.isEmpty && renamed.isEmpty
    }

    /// Lays the layer over a route's own places.
    ///
    /// Removed places are not dropped here — they come back with role
    /// `.skipped`, so the points list can still show them with a way to put
    /// them back. Filter on the role when you want only the live ones.
    func apply(to source: [Highlight]) -> [Highlight] {
        var out: [Highlight] = []
        out.reserveCapacity(source.count + added.count)

        for original in source {
            var place = replacements[original.id] ?? original
            if let name = renamed[original.id] {
                place.name = LocalizedText(both: name)
            }
            out.append(place)
        }
        for extra in added {
            var place = extra
            if let name = renamed[extra.id] {
                place.name = LocalizedText(both: name)
            }
            out.append(place)
        }
        return out
    }

    /// The role you forced on a place, if any. `.skipped` for anything
    /// removed, so the two never disagree.
    func forcedRole(for id: String) -> HighlightRole? {
        if removed.contains(id) { return .skipped }
        return roles[id]
    }

    var forcedRoles: [String: HighlightRole] {
        var out = roles
        for id in removed { out[id] = .skipped }
        return out
    }

    // ── Edits ─────────────────────────────────────────────────────────

    mutating func remove(_ id: String) {
        removed.insert(id)
        roles[id] = .skipped
        updatedAt = Date()
    }

    mutating func restore(_ id: String) {
        removed.remove(id)
        roles.removeValue(forKey: id)
        updatedAt = Date()
    }

    mutating func setRole(_ role: HighlightRole, for id: String) {
        roles[id] = role
        if role == .skipped { removed.insert(id) } else { removed.remove(id) }
        updatedAt = Date()
    }

    mutating func setPinned(_ value: Bool, for id: String) {
        if value { pinned.insert(id) } else { pinned.remove(id) }
        updatedAt = Date()
    }

    mutating func replace(_ id: String, with place: Highlight) {
        replacements[id] = place
        removed.remove(id)
        updatedAt = Date()
    }

    mutating func add(_ place: Highlight) {
        added.append(place)
        updatedAt = Date()
    }

    mutating func rename(_ id: String, to name: String) {
        renamed[id] = name
        updatedAt = Date()
    }
}

/// Holds every route's edit layer and writes them to disk.
@MainActor
final class RouteEditStore: ObservableObject {

    @Published private(set) var layers: [String: RouteEdits] = [:]

    private var saveTask: Task<Void, Never>?

    private var fileURL: URL {
        let base = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
        try? FileManager.default.createDirectory(at: base, withIntermediateDirectories: true)
        return base.appendingPathComponent("route-edits.json")
    }

    init() {
        guard let data = try? Data(contentsOf: fileURL) else { return }
        layers = (try? JSONDecoder().decode([String: RouteEdits].self, from: data)) ?? [:]
    }

    func layer(for routeID: String) -> RouteEdits {
        layers[routeID] ?? RouteEdits(routeID: routeID)
    }

    func isEdited(_ routeID: String) -> Bool {
        !(layers[routeID]?.isEmpty ?? true)
    }

    func update(_ routeID: String, _ change: (inout RouteEdits) -> Void) {
        var layer = self.layer(for: routeID)
        change(&layer)
        if layer.isEmpty {
            layers.removeValue(forKey: routeID)
        } else {
            layers[routeID] = layer
        }
        scheduleSave()
    }

    func set(_ layer: RouteEdits) {
        if layer.isEmpty {
            layers.removeValue(forKey: layer.routeID)
        } else {
            layers[layer.routeID] = layer
        }
        scheduleSave()
    }

    func reset(_ routeID: String) {
        layers.removeValue(forKey: routeID)
        scheduleSave()
    }

    /// Coalesced, because dragging a row fires a dozen changes in a second
    /// and each one would otherwise rewrite the whole file.
    private func scheduleSave() {
        saveTask?.cancel()
        let snapshot = layers
        let url = fileURL
        saveTask = Task {
            try? await Task.sleep(for: .milliseconds(400))
            guard !Task.isCancelled else { return }
            guard let data = try? JSONEncoder().encode(snapshot) else { return }
            try? data.write(to: url, options: .atomic)
        }
    }
}
