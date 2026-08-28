import SwiftUI
import MapKit

/// The places on one route, and what the line does about each of them.
///
/// The colour of the status line is the whole screen in one glance: teal
/// means it sits on the road and costs nothing, amber means you will see it
/// but at a distance, porphyry means the route is bending — or doubling
/// back — to reach it.
struct RoutePointsView: View {
    @EnvironmentObject private var model: AppModel
    @EnvironmentObject private var edits: RouteEditStore
    @Environment(\.palette) private var palette
    @Environment(\.dismiss) private var dismiss

    @StateObject private var points: RoutePointsModel

    @State private var chosen: Highlight?
    @State private var adding = false

    init(route: Route, edits: RouteEditStore, enrichment: EnrichmentService, language: Language) {
        _points = StateObject(wrappedValue: RoutePointsModel(
            route: route, edits: edits, enrichment: enrichment, language: language
        ))
    }

    private var language: Language { model.language }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 20) {
                summary

                if points.doublesBack {
                    warning(model.string(.pointsDoublesBack), symbol: "arrow.uturn.left")
                }
                if !points.dropped.isEmpty {
                    warning(
                        Strings.text(.pointsDroppedBanner, language, ["n": "\(points.dropped.count)"]),
                        symbol: "exclamationmark.triangle"
                    )
                }

                section(model.string(.pointsAlongTheWay)) {
                    ForEach(points.sorted(points.live)) { place in
                        Button { chosen = place } label: { row(place) }
                            .buttonStyle(.plain)
                    }
                }

                if !points.skipped.isEmpty {
                    section(model.string(.pointsSkipped)) {
                        ForEach(points.sorted(points.skipped)) { place in
                            skippedRow(place)
                        }
                    }
                }

                Text(model.string(.pointsFooter))
                    .font(.footnote)
                    .foregroundStyle(palette.ash)
            }
            .padding(20)
        }
        .background(palette.ink.ignoresSafeArea())
        .navigationTitle(model.string(.pointsTitle))
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItem(placement: .topBarLeading) {
                Button {
                    points.undo()
                } label: {
                    Image(systemName: "arrow.uturn.backward")
                }
                .disabled(!points.canUndo)
                .accessibilityLabel(model.string(.pointsUndo))
            }
            ToolbarItem(placement: .topBarTrailing) {
                Menu {
                    Button {
                        adding = true
                    } label: {
                        Label(model.string(.pointsAdd), systemImage: "plus")
                    }
                    if points.isEdited {
                        Button(role: .destructive) {
                            points.restoreOriginal()
                        } label: {
                            Label(model.string(.pointsRestoreOriginal),
                                  systemImage: "arrow.counterclockwise")
                        }
                    }
                } label: {
                    Image(systemName: "ellipsis.circle")
                }
            }
        }
        .overlay(alignment: .bottom) {
            if points.isWorking {
                HStack(spacing: 10) {
                    ProgressView().tint(palette.shallow)
                    Text(points.progressNote ?? model.string(.pointsMeasuring))
                        .font(.footnote)
                        .foregroundStyle(palette.quartz)
                }
                .padding(.horizontal, 16)
                .padding(.vertical, 12)
                .background(
                    Capsule().fill(palette.slate)
                        .overlay(Capsule().strokeBorder(palette.seam, lineWidth: 1))
                )
                .padding(.bottom, 20)
            }
        }
        .sheet(item: $chosen) { place in
            NavigationStack {
                PointDetailSheet(place: place, points: points)
            }
            .presentationDetents([.medium, .large])
        }
        .sheet(isPresented: $adding) {
            NavigationStack {
                AddPointSheet(points: points)
            }
        }
        .task { await points.build() }
    }

    // ── Pieces ────────────────────────────────────────────────────────

    private var summary: some View {
        HStack(spacing: 0) {
            stat(Geo.formatDistance(points.totalMetres, language), model.string(.detailDistance))
            divider
            stat(duration(points.totalSeconds), model.string(.detailDuration))
            divider
            stat("\(points.live.count)", model.string(.pointsCount))
        }
        .panel()
    }

    private var divider: some View {
        Rectangle().fill(palette.seam).frame(width: 1, height: 30)
    }

    private func stat(_ value: String, _ label: String) -> some View {
        VStack(spacing: 3) {
            Text(value)
                .font(.system(size: 18, weight: .semibold, design: .rounded))
                .foregroundStyle(palette.quartz)
                .monospacedDigit()
            Text(label)
                .font(.caption)
                .foregroundStyle(palette.ash)
        }
        .frame(maxWidth: .infinity)
    }

    private func warning(_ text: String, symbol: String) -> some View {
        HStack(alignment: .top, spacing: 10) {
            Image(systemName: symbol).foregroundStyle(palette.porphyry)
            Text(text)
                .font(.footnote)
                .foregroundStyle(palette.quartz)
                .fixedSize(horizontal: false, vertical: true)
        }
        .panel()
    }

    private func section<Content: View>(_ title: String,
                                        @ViewBuilder content: () -> Content) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            SectionEyebrow(text: title)
            content()
        }
    }

    private func row(_ place: Highlight) -> some View {
        let placement = points.placement(place.id)
        return HStack(spacing: 12) {
            Image(systemName: placement?.role.symbol ?? "mappin")
                .font(.system(size: 15))
                .foregroundStyle(tint(placement))
                .frame(width: 22)

            VStack(alignment: .leading, spacing: 5) {
                HStack(spacing: 6) {
                    Text(place.name[language])
                        .font(.system(size: 16, weight: .semibold, design: .rounded))
                        .foregroundStyle(palette.quartz)
                        .multilineTextAlignment(.leading)
                    if points.isPinned(place.id) {
                        Image(systemName: "pin.fill")
                            .font(.system(size: 10))
                            .foregroundStyle(palette.amber)
                    }
                }
                HStack(spacing: 8) {
                    if let placement {
                        Text(Geo.formatDistance(placement.alongMetres, language))
                            .foregroundStyle(palette.ash)
                            .monospacedDigit()
                        Text(placement.status(language))
                            .foregroundStyle(tint(placement))
                    }
                }
                .font(.caption)
            }

            Spacer(minLength: 0)
            Image(systemName: "chevron.right").foregroundStyle(palette.ash)
        }
        .panel()
    }

    private func skippedRow(_ place: Highlight) -> some View {
        HStack(spacing: 12) {
            VStack(alignment: .leading, spacing: 3) {
                Text(place.name[language])
                    .font(.system(size: 15, weight: .medium, design: .rounded))
                    .foregroundStyle(palette.ash)
                if let note = points.placement(place.id)?.note {
                    Text(note).font(.caption).foregroundStyle(palette.ash)
                }
            }
            Spacer(minLength: 0)
            Button(model.string(.pointsRestore)) {
                points.restore(place.id)
            }
            .font(.system(size: 14, weight: .semibold, design: .rounded))
            .foregroundStyle(palette.sea)
            .buttonStyle(.plain)
        }
        .panel()
    }

    /// Teal on the road, amber at a distance, porphyry when it costs time.
    private func tint(_ placement: Placement?) -> Color {
        guard let placement else { return palette.ash }
        if placement.spur != nil || placement.role == .detour { return palette.porphyry }
        if placement.isRoadside { return palette.shallow }
        if placement.isVisible { return palette.amber }
        return palette.porphyry
    }

    private func duration(_ seconds: Double) -> String {
        let total = Int(seconds.rounded())
        let hours = total / 3600, minutes = (total % 3600) / 60
        return hours == 0 ? "\(minutes) min" : "\(hours) u \(minutes)"
    }
}

