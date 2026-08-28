//
//  ReplaceHighlightView.swift
//  Sardegna
//
//  Kandidaten rond dezelfde plek op de route, gesorteerd op hoe weinig ze
//  afwijken van de lijn. Hetzelfde scherm doet vervangen en toevoegen.
//

import SwiftUI
import CoreLocation
import MapKit

// MARK: - Vervangen

struct ReplaceHighlightView: View {

    let highlight: RouteHighlight
    @ObservedObject var planner: RoutePlanner
    let discovery: CorridorDiscovery
    var onReplaced: () -> Void

    @Environment(\.dismiss) private var dismiss
    @State private var candidates: [HighlightCandidate] = []
    @State private var isLoading = true
    @State private var query = ""

    private var filtered: [HighlightCandidate] {
        guard !query.isEmpty else { return candidates }
        return candidates.filter { $0.name.localizedCaseInsensitiveContains(query) }
    }

    var body: some View {
        List {
            if isLoading {
                HStack {
                    ProgressView()
                    Text(T("Zoeken rond \(highlight.name)…", "Searching near \(highlight.name)…"))
                        .foregroundStyle(.secondary)
                }
            } else if filtered.isEmpty {
                ContentUnavailableView(
                    T("Niets gevonden", "Nothing found"),
                    systemImage: "mappin.slash",
                    description: Text(T("Rond dit punt staat verder niets in OpenStreetMap of Wikipedia. Probeer een zoekterm.",
                                        "Nothing else is mapped near this point. Try a search term."))
                )
            } else {
                Section {
                    ForEach(filtered) { candidate in
                        Button {
                            planner.replace(highlight.id, with: candidate)
                            onReplaced()
                        } label: {
                            CandidateRow(candidate: candidate)
                        }
                        .buttonStyle(.plain)
                    }
                } header: {
                    Text(T("In plaats van \(highlight.name)", "Instead of \(highlight.name)"))
                } footer: {
                    Text(T("Gesorteerd op hoe dicht ze bij de route liggen.",
                           "Sorted by how close they sit to the route."))
                }
            }
        }
        .searchable(text: $query, prompt: T("Zoek op naam", "Search by name"))
        .navigationTitle(T("Vervangen", "Replace"))
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItem(placement: .cancellationAction) {
                Button(T("Annuleer", "Cancel")) { dismiss() }
            }
        }
        .task {
            candidates = await planner.replacementCandidates(for: highlight.id, using: discovery)
            isLoading = false
        }
    }
}

// MARK: - Toevoegen

struct AddHighlightView: View {

    @ObservedObject var planner: RoutePlanner
    let discovery: CorridorDiscovery

    @Environment(\.dismiss) private var dismiss
    @State private var query = ""
    @State private var results: [HighlightCandidate] = []
    @State private var isSearching = false

    var body: some View {
        List {
            if isSearching {
                HStack { ProgressView(); Text(T("Zoeken…", "Searching…")) }
            } else if results.isEmpty && !query.isEmpty {
                ContentUnavailableView.search(text: query)
            } else {
                ForEach(results) { candidate in
                    Button {
                        planner.add(candidate, role: role(for: candidate))
                        dismiss()
                    } label: {
                        CandidateRow(candidate: candidate)
                    }
                    .buttonStyle(.plain)
                }
            }
        }
        .searchable(text: $query, prompt: T("Plaats, bezienswaardigheid…", "Place, landmark…"))
        .onSubmit(of: .search) { Task { await search() } }
        .navigationTitle(T("Punt toevoegen", "Add a point"))
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItem(placement: .cancellationAction) {
                Button(T("Annuleer", "Cancel")) { dismiss() }
            }
        }
    }

    /// Ligt het gevonden punt aan de route, dan is vertellen genoeg; anders
    /// wordt het een omweg die de planner nog beoordeelt.
    private func role(for candidate: HighlightCandidate) -> HighlightRole {
        guard let offset = candidate.offset else { return .detour }
        return offset <= HighlightTuning.visible ? .driveBy : .detour
    }

    private func search() async {
        guard !query.isEmpty else { return }
        isSearching = true
        defer { isSearching = false }

        let request = MKLocalSearch.Request()
        request.naturalLanguageQuery = query
        if let center = planner.polyline.middle {
            request.region = MKCoordinateRegion(center: center,
                                                latitudinalMeters: 80_000,
                                                longitudinalMeters: 80_000)
        }
        guard let response = try? await MKLocalSearch(request: request).start() else {
            results = []
            return
        }
        let classifier = HighlightClassifier(polyline: planner.polyline)
        results = response.mapItems.compactMap { item -> HighlightCandidate? in
            guard let name = item.name, let coord = item.placemark.location?.coordinate else { return nil }
            var candidate = HighlightCandidate(
                id: "mk:\(coord.latitude),\(coord.longitude)",
                name: name,
                subtitle: item.pointOfInterestCategory?.rawValue
                    .replacingOccurrences(of: "MKPOICategory", with: ""),
                coordinate: coord,
                origin: .manual)
            candidate = classifier.measure(candidate)
            return candidate
        }
        .sorted { ($0.offset ?? .infinity) < ($1.offset ?? .infinity) }
    }
}

// MARK: - Kandidaatregel

struct CandidateRow: View {
    let candidate: HighlightCandidate

    var body: some View {
        HStack(spacing: 12) {
            Image(systemName: symbol)
                .foregroundStyle(.secondary)
                .frame(width: 22)
            VStack(alignment: .leading, spacing: 2) {
                Text(candidate.name).lineLimit(1)
                HStack(spacing: 6) {
                    if let subtitle = candidate.subtitle { Text(subtitle) }
                    if let offset = candidate.offset, let side = candidate.side {
                        Text(offset < HighlightTuning.roadside
                             ? T("aan de weg", "roadside")
                             : "\(Int(offset.rounded())) m \(side.spoken(AppLanguage.current))")
                    }
                }
                .font(.caption)
                .foregroundStyle(.secondary)
            }
            Spacer()
            Image(systemName: "plus.circle")
                .foregroundStyle(.tint)
        }
        .contentShape(Rectangle())
    }

    private var symbol: String {
        switch candidate.category {
        case "viewpoint": return "binoculars"
        case "castle", "ruins", "archaeological_site": return "building.columns"
        case "church", "monastery": return "building.2"
        case "beach": return "beach.umbrella"
        case "peak": return "mountain.2"
        case "lighthouse": return "light.beacon.max"
        case "museum": return "photo.artframe"
        case "waterfall", "spring": return "drop"
        case "wikipedia": return "book"
        default: return "mappin"
        }
    }
}

// MARK: - Hulpje

extension Array where Element == CLLocationCoordinate2D {
    var middle: CLLocationCoordinate2D? {
        isEmpty ? nil : self[count / 2]
    }
}
