import SwiftUI

/// The same palette as the web build: cool granite base, sea-teal accent,
/// porphyry red reserved for the one moment the guide is speaking.
///
/// Colours are resolved against the environment's colour scheme rather
/// than defined in an asset catalogue, so the app's own light/dark setting
/// (which can follow the actual sun, not the phone) drives them directly.
struct Palette {
    let ink: Color
    let slate: Color
    let seam: Color
    let quartz: Color
    let ash: Color
    let sea: Color
    let shallow: Color
    let porphyry: Color
    /// Dining accent — bread, wine, evening light. Kept separate from
    /// porphyry (speaking) and sea (navigation) so the eye reads it as its
    /// own category, not a variant of an existing one.
    let amber: Color
    let amberSoft: Color

    static let dark = Palette(
        ink: Color(hex: 0x101418),
        slate: Color(hex: 0x1D242A),
        seam: Color(hex: 0x343D45),
        quartz: Color(hex: 0xEFEDE8),
        ash: Color(hex: 0x9CA3A8),
        sea: Color(hex: 0x1B93A8),
        shallow: Color(hex: 0x53C4CF),
        porphyry: Color(hex: 0xC25030),
        amber: Color(hex: 0xC9974A),
        amberSoft: Color(hex: 0xE8C583)
    )

    /// Warm paper rather than pure white — the island's limestone and
    /// sand, so it does not glare in bright sun. Accents darken because
    /// the light teal that reads well on near-black disappears on paper.
    static let light = Palette(
        ink: Color(hex: 0xF5F2EC),
        slate: Color(hex: 0xFFFFFF),
        seam: Color(hex: 0xDCD5C9),
        quartz: Color(hex: 0x1A1F24),
        ash: Color(hex: 0x6C7379),
        sea: Color(hex: 0x0E7B8D),
        shallow: Color(hex: 0x0B6577),
        porphyry: Color(hex: 0xA83E20),
        amber: Color(hex: 0xA8762F),
        amberSoft: Color(hex: 0x8A5F22)
    )

    static func of(_ scheme: ColorScheme) -> Palette {
        scheme == .dark ? .dark : .light
    }

    /// One colour per route on the overview map, spread around the wheel
    /// so a dozen lines stay legible together.
    static let routeColors: [Color] = [
        Color(hex: 0xE8837A), Color(hex: 0xF2B25A), Color(hex: 0xE8D45A),
        Color(hex: 0x9BBF6B), Color(hex: 0x5FB8A8), Color(hex: 0x6FA8DC),
        Color(hex: 0x8C93E8), Color(hex: 0xC792EA)
    ]

    static func routeColor(_ index: Int) -> Color {
        routeColors[((index % routeColors.count) + routeColors.count) % routeColors.count]
    }
}

extension Color {
    init(hex: UInt32) {
        self.init(
            .sRGB,
            red: Double((hex >> 16) & 0xFF) / 255,
            green: Double((hex >> 8) & 0xFF) / 255,
            blue: Double(hex & 0xFF) / 255,
            opacity: 1
        )
    }
}

private struct PaletteKey: EnvironmentKey {
    static let defaultValue: Palette = .dark
}

extension EnvironmentValues {
    var palette: Palette {
        get { self[PaletteKey.self] }
        set { self[PaletteKey.self] = newValue }
    }
}

// ── Shared building blocks ────────────────────────────────────────────

/// The card every panel in the app sits in.
struct PanelBackground: ViewModifier {
    @Environment(\.palette) private var palette

    func body(content: Content) -> some View {
        content
            .padding(16)
            .background(
                RoundedRectangle(cornerRadius: 16, style: .continuous)
                    .fill(palette.slate)
            )
            .overlay(
                RoundedRectangle(cornerRadius: 16, style: .continuous)
                    .strokeBorder(palette.seam, lineWidth: 1)
            )
    }
}

extension View {
    func panel() -> some View { modifier(PanelBackground()) }
}

/// The small uppercase label that heads each section.
struct SectionEyebrow: View {
    @Environment(\.palette) private var palette
    let text: String

    var body: some View {
        Text(text.uppercased())
            .font(.system(size: 12, weight: .semibold, design: .rounded))
            .tracking(1.2)
            .foregroundStyle(palette.ash)
    }
}

/// A pill badge: "EIGEN", "GEDEELD", "OMGEKEERD".
struct Badge: View {
    let text: String
    let color: Color

    var body: some View {
        Text(text)
            .font(.system(size: 10, weight: .bold, design: .rounded))
            .tracking(0.8)
            .padding(.horizontal, 7)
            .padding(.vertical, 3)
            .background(color.opacity(0.18), in: Capsule())
            .foregroundStyle(color)
    }
}