// ── One place ─────────────────────────────────────────────────────────

private struct PointDetailSheet: View {
    @EnvironmentObject private var model: AppModel
    @Environment(\.palette) private var palette
    @Environment(\.dismiss) private var dismiss

    let place: Highlight
    @ObservedObject var points: RoutePointsModel

    @State private var replacing = false

    private var language: Language { model.language }
    private var placement: Placement? { points.placement(place.id) }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 20) {
                if let placement {
                    VStack(alignment: .leading, spacing: 8) {
                        SectionEyebrow(text: model.string(.pointsPosition))
                        Text(placement.status(language))
                            .font(.system(size: 17, weight: .semibold, design: .rounded))
                            .foregroundStyle(palette.quartz)
                        Text(Strings.text(.pointsAlongRoute, language, [
                            "d": Geo.formatDistance(placement.alongMetres, language)
                        ]))
                        .font(.footnote)
                        .foregroundStyle(palette.ash)
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .panel()
                }

                VStack(alignment: .leading, spacing: 10) {
                    SectionEyebrow(text: model.string(.pointsRole))
                    ForEach(HighlightRole.allCases, id: \.self) { role in
                        Button {
                            points.setRole(role, for: place.id)
                        } label: {
                            HStack(spacing: 10) {
                                Image(systemName: role.symbol)
                                    .frame(width: 20)
                                    .foregroundStyle(placement?.role == role ? palette.sea : palette.ash)
                                Text(role.label(language))
                                    .font(.system(size: 15, design: .rounded))
                                    .foregroundStyle(palette.quartz)
                                Spacer()
                                if placement?.role == role {
                                    Image(systemName: "checkmark").foregroundStyle(palette.sea)
                                }
                            }
                            .contentShape(Rectangle())
                        }
                        .buttonStyle(.plain)
                    }
                    Text(explanation)
                        .font(.caption)
                        .foregroundStyle(palette.ash)
                        .padding(.top, 2)
                        .fixedSize(horizontal: false, vertical: true)
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                .panel()

                VStack(alignment: .leading, spacing: 12) {
                    Toggle(isOn: Binding(
                        get: { points.isPinned(place.id) },
                        set: { points.setPinned($0, for: place.id) }
                    )) {
                        Text(model.string(.pointsPin))
                            .font(.system(size: 15, design: .rounded))
                            .foregroundStyle(palette.quartz)
                    }
                    .tint(palette.sea)

                    Text(model.string(.pointsPinHint))
                        .font(.caption)
                        .foregroundStyle(palette.ash)
                        .fixedSize(horizontal: false, vertical: true)

                    Button {
                        replacing = true
                    } label: {
                        Label(model.string(.pointsReplace), systemImage: "arrow.triangle.2.circlepath")
                            .frame(maxWidth: .infinity)
                    }
                    .buttonStyle(.bordered)
                    .tint(palette.sea)

                    Button(role: .destructive) {
                        points.remove(place.id)
                        dismiss()
                    } label: {
                        Label(model.string(.pointsRemove), systemImage: "trash")
                            .frame(maxWidth: .infinity)
                    }
                    .buttonStyle(.bordered)
                    .tint(palette.porphyry)
                }
                .panel()

                VStack(alignment: .leading, spacing: 8) {
                    SectionEyebrow(text: model.string(.detailStories))
                    Text(place.script[language])
                        .font(.callout)
                        .foregroundStyle(palette.quartz)
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                .panel()
            }
            .padding(20)
        }
        .background(palette.ink.ignoresSafeArea())
        .navigationTitle(place.name[language])
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItem(placement: .confirmationAction) {
                Button(model.string(.close)) { dismiss() }
            }
        }
        .sheet(isPresented: $replacing) {
            NavigationStack {
                ReplacePointSheet(place: place, points: points) {
                    replacing = false
                    dismiss()
                }
            }
        }
    }

    private var explanation: String {
        switch placement?.role {
        case .waypoint:
            return model.string(.pointsRoleWaypointHint)
        case .detour:
            if let spur = placement?.spur {
                return Strings.text(.pointsRoleSpurHint, language, ["s": spur.label(language)])
            }
            return model.string(.pointsRoleDetourHint)
        case .driveBy:
            return model.string(.pointsRoleDriveByHint)
        default:
            return model.string(.pointsRoleSkippedHint)
        }
    }
}

