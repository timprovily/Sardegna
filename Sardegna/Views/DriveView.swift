import SwiftUI

struct DriveView: View {
    @EnvironmentObject private var model: AppModel
    @EnvironmentObject private var settings: AppSettings
    @EnvironmentObject private var speech: SpeechService
    @EnvironmentObject private var tour: TourEngine
    @EnvironmentObject private var navigation: NavigationEngine
    @EnvironmentObject private var location: LocationService
    @Environment(\.palette) private var palette

    let route: Route

    @State private var confirmEnd = false
    @State private var currentImage: URL?

    var body: some View {
        // The map gets its own space rather than running underneath the
        // story card.
        //
        // Full-bleed looked better in a screenshot and was wrong in a car:
        // the camera centres on the middle of the *map*, so with the card
        // lying on top of the bottom third, your own position slid in
        // behind it — exactly the one dot you need to see. Giving the map
        // real bounds means the centre it aims at is a centre you can
        // actually look at. The top bar still floats, because it sits over
        // the far distance where nothing is happening.
        VStack(spacing: 0) {
            ZStack(alignment: .top) {
                DriveMap(route: route)
                topBar
            }
            bottomStack
        }
        .background(palette.ink)
        .alert(model.string(.driveEndConfirm), isPresented: $confirmEnd) {
            Button(model.string(.driveEnd), role: .destructive) { model.endDrive() }
            Button(model.string(.driveKeepDriving), role: .cancel) {}
        }
        .onChange(of: tour.speakingAbout?.id) { _, _ in
            Task { await loadImage() }
        }
    }

    // ── Top ───────────────────────────────────────────────────────────

    private var topBar: some View {
        VStack(spacing: 8) {
            HStack(alignment: .top, spacing: 10) {
                Button {
                    confirmEnd = true
                } label: {
                    Image(systemName: "xmark")
                        .font(.system(size: 15, weight: .bold))
                        .frame(width: 38, height: 38)
                        .background(.ultraThinMaterial, in: Circle())
                }
                .accessibilityLabel(model.string(.driveEnd))

                if settings.turnByTurnEnabled, let step = navigation.currentStep {
                    ManeuverBanner(step: step, distance: navigation.distanceToStep)
                } else {
                    Spacer(minLength: 0)
                }

                speedPill
            }
            .padding(.horizontal, 14)

            if navigation.approaching {
                notice(
                    model.language == .nl
                        ? "Onderweg naar het startpunt."
                        : "On the way to the start.",
                    color: palette.sea
                )
            } else if navigation.geometry.quality == .skeleton {
                notice(model.string(.driveSkeleton), color: palette.amber)
            } else if navigation.offRouteMetres > route.mode.offRouteThreshold {
                notice(
                    model.string(.driveOffRoute, [
                        "d": Geo.formatDistance(navigation.offRouteMetres, model.language)
                    ]),
                    color: palette.porphyry
                )
            }
        }
        .padding(.top, 6)
    }

    private var speedPill: some View {
        VStack(spacing: 0) {
            Text("\(Int(location.speedKmh.rounded()))")
                .font(.system(size: 20, weight: .bold, design: .rounded))
                .monospacedDigit()
            Text(model.string(.driveKmh))
                .font(.system(size: 10, weight: .medium))
                .foregroundStyle(palette.ash)
        }
        .frame(width: 58, height: 48)
        .background(.ultraThinMaterial, in: RoundedRectangle(cornerRadius: 12, style: .continuous))
    }

    private func notice(_ text: String, color: Color) -> some View {
        Text(text)
            .font(.footnote.weight(.medium))
            .foregroundStyle(color)
            .padding(.horizontal, 12)
            .padding(.vertical, 7)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(.ultraThinMaterial, in: RoundedRectangle(cornerRadius: 10, style: .continuous))
            .padding(.horizontal, 14)
    }

    // ── Bottom ────────────────────────────────────────────────────────

    private var bottomStack: some View {
        VStack(spacing: 12) {
            storyCard
            controls
        }
        .padding(.horizontal, 14)
        .padding(.bottom, 10)
    }

