//
//  RoutePointsView.swift
//  Sardegna
//
//  De lijst met punten van één route. Verwijderen, vervangen, van rol wisselen
//  en verslepen, met de gevolgen voor tijd en afstand meteen in beeld.
//

import SwiftUI
import CoreLocation

public struct RoutePointsView: View {

    @ObservedObject var planner: RoutePlanner
    var discovery: CorridorDiscovery = CorridorDiscovery()

    @State private var selection: RouteHighlight?
    @State private var showingAdd = false
    @State private var baselineTime: TimeInterval?

    public init(planner: RoutePlanner, discovery: CorridorDiscovery = CorridorDiscovery()) {
        self.planner = planner
        self.discovery = discovery
    }

    private var active: [RouteHighlight] { planner.highlights.filter { $0.role != .skipped } }
    private var skippedPoints: [RouteHighlight] { planner.highlights.filter { $0.role == .skipped } }

    public var body: some View {
        List {
            summarySection

            if !planner.skipped.isEmpty {
                skippedBanner
            }

            Section {
                ForEach(active) { highlight in
                    Button {
                        selection = highlight
                    } label: {
                        HighlightRow(highlight: highlight)
                    }
                    .buttonStyle(.plain)
                    .swipeActions(edge: .trailing) {
                        Button(role: .destructive) {
                            planner.remove(highlight.id)
                        } label: {
                            Label(T("Verwijderen", "Remove"), systemImage: "trash")
                        }
                    }
                    .swipeActions(edge: .leading) {
                        Button {
                            planner.setPinned(!highlight.isPinned, for: highlight.id)
                        } label: {
                            Label(highlight.isPinned ? T("Losmaken", "Unpin") : T("Vastzetten", "Pin"),
                                  systemImage: highlight.isPinned ? "pin.slash" : "pin")
                        }
                        .tint(.orange)
                    }
                }
                .onMove { planner.move(fromOffsets: $0, toOffset: $1) }
            } header: {
                Text(T("Onderweg", "Along the way"))
            } footer: {
                Text(T("Veeg om te verwijderen, sleep om de volgorde te wijzigen.",
                       "Swipe to remove, drag to reorder."))
            }

            if !skippedPoints.isEmpty {
                Section(T("Overgeslagen", "Skipped")) {
                    ForEach(skippedPoints) { highlight in
                        HStack {
                            VStack(alignment: .leading, spacing: 2) {
                                Text(highlight.name)
                                if let note = highlight.placementNote {
                                    Text(note)
                                        .font(.caption)
                                        .foregroundStyle(.secondary)
                                }
                            }
                            Spacer()
                            Button(T("Terugzetten", "Restore")) {
                                planner.restore(highlight.id)
                            }
                            .font(.subheadline)
                            .buttonStyle(.borderless)
                        }
                        .foregroundStyle(.secondary)
                    }
                }
            }
        }
        .listStyle(.insetGrouped)
        .navigationTitle(T("Routepunten", "Route points"))
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItem(placement: .topBarLeading) {
                Button {
                    planner.undo()
                } label: {
                    Image(systemName: "arrow.uturn.backward")
                }
                .disabled(!planner.canUndo)
            }
            ToolbarItemGroup(placement: .topBarTrailing) {
                EditButton()
                Menu {
                    Button {
                        showingAdd = true
                    } label: {
                        Label(T("Punt toevoegen", "Add a point"), systemImage: "plus")
                    }
                    Button {
                        Task { await planner.discover(using: discovery) }
                    } label: {
                        Label(T("Zoek punten langs de route", "Find points along the route"),
                              systemImage: "sparkle.magnifyingglass")
                    }
                    if planner.hasCustomizations {
                        Divider()
                        Button(role: .destructive) {
                            planner.resetToOriginal()
                        } label: {
                            Label(T("Herstel origineel", "Restore original"),
                                  systemImage: "arrow.counterclockwise")
                        }
                    }
                } label: {
                    Image(systemName: "ellipsis.circle")
                }
            }
        }
        .overlay {
            if planner.isCalculating {
                ProgressView()
                    .padding(20)
                    .background(.regularMaterial, in: RoundedRectangle(cornerRadius: 16))
            }
        }
        .sheet(item: $selection) { highlight in
            NavigationStack {
                HighlightDetailView(highlight: highlight,
                                    planner: planner,
                                    discovery: discovery)
            }
            .presentationDetents([.medium, .large])
        }
        .sheet(isPresented: $showingAdd) {
            NavigationStack {
                AddHighlightView(planner: planner, discovery: discovery)
            }
        }
        .task {
            if planner.highlights.isEmpty { await planner.rebuildNow() }
            if baselineTime == nil { baselineTime = planner.totalTime }
        }
    }

    // MARK: Kop

    private var summarySection: some View {
        Section {
            HStack(spacing: 24) {
                stat(Format.distance(planner.totalDistance), T("afstand", "distance"))
                stat(Format.duration(planner.totalTime), T("rijtijd", "driving time"))
                stat("\(active.count)", T("punten", "points"))
            }
            .frame(maxWidth: .infinity)
            .padding(.vertical, 4)

            if let baselineTime, abs(planner.totalTime - baselineTime) > 30 {
                HStack {
                    Image(systemName: "clock.arrow.trianglehead.counterclockwise.rotate.90")
                    Text(T("Sinds je begon met bewerken: \(Format.signedDuration(planner.totalTime - baselineTime))",
                           "Since you started editing: \(Format.signedDuration(planner.totalTime - baselineTime))"))
                }
                .font(.footnote)
                .foregroundStyle(.secondary)
            }
        }
    }

    private func stat(_ value: String, _ label: String) -> some View {
        VStack(spacing: 2) {
            Text(value).font(.title3.weight(.semibold)).monospacedDigit()
            Text(label).font(.caption).foregroundStyle(.secondary)
        }
    }

    private var skippedBanner: some View {
        Section {
            HStack(alignment: .top, spacing: 10) {
                Image(systemName: "exclamationmark.triangle")
                    .foregroundStyle(.orange)
                VStack(alignment: .leading, spacing: 2) {
                    Text(T("\(planner.skipped.count) punten overgeslagen",
                           "\(planner.skipped.count) points skipped"))
                    Text(T("Ze staan onderaan onder Overgeslagen, met de reden erbij.",
                           "They're at the bottom under Skipped, with the reason."))
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
            }
        }
    }
}