// ── Replacing ─────────────────────────────────────────────────────────

private struct ReplacePointSheet: View {
    @EnvironmentObject private var model: AppModel
    @Environment(\.palette) private var palette
    @Environment(\.dismiss) private var dismiss

    let place: Highlight
    @ObservedObject var points: RoutePointsModel
    var onReplaced: () -> Void

    @State private var candidates: [Highlight] = []
    @State private var loading = true

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 12) {
                if loading {
                    HStack(spacing: 10) {
                        ProgressView().tint(palette.shallow)
                        Text(model.string(.pointsSearching))
                            .font(.footnote)
                            .foregroundStyle(palette.ash)
                    }
                    .panel()
                } else if candidates.isEmpty {
                    Text(model.string(.pointsNothingNearby))
                        .font(.footnote)
                        .foregroundStyle(palette.ash)
                        .panel()
                } else {
                    ForEach(candidates) { candidate in
                        Button {
                            points.replace(place.id, with: candidate)
                            onReplaced()
                        } label: {
                            CandidateRow(candidate: candidate, line: points.line)
                        }
                        .buttonStyle(.plain)
                    }
                }
            }
            .padding(20)
        }
        .background(palette.ink.ignoresSafeArea())
        .navigationTitle(model.string(.pointsReplace))
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItem(placement: .cancellationAction) {
                Button(model.string(.close)) { dismiss() }
            }
        }
        .task {
            candidates = await points.alternatives(near: place)
            loading = false
        }
    }
}

