import Foundation
import Combine

/// Remembers which country sections you folded away.
///
/// The rule underneath is automatic: the nearest country is open, anything
/// further than a few hundred kilometres starts closed. That is what makes
/// the screen useful in Delft in January — Italy folds itself away until
/// you are near it — without needing a decision from you.
///
/// Folding or unfolding a country by hand overrides the rule for that
/// country and is remembered. "Automatic" in the menu clears the overrides.
@MainActor
final class CollapseState: ObservableObject {

    /// Countries whose nearest route is further away than this start
    /// folded. Two hundred and fifty kilometres is roughly "not this trip".
    static var autoCollapseMetres: Double = 250_000

    @Published private var manual: [String: Bool] = [:]
    private let key: String

    /// - Parameter scope: keeps the home screen and the shared library
    ///   apart. Folding Italy away in your own list should say nothing
    ///   about what other people have published.
    init(scope: String) {
        self.key = "sardegna.collapsed.\(scope)"
        manual = (UserDefaults.standard.dictionary(forKey: key) as? [String: Bool]) ?? [:]
    }

    func isCollapsed(_ groupKey: String, distance: Double, isNearest: Bool) -> Bool {
        if let byHand = manual[groupKey] { return byHand }
        if isNearest { return false }
        guard distance.isFinite else { return false }
        return distance > Self.autoCollapseMetres
    }

    func toggle(_ groupKey: String, currently: Bool) {
        manual[groupKey] = !currently
        save()
    }

    func collapseAll(_ keys: [String]) {
        for key in keys { manual[key] = true }
        save()
    }

    func expandAll(_ keys: [String]) {
        for key in keys { manual[key] = false }
        save()
    }

    /// Back to the distance rule.
    func clear() {
        manual.removeAll()
        save()
    }

    private func save() {
        UserDefaults.standard.set(manual, forKey: key)
    }
}
