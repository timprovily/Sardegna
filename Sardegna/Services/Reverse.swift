import Foundation

/// Driving a route the other way round.
///
/// Reversing the line and the order of the stops is the easy half. The
/// awkward half is the writing: a guide that says "on your right stands
/// Torre Argentina" is simply wrong once you approach from the south, and a
/// story that opens with "you're leaving Alghero" now plays at the end.
///
/// Left and right are fixable, and are fixed here. The opening and closing
/// framing is not — that would need the text rewriting, not patching — so
/// the app says so out loud at the start of a reversed drive rather than
/// quietly reading something that does not match what you can see.
enum Reverse {

    /// Builds the mirror image of a route.
    ///
    /// The id gains a suffix so cached road geometry does not collide — the
    /// reverse of a road is genuinely a different set of turns — while
    /// `baseID` keeps pointing at the original, so any long stories already
    /// written for this route are still found.
    static func route(_ route: Route, _ language: Language) -> Route {
        var reversed = route
        reversed.id = "\(route.id)--rev"
        reversed.baseID = route.baseID ?? route.id
        reversed.reversed = true
        reversed.name = LocalizedText(
            nl: reversedName(route.name.nl, .nl),
            en: reversedName(route.name.en, .en)
        )
        reversed.waypoints = route.waypoints.reversed()
        reversed.geometry = route.geometry.map { $0.reversed() }
        reversed.highlights = route.highlights.reversed()
        return reversed
    }

    /// Swaps the two halves of a name like "Alghero → Bosa: de Litoranea".
    private static func swapName(_ name: String) -> String? {
        guard name.contains("→") else { return nil }

        // Keep anything after a colon — that is the road's own name, not a
        // direction.
        let colonParts = name.split(separator: ":", maxSplits: 1, omittingEmptySubsequences: false)
        let head = String(colonParts[0])
        let tail = colonParts.count > 1 ? ":" + String(colonParts[1]) : ""

        let sides = head.components(separatedBy: "→").map {
            $0.trimmingCharacters(in: .whitespaces)
        }
        guard sides.count == 2 else { return nil }
        return "\(sides[1]) → \(sides[0])\(tail)"
    }

    private static func reversedName(_ name: String, _ language: Language) -> String {
        if let swapped = swapName(name) { return swapped }
        return language == .nl ? "\(name) (omgekeerd)" : "\(name) (reversed)"
    }

    /// Flips left and right in a piece of spoken text.
    ///
    /// Dutch is safe to swap from an explicit list: a pattern like
    /// `rechts\w*` looks tidier but turns "rechtstreeks" into
    /// "linkstreeks" and "de rechter" — a judge — into "de linker". Word
    /// boundaries plus a fixed list leave every compound alone.
    ///
    /// English is not safe to swap wholesale at all. "The right ones", "in
    /// his own right", "right away" all mean something else entirely, so
    /// English only flips inside phrases that can only be spatial.
    static func flipDirections(_ text: String, _ language: Language) -> String {
        guard !text.isEmpty else { return text }

        if language == .nl {
            let pairs: [String: String] = [
                "links": "rechts", "rechts": "links",
                "linksaf": "rechtsaf", "rechtsaf": "linksaf",
                "linkerhand": "rechterhand", "rechterhand": "linkerhand",
                "linkerkant": "rechterkant", "rechterkant": "linkerkant",
                "linkerzijde": "rechterzijde", "rechterzijde": "linkerzijde"
            ]
            // Longest first, so "linksaf" is matched before "links".
            let alternatives = pairs.keys.sorted { $0.count > $1.count }.joined(separator: "|")
            return replace(
                in: text,
                pattern: "\\b(\(alternatives))\\b",
                options: [.caseInsensitive]
            ) { match in
                guard let swapped = pairs[match.lowercased()] else { return match }
                return matchCase(of: match, applyingTo: swapped)
            }
        }

        return replace(
            in: text,
            pattern: "\\b(on|to|at|along) (your|the) (right|left)\\b",
            options: [.caseInsensitive]
        ) { match in
            let words = match.split(separator: " ").map(String.init)
            guard words.count == 3 else { return match }
            let side = words[2]
            let swapped = side.lowercased() == "right" ? "left" : "right"
            return "\(words[0]) \(words[1]) \(matchCase(of: side, applyingTo: swapped))"
        }
    }

    private static func matchCase(of original: String, applyingTo replacement: String) -> String {
        guard let first = original.first, first.isUppercase else { return replacement }
        return replacement.prefix(1).uppercased() + replacement.dropFirst()
    }

    private static func replace(in text: String,
                                pattern: String,
                                options: NSRegularExpression.Options,
                                transform: (String) -> String) -> String {
        guard let regex = try? NSRegularExpression(pattern: pattern, options: options) else {
            return text
        }
        let source = text as NSString
        var result = ""
        var cursor = 0

        for match in regex.matches(in: text, range: NSRange(location: 0, length: source.length)) {
            result += source.substring(with: NSRange(location: cursor, length: match.range.location - cursor))
            result += transform(source.substring(with: match.range))
            cursor = match.range.location + match.range.length
        }
        result += source.substring(from: cursor)
        return result
    }
}