// MARK: - Regel

struct HighlightRow: View {
    let highlight: RouteHighlight

    var body: some View {
        HStack(spacing: 12) {
            Image(systemName: highlight.role.symbolName)
                .foregroundStyle(tint)
                .frame(width: 22)

            VStack(alignment: .leading, spacing: 3) {
                HStack(spacing: 4) {
                    Text(highlight.name)
                        .lineLimit(1)
                    if highlight.isPinned {
                        Image(systemName: "pin.fill")
                            .font(.caption2)
                            .foregroundStyle(.orange)
                    }
                }
                HStack(spacing: 6) {
                    if let along = highlight.alongRoute {
                        Text(Format.distance(along))
                            .monospacedDigit()
                    }
                    Text(highlight.statusText(AppLanguage.current))
                        .foregroundStyle(tint)
                }
                .font(.caption)
                .foregroundStyle(.secondary)
            }

            Spacer(minLength: 8)

            Image(systemName: "chevron.right")
                .font(.caption.weight(.semibold))
                .foregroundStyle(.tertiary)
        }
        .contentShape(Rectangle())
    }

    /// Groen = aan de weg, amber = zichtbaar maar op afstand, rood = kost tijd.
    private var tint: Color {
        if highlight.spur != nil { return .red }
        if highlight.role == .detour { return .red }
        guard let offset = highlight.offset else { return .secondary }
        if offset < HighlightTuning.roadside { return .green }
        if offset < HighlightTuning.visible { return .orange }
        return .red
    }
}

// MARK: - Detail

