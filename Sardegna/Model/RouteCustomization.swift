//
//  RouteCustomization.swift
//  Sardegna
//
//  Bewerkingen worden niet in de brondata geschreven maar als laag erbovenop
//  bewaard. Zo blijven de acht meegeleverde routes bij te werken zonder dat
//  jouw aanpassingen verdwijnen, en is "herstel origineel" één knop.
//

import Foundation
import CoreLocation
import Combine

// MARK: - De laag

public struct RouteCustomization: Codable, Equatable, Sendable {

    public var routeID: String
    /// Punten die uit de route zijn gehaald.
    public var removed: Set<UUID> = []
    /// Rol handmatig gezet; overschrijft wat de classificatie voorstelt.
    public var roleOverrides: [UUID: HighlightRole] = [:]
    /// Vastgezette punten.
    public var pinned: Set<UUID> = []
    /// Vervangingen: oud punt → nieuw punt.
    public var replacements: [UUID: RouteHighlight] = [:]
    /// Zelf toegevoegde punten.
    public var added: [RouteHighlight] = []
    /// Handmatige volgorde, als je hebt gesleept. Leeg = volgorde langs de route.
    public var manualOrder: [UUID] = []
    /// Hernoemde punten.
    public var renamed: [UUID: String] = [:]
    public var updatedAt: Date = .init()

    public init(routeID: String) { self.routeID = routeID }

    public var isEmpty: Bool {
        removed.isEmpty && roleOverrides.isEmpty && pinned.isEmpty
            && replacements.isEmpty && added.isEmpty && manualOrder.isEmpty && renamed.isEmpty
    }

    // MARK: Toepassen

    /// Legt de laag over de brondata. Verwijderde punten verdwijnen niet echt:
    /// ze krijgen rol `.skipped` en blijven in de lijst staan zodat je ze terug
    /// kunt zetten. Filter op `isSpoken` als je alleen actieve punten wilt.
    public func apply(to source: [RouteHighlight]) -> [RouteHighlight] {
        var out: [RouteHighlight] = []
        out.reserveCapacity(source.count + added.count)

        for original in source {
            var h = replacements[original.id] ?? original
            // Een vervanging behoudt de plek in de lijst, maar krijgt een eigen id
            // in `replacements`; de sleutel blijft het oorspronkelijke punt.
            if removed.contains(original.id) { h.role = .skipped }
            if let role = roleOverrides[original.id] { h.role = role }
            if pinned.contains(original.id) { h.isPinned = true }
            if let name = renamed[original.id] { h.name = name }
            out.append(h)
        }

        for var extra in added {
            if removed.contains(extra.id) { extra.role = .skipped }
            if let role = roleOverrides[extra.id] { extra.role = role }
            if pinned.contains(extra.id) { extra.isPinned = true }
            if let name = renamed[extra.id] { extra.name = name }
            out.append(extra)
        }

        guard !manualOrder.isEmpty else { return out }
        let rank = Dictionary(uniqueKeysWithValues: manualOrder.enumerated().map { ($1, $0) })
        return out.sorted { (rank[$0.id] ?? Int.max) < (rank[$1.id] ?? Int.max) }
    }

    // MARK: Bewerkingen

    public mutating func remove(_ id: UUID) {
        removed.insert(id)
        roleOverrides[id] = .skipped
        updatedAt = .init()
    }

    public mutating func restore(_ id: UUID) {
        removed.remove(id)
        roleOverrides.removeValue(forKey: id)
        updatedAt = .init()
    }

    public mutating func setRole(_ role: HighlightRole, for id: UUID) {
        roleOverrides[id] = role
        if role == .skipped { removed.insert(id) } else { removed.remove(id) }
        updatedAt = .init()
    }

    public mutating func setPinned(_ value: Bool, for id: UUID) {
        if value { pinned.insert(id) } else { pinned.remove(id) }
        updatedAt = .init()
    }

    public mutating func replace(_ id: UUID, with highlight: RouteHighlight) {
        var copy = highlight
        copy.id = UUID()
        replacements[id] = copy
        removed.remove(id)
        updatedAt = .init()
    }

    public mutating func undoReplacement(of id: UUID) {
        replacements.removeValue(forKey: id)
        updatedAt = .init()
    }

    public mutating func add(_ highlight: RouteHighlight) {
        added.append(highlight)
        updatedAt = .init()
    }

    public mutating func setOrder(_ ids: [UUID]) {
        manualOrder = ids
        updatedAt = .init()
    }

    public mutating func clearOrder() {
        manualOrder = []
        updatedAt = .init()
    }
}

// MARK: - Opslag

@MainActor
public final class CustomizationStore: ObservableObject {

    public static let shared = CustomizationStore()

    @Published public private(set) var layers: [String: RouteCustomization] = [:]

    private let fileURL: URL
    private var saveTask: Task<Void, Never>?

    public init(filename: String = "route-customizations.json") {
        let base = (try? FileManager.default.url(for: .applicationSupportDirectory,
                                                 in: .userDomainMask,
                                                 appropriateFor: nil,
                                                 create: true))
            ?? URL.temporaryDirectory
        let folder = base.appendingPathComponent("Sardegna", isDirectory: true)
        try? FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        self.fileURL = folder.appendingPathComponent(filename)
        load()
    }

    public func layer(for routeID: String) -> RouteCustomization {
        layers[routeID] ?? RouteCustomization(routeID: routeID)
    }

    public func hasCustomizations(for routeID: String) -> Bool {
        !(layers[routeID]?.isEmpty ?? true)
    }

    /// Bewerken met automatisch bewaren. De ondoen-stapel zit in de weergave,
    /// niet hier, zodat één bewerking één schrijfactie is.
    public func update(_ routeID: String, _ mutate: (inout RouteCustomization) -> Void) {
        var layer = self.layer(for: routeID)
        mutate(&layer)
        if layer.isEmpty {
            layers.removeValue(forKey: routeID)
        } else {
            layers[routeID] = layer
        }
        scheduleSave()
    }

    public func set(_ layer: RouteCustomization) {
        if layer.isEmpty {
            layers.removeValue(forKey: layer.routeID)
        } else {
            layers[layer.routeID] = layer
        }
        scheduleSave()
    }

    public func reset(_ routeID: String) {
        layers.removeValue(forKey: routeID)
        scheduleSave()
    }

    // MARK: Schijf

    private func load() {
        guard let data = try? Data(contentsOf: fileURL) else { return }
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .iso8601
        if let decoded = try? decoder.decode([String: RouteCustomization].self, from: data) {
            layers = decoded
        }
    }

    private func scheduleSave() {
        saveTask?.cancel()
        let snapshot = layers
        let url = fileURL
        saveTask = Task { [weak self] in
            try? await Task.sleep(nanoseconds: 400_000_000)
            guard !Task.isCancelled else { return }
            await Self.write(snapshot, to: url)
            _ = self
        }
    }

    private static func write(_ layers: [String: RouteCustomization], to url: URL) async {
        let encoder = JSONEncoder()
        encoder.dateEncodingStrategy = .iso8601
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        guard let data = try? encoder.encode(layers) else { return }
        try? data.write(to: url, options: .atomic)
    }
}

// MARK: - UUID-sleutels in JSON

// Dictionaries met een UUID-sleutel coderen standaard als array. Dat werkt,
// maar leest niet. Deze extensie maakt er een gewoon object van.
extension Dictionary where Key == UUID {
    // Bewust leeg: JSONEncoder schrijft [UUID: V] als geneste array, wat prima
    // rondreist. Zou je het bestand met de hand willen lezen, dan kun je hier
    // een eigen codering inhangen.
}