    private var storyCard: some View {
        VStack(alignment: .leading, spacing: 10) {
            if let item = speech.current {
                HStack(alignment: .top, spacing: 12) {
                    if let currentImage {
                        AsyncImage(url: currentImage) { image in
                            image.resizable().scaledToFill()
                        } placeholder: {
                            Rectangle().fill(palette.seam)
                        }
                        .frame(width: 62, height: 62)
                        .clipShape(RoundedRectangle(cornerRadius: 10, style: .continuous))
                    }

                    VStack(alignment: .leading, spacing: 4) {
                        HStack(spacing: 6) {
                            Circle()
                                .fill(palette.porphyry)
                                .frame(width: 7, height: 7)
                            Text(item.title)
                                .font(.system(size: 15, weight: .semibold, design: .rounded))
                                .foregroundStyle(palette.quartz)
                                .lineLimit(1)
                        }
                        Text(item.body)
                            .font(.footnote)
                            .foregroundStyle(palette.ash)
                            .lineLimit(4)
                    }
                    Spacer(minLength: 0)
                }
            } else if let next = tour.nextHighlight {
                HStack(spacing: 10) {
                    VStack(alignment: .leading, spacing: 3) {
                        Text(model.string(.driveNextUp))
                            .font(.system(size: 11, weight: .semibold))
                            .tracking(1)
                            .foregroundStyle(palette.ash)
                        Text(next.name[model.language])
                            .font(.system(size: 16, weight: .semibold, design: .rounded))
                            .foregroundStyle(palette.quartz)
                        if let distance = tour.distanceToNext {
                            Text(Geo.formatDistance(distance, model.language))
                                .font(.caption)
                                .foregroundStyle(palette.ash)
                        }
                    }
                    Spacer(minLength: 0)
                    // The share sheet, not Apple Maps.
                    //
                    // Opening Maps here would put the destination in the
                    // wrong car: you want it in the Tesla's own navigation,
                    // and the way to get it there is the iOS share row,
                    // where the Tesla app sits alongside Berichten.
                    //
                    // What gets shared is a real map link rather than bare
                    // coordinates, which is deliberate — Tesla owners have
                    // been running into the app refusing loose lat/lon for
                    // years, while an ordinary place link is picked up fine.
                    ShareLink(
                        item: Self.mapLink(for: next),
                        subject: Text(next.name[model.language]),
                        message: Text(next.name[model.language])
                    ) {
                        Label(model.string(.shareShort), systemImage: "arrow.up.forward")
                            .font(.caption.weight(.semibold))
                    }
                    .buttonStyle(.bordered)
                    .tint(palette.sea)
                }
            } else {
                VStack(alignment: .leading, spacing: 3) {
                    Text(model.string(.driveAllTold))
                        .font(.system(size: 16, weight: .semibold, design: .rounded))
                        .foregroundStyle(palette.quartz)
                    Text(model.string(.driveAllToldSub))
                        .font(.caption)
                        .foregroundStyle(palette.ash)
                }
            }
        }
        .padding(14)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(.ultraThinMaterial, in: RoundedRectangle(cornerRadius: 16, style: .continuous))
    }

    private var controls: some View {
        HStack(spacing: 10) {
            controlButton(model.string(.driveRepeat), "arrow.counterclockwise") {
                speech.repeatLast()
            }
            controlButton(model.string(.driveSkip), "forward.end.fill") {
                model.skip()
            }
            controlButton(model.string(.driveFact), "lightbulb.fill") {
                tour.speakRandomFact()
            }
        }
    }

    private func controlButton(_ title: String, _ symbol: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            VStack(spacing: 5) {
                Image(systemName: symbol).font(.system(size: 19, weight: .semibold))
                Text(title).font(.system(size: 12, weight: .medium))
            }
            // Deliberately large: these are pressed at arm's length, in a
            // moving car, without looking.
            .frame(maxWidth: .infinity, minHeight: 62)
            .background(.ultraThinMaterial, in: RoundedRectangle(cornerRadius: 14, style: .continuous))
            .foregroundStyle(palette.quartz)
        }
        .buttonStyle(.plain)
    }

    /// A place as a link the car's navigation will accept.
    ///
    /// The coordinates are formatted with a fixed six decimals and the
    /// POSIX locale, because a Dutch phone would otherwise write
    /// `40,123456` and hand the car a broken query string.
    static func mapLink(for highlight: Highlight) -> URL {
        let coordinates = String(
            format: "%.6f,%.6f",
            locale: Locale(identifier: "en_US_POSIX"),
            highlight.lat, highlight.lon
        )
        return URL(string: "https://www.google.com/maps/search/?api=1&query=\(coordinates)")
            ?? URL(string: "https://www.google.com/maps")!
    }

    private func loadImage() async {
        currentImage = nil
        guard settings.onlineExtras,
              let highlight = tour.speakingAbout,
              let title = highlight.wikipedia?[model.language]
        else { return }
        currentImage = await model.enrichment.image(title: title, language: model.language)
    }
}

/// The manoeuvre you are approaching.
///
/// Read at a glance rather than heard once in passing, so it gets an arrow
/// you recognise before you have read anything and a distance that counts
/// down.
private struct ManeuverBanner: View {
    @EnvironmentObject private var model: AppModel
    @Environment(\.palette) private var palette

    let step: ManeuverStep
    let distance: Double?

    var body: some View {
        HStack(spacing: 10) {
            Image(systemName: step.turn.symbol)
                .font(.system(size: 24, weight: .bold))
                .foregroundStyle(palette.sea)
                .frame(width: 34)

            VStack(alignment: .leading, spacing: 1) {
                if let distance {
                    Text(Geo.formatDistance(distance, model.language))
                        .font(.system(size: 18, weight: .bold, design: .rounded))
                        .monospacedDigit()
                        .foregroundStyle(palette.quartz)
                }
                Text(step.bannerText(model.language))
                    .font(.system(size: 13, weight: .medium))
                    .foregroundStyle(palette.ash)
                    .lineLimit(2)
            }
            Spacer(minLength: 0)
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 8)
        .background(.ultraThinMaterial, in: RoundedRectangle(cornerRadius: 12, style: .continuous))
    }
}
