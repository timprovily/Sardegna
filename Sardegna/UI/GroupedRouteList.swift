//
//  GroupedRouteList.swift
//  Sardegna
//
//  Routes gegroepeerd per land, met streek als tweede laag. Het land waar je
//  nu bent staat open en bovenaan; de rest begint dicht en onthoudt wat je
//  zelf openzet.
//
//  Gebruik dezelfde weergave voor je eigen bibliotheek en voor de gedeelde
//  routes; alleen de `scope` verschilt zodat de inklapstanden niet in elkaars
//  vaarwater zitten.
//

import SwiftUI
import CoreLocation

// MARK: - Landen opzoeken

@MainActor
public final class LocalityIndex: ObservableObject {

    @Published public private(set) var byRoute: [String: RouteLocality] = [:]
    @Published public private(set) var isResolving = false

    public init() {}

    public func locality(for id: String) -> RouteLocality? { byRoute[id] }

    /// Zoekt ontbrekende landen op. Al bekende blijven staan, dus dit is
    /// veilig om vaker aan te roepen.
    public func resolve<Route: GroupableRoute>(_ routes: [Route]) async {
        let missing = routes.filter { byRoute[$0.groupingID] == nil }
        guard !missing.isEmpty else { return }
        isResolving = true
        defer { isResolving = false }

        for route in missing {
            let found = await LocalityResolver.shared.locality(for: route.startCoordinate)
            byRoute[route.groupingID] = found
        }
    }

    /// Handmatig zetten, bijvoorbeeld voor een route die je zelf hebt getekend.
    public func set(_ locality: RouteLocality, for id: String) {
        byRoute[id] = locality
    }
}

// MARK: - Lijst

public struct GroupedRouteList<Route: GroupableRoute, Row: View>: View {

    private let routes: [Route]
    private let userLocation: CLLocationCoordinate2D?
    private let row: (Route) -> Row

    @StateObject private var collapse: CollapseState
    @StateObject private var localities = LocalityIndex()

    /// - Parameter scope: "library" of "shared"; houdt de inklapstanden apart.
    public init(routes: [Route],
                userLocation: CLLocationCoordinate2D?,
                scope: String,
                @ViewBuilder row: @escaping (Route) -> Row) {
        self.routes = routes
        self.userLocation = userLocation
        self.row = row
        _collapse = StateObject(wrappedValue: CollapseState(scope: scope))
    }

    private var groups: [CountryGroup<Route>] {
        RouteGrouper.group(routes, near: userLocation) { route in
            localities.locality(for: route.groupingID) ?? route.locality
        }
    }

    public var body: some View {
        List {
            ForEach(Array(groups.enumerated()), id: \.element.id) { position, group in
                countrySection(group, isNearest: position == 0)
            }
        }
        .listStyle(.insetGrouped)
        .toolbar {
            ToolbarItem(placement: .topBarTrailing) {
                Menu {
                    Button {
                        collapse.collapseAll(groups.map(\.id))
                    } label: {
                        Label(T("Alles inklappen", "Collapse all"),
                              systemImage: "rectangle.compress.vertical")
                    }
                    Button {
                        collapse.expandAll(groups.map(\.id))
                    } label: {
                        Label(T("Alles uitklappen", "Expand all"),
                              systemImage: "rectangle.expand.vertical")
                    }
                    Divider()
                    Button {
                        collapse.clearManual()
                    } label: {
                        Label(T("Automatisch", "Automatic"), systemImage: "wand.and.sparkles")
                    }
                } label: {
                    Image(systemName: "line.3.horizontal.decrease.circle")
                }
            }
        }
        .task(id: routes.map(\.groupingID)) {
            await localities.resolve(routes)
        }
    }

    // MARK: Land

    @ViewBuilder
    private func countrySection(_ group: CountryGroup<Route>, isNearest: Bool) -> some View {
        let collapsed = collapse.isCollapsed(groupID: group.id,
                                             nearest: group.nearest,
                                             isNearestGroup: isNearest)
        Section {
            if !collapsed {
                if group.showsRegions {
                    ForEach(group.regions) { region in
                        regionRows(region, countryID: group.id)
                    }
                } else {
                    ForEach(group.allRoutes) { route in
                        row(route)
                    }
                }
            }
        } header: {
            CountryHeader(group: group,
                          collapsed: collapsed,
                          isNearest: isNearest) {
                withAnimation(.snappy(duration: 0.22)) {
                    collapse.toggle(groupID: group.id, currentlyCollapsed: collapsed)
                }
            }
        }
    }