struct HighlightDetailView: View {

    let highlight: RouteHighlight
    @ObservedObject var planner: RoutePlanner
    let discovery: CorridorDiscovery

    @Environment(\.dismiss) private var dismiss
    @State private var name: String = ""
    @State private var showingReplace = false

    /// De planner herberekent tijdens het bewerken, dus altijd de verse versie
    /// pakken in plaats van de kopie waarop is getikt.
    private var current: RouteHighlight {
        planner.highlights.first { $0.id == highlight.id } ?? highlight
    }

    var body: some View {
        Form {
            Section {
                TextField(T("Naam", "Name"), text: $name)
                    .onSubmit {
                        if name != highlight.name, !name.isEmpty {
                            planner.rename(highlight.id, to: name)
                        }
                    }
                if let subtitle = current.subtitle {
                    LabeledContent(T("Soort", "Kind"), value: subtitle)
                }
                LabeledContent(T("Ligging", "Position"),
                               value: current.statusText(AppLanguage.current))
                if let along = current.alongRoute {
                    LabeledContent(T("Langs de route", "Along the route"),
                                   value: Format.distance(along))
                }
            }

            Section {
                Picker(T("Rol", "Role"), selection: Binding(
                    get: { current.role },
                    set: { planner.setRole($0, for: highlight.id) }
                )) {
                    ForEach([HighlightRole.waypoint, .detour, .driveBy, .skipped], id: \.self) { role in
                        Label(role.title(AppLanguage.current), systemImage: role.symbolName)
                            .tag(role)
                    }
                }
                .pickerStyle(.inline)
            } header: {
                Text(T("Wat doet de route met dit punt", "What the route does with this point"))
            } footer: {
                Text(roleExplanation)
            }

            Section {
                Toggle(T("Vastzetten", "Pin"), isOn: Binding(
                    get: { current.isPinned },
                    set: { planner.setPinned($0, for: highlight.id) }
                ))
                Button {
                    showingReplace = true
                } label: {
                    Label(T("Vervang door…", "Replace with…"), systemImage: "arrow.triangle.2.circlepath")
                }
                Button(role: .destructive) {
                    planner.remove(highlight.id)
                    dismiss()
                } label: {
                    Label(T("Uit de route halen", "Remove from route"), systemImage: "trash")
                }
            } footer: {
                Text(T("Een vastgezet punt blijft staan, ook als de omweg buiten het budget valt.",
                       "A pinned point stays, even when its detour exceeds the budget."))
            }

            if let story = current.story(AppLanguage.current) {
                Section(T("Verhaal", "Story")) {
                    Text(story).font(.callout)
                }
            }
        }
        .navigationTitle(current.name)
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItem(placement: .confirmationAction) {
                Button(T("Klaar", "Done")) { dismiss() }
            }
        }
        .sheet(isPresented: $showingReplace) {
            NavigationStack {
                ReplaceHighlightView(highlight: highlight,
                                     planner: planner,
                                     discovery: discovery) {
                    showingReplace = false
                    dismiss()
                }
            }
        }
        .onAppear { name = highlight.name }
    }

    private var roleExplanation: String {
        switch current.role {
        case .waypoint:
            return T("De route gaat hier gegarandeerd doorheen.",
                     "The route is guaranteed to pass through here.")
        case .detour:
            if let spur = current.spur {
                return T("Doodlopend: \(spur.label("nl")). Overweeg 'Onderweg vertellen' of overslaan.",
                         "Dead end: \(spur.label("en")). Consider drive-by or skipping.")
            }
            return T("De route buigt om naar dit punt.",
                     "The route bends to reach this point.")
        case .driveBy:
            return T("De route blijft zoals hij is; het punt wordt verteld terwijl je passeert.",
                     "The route stays as it is; the point is narrated as you pass.")
        case .skipped:
            return T("Blijft in de lijst staan, maar wordt niet verteld en verandert de route niet.",
                     "Stays in the list, but isn't narrated and doesn't change the route.")
        }
    }
}