// ── Adding ────────────────────────────────────────────────────────────

private struct AddPointSheet: View {
    @EnvironmentObject private var model: AppModel
    @Environment(\.palette) private var palette
    @Environment(\.dismiss) private var dismiss

    @ObservedObject var points: RoutePointsModel

    @State private var query = ""
    @State private var results: [Highlight] = []
    @State private var searching = false

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 12) {
                HStack(spacing: 10) {
                    TextField(model.string(.pointsSearchPrompt), text: $query)
                        .textFieldStyle(.plain)
                        .foregroundStyle(palette.quartz)
                        .submitLabel(.search)
                        .onSubmit { run() }
                    Button {
                        run()
                    } label: {
                        Image(systemName: "magnifyingglass").foregroundStyle(palette.sea)
                    }
                }
                .panel()

                if searching {
                    ProgressView().tint(palette.shallow).frame(maxWidth: .infinity)
                }

                ForEach(results) { candidate in
                    Button {
                        points.add(candidate)
                        dismiss()
                    } label: {
                        CandidateRow(candidate: candidate, line: points.line)
                    }
                    .buttonStyle(.plain)
                }
            }
            .padding(20)
        }
        .background(palette.ink.ignoresSafeArea())
        .navigationTitle(model.string(.pointsAdd))
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItem(placement: .cancellationAction) {
                Button(model.string(.close)) { dismiss() }
            }
        }
    }

    private func run() {
        searching = true
        Task {
            results = await points.search(query)
            searching = false
        }
    }
}

private struct CandidateRow: View {
    @EnvironmentObject private var model: AppModel
    @Environment(\.palette) private var palette

    let candidate: Highlight
    let line: [GeoPoint]

    var body: some View {
        let offRoute = Geo.distanceToPolyline(candidate.point, line)
        return HStack(spacing: 12) {
            VStack(alignment: .leading, spacing: 4) {
                Text(candidate.name[model.language])
                    .font(.system(size: 15, weight: .semibold, design: .rounded))
                    .foregroundStyle(palette.quartz)
                    .multilineTextAlignment(.leading)
                Text(offRoute < Tuning.roadside
                     ? model.string(.pointsRoadside)
                     : Strings.text(.pointsOffRoute, model.language, [
                        "d": Geo.formatDistance(offRoute, model.language)
                       ]))
                .font(.caption)
                .foregroundStyle(offRoute <= Tuning.visible ? palette.shallow : palette.amber)
            }
            Spacer(minLength: 0)
            Image(systemName: "plus.circle").foregroundStyle(palette.sea)
        }
        .panel()
    }
}