    // MARK: Streek

    @ViewBuilder
    private func regionRows(_ region: RegionGroup<Route>, countryID: String) -> some View {
        let id = "\(countryID)/region/\(region.id)"
        let collapsed = collapse.isCollapsed(groupID: id,
                                             nearest: region.nearest,
                                             isNearestGroup: false)
        Button {
            withAnimation(.snappy(duration: 0.2)) {
                collapse.toggle(groupID: id, currentlyCollapsed: collapsed)
            }
        } label: {
            HStack(spacing: 8) {
                Image(systemName: "chevron.right")
                    .font(.caption2.weight(.bold))
                    .foregroundStyle(.tertiary)
                    .rotationEffect(.degrees(collapsed ? 0 : 90))
                Text(region.name == "—" ? T("Overig", "Other") : region.name)
                    .font(.subheadline.weight(.medium))
                Spacer()
                Text("\(region.routes.count)")
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .monospacedDigit()
            }
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .listRowBackground(Color.clear)

        if !collapsed {
            ForEach(region.routes) { route in
                row(route)
            }
        }
    }
}

// MARK: - Landkop

struct CountryHeader<Route: GroupableRoute>: View {

    let group: CountryGroup<Route>
    let collapsed: Bool
    let isNearest: Bool
    let toggle: () -> Void

    var body: some View {
        Button(action: toggle) {
            HStack(spacing: 10) {
                Text(group.locality.flag)
                    .font(.title3)

                VStack(alignment: .leading, spacing: 1) {
                    Text(group.locality.localizedCountry(AppLanguage.current))
                        .font(.headline)
                        .textCase(nil)
                        .foregroundStyle(.primary)
                    if let nearest = group.nearest {
                        Text(isNearest
                             ? T("dichtstbij • \(Format.distance(nearest))",
                                 "nearest • \(Format.distance(nearest))")
                             : Format.distance(nearest))
                            .font(.caption)
                            .textCase(nil)
                            .foregroundStyle(.secondary)
                    }
                }

                Spacer()

                Text("\(group.routeCount)")
                    .font(.subheadline)
                    .monospacedDigit()
                    .foregroundStyle(.secondary)

                Image(systemName: "chevron.right")
                    .font(.caption.weight(.bold))
                    .foregroundStyle(.tertiary)
                    .rotationEffect(.degrees(collapsed ? 0 : 90))
            }
            .padding(.vertical, 6)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
    }
}

// MARK: - Voorbeeldregel

/// Regel die je in beide bibliotheken kunt gebruiken. Vervang gerust door je
/// eigen kaartweergave.
public struct RouteListRow: View {

    public var title: String
    public var subtitle: String?
    public var distance: CLLocationDistance
    public var duration: TimeInterval?
    public var distanceFromUser: CLLocationDistance?
    public var isCustomized: Bool

    public init(title: String,
                subtitle: String? = nil,
                distance: CLLocationDistance,
                duration: TimeInterval? = nil,
                distanceFromUser: CLLocationDistance? = nil,
                isCustomized: Bool = false) {
        self.title = title
        self.subtitle = subtitle
        self.distance = distance
        self.duration = duration
        self.distanceFromUser = distanceFromUser
        self.isCustomized = isCustomized
    }

    public var body: some View {
        VStack(alignment: .leading, spacing: 3) {
            HStack(spacing: 5) {
                Text(title).lineLimit(1)
                if isCustomized {
                    Image(systemName: "pencil.circle.fill")
                        .font(.caption2)
                        .foregroundStyle(.secondary)
                }
            }
            HStack(spacing: 8) {
                Text(Format.distance(distance))
                if let duration { Text(Format.duration(duration)) }
                if let distanceFromUser {
                    Text(T("\(Format.distance(distanceFromUser)) hiervandaan",
                           "\(Format.distance(distanceFromUser)) away"))
                        .foregroundStyle(.tertiary)
                }
            }
            .font(.caption)
            .foregroundStyle(.secondary)
            .monospacedDigit()
        }
    }
}
