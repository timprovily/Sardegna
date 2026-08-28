# Routepunten en bibliotheek — inbouwen

Twaalf Swift-bestanden. Sleep de mappen in het Xcode-project (Copy items if
needed aan, target Sardegna aan). Ze hangen alleen aan Foundation, CoreLocation,
MapKit, SwiftUI en Combine.

```
Core/        GeoMath.swift, PolylineIndex.swift, RouteOverlap.swift
Model/       RouteHighlight.swift, RouteCustomization.swift,
             RouteLocality.swift, RouteGrouping.swift
Routing/     HighlightTuning.swift, LegRouter.swift, HighlightClassifier.swift,
             DetourPlanner.swift, RoutePlanner.swift, HighlightScheduler.swift
Discovery/   CorridorDiscovery.swift
UI/          RoutePointsView.swift, ReplaceHighlightView.swift,
             GroupedRouteList.swift
Support/     Taal.swift, Adapters.swift
```

## 1. Aansluiten (het enige handwerk)

Open `Support/Adapters.swift`, vervang `ScenicRoute`, `SharedRoute` en
`Highlight` door je eigen typenamen, en zet `#if false` om naar `#if true`.

Zet daarnaast in de app-start de taalkoppeling:

```swift
AppLanguage.provider = { settings.language == .dutch ? "nl" : "en" }
```

## 2. Het bewerkscherm openen

```swift
NavigationLink {
    RoutePointsView(planner: route.makePlanner())
} label: {
    Label("Routepunten", systemImage: "list.bullet")
}
```

De planner bouwt zichzelf op bij `.task`. Bewaren gebeurt automatisch in
`Application Support/Sardegna/route-customizations.json`.

## 3. De bibliotheek vervangen

```swift
GroupedRouteList(routes: routes,
                 userLocation: locationManager.lastLocation?.coordinate,
                 scope: "library") { route in
    NavigationLink(value: route) {
        RouteListRow(title: route.displayTitle,
                     subtitle: route.displaySubtitle,
                     distance: route.routeDistance,
                     isCustomized: CustomizationStore.shared
                         .hasCustomizations(for: route.groupingID))
    }
}
```

Voor de gedeelde bibliotheek hetzelfde, met `scope: "shared"`. Twee scopes
betekent twee losse inklapstanden, wat je wilt: dat je Italië in je eigen lijst
dichtklapt, hoeft niets te zeggen over de gedeelde lijst.

## 4. Aankondigen tijdens het rijden

Vervang de radius-controle in de rijweergave door:

```swift
if let announcement = scheduler.update(location: location) {
    speak(announcement.lead)
    if let story = announcement.highlight.story(AppLanguage.current) {
        speak(story)
    }
}
```

`scheduler.setRoute(polyline:highlights:)` na elke herberekening.

## 5. CloudKit

Twee velden bij `SharedRoute`: `countryCode` (String) en `region` (String).
Vullen bij het delen, zodat de ontvanger niets hoeft te geocoderen en het
groeperen ook offline werkt.

In de console: `countryCode` QUERYABLE als je later per land wilt filteren aan
de serverkant. Voor alleen groeperen in de app is dat niet nodig.

## Wat er verandert aan gedrag

| Situatie | Voorheen | Nu |
|---|---|---|
| Punt op 80 m van de weg | Route buigt eromheen | Rol `driveBy`, route ongemoeid, wordt verteld met "rechts van je" |
| Punt aan een doodlopende weg | Heen en over dezelfde weg terug | Lus zoeken; lukt dat niet en is de steek < 2 km, dan aanbieden met "heen en terug, 2 × 1,4 km"; anders overslaan met reden |
| Punt 6 km van de route | Route maakt een grote uitstap | Omweg beoordeeld tegen budget (max 8 min of 20% van het traject), anders overgeslagen met een banner |
| Links/rechts in het verhaal | Woordenlijst omdraaien bij omgekeerde route | Uit de geometrie: kruisproduct van rijrichting en vector naar het punt. Draait vanzelf mee |
| Aankondiging | Straal rond het punt | Positie langs de route, 25 seconden rijden vooruit |

De woordenlijst voor links/rechts bij het omdraaien van routes kan weg zodra
alle verhalen de zijde uit `Side` halen in plaats van uit de zin. Zolang oude
verhalen "links" in de tekst hebben staan, kunnen beide naast elkaar bestaan.

## Afstellen

Alle drempels staan in `Routing/HighlightTuning.swift`. De twee die je in de
praktijk waarschijnlijk wilt bijstellen:

- `visible` (300 m) — hoe ver iets mag liggen om nog "onderweg" te heten.
- `spurOverlapThreshold` (0,60) — hoeveel gedeeld wegdek een steek is. Lager
  betekent strenger, en dus meer lussen of overgeslagen punten.

## Wat er nog open staat

- De lus-zoeker doet tot zes MapKit-aanvragen per lastig punt. Bij een route
  met veel omwegen loopt dat op; `LegRouter` cachet en knijpt af, maar een
  route met tien probleempunten kan een halve minuut duren. Een voortgangsbalk
  in `RoutePointsView` zou daar niet misstaan.
- `CountryBounds` is een grove terugval voor als CLGeocoder niets teruggeeft.
  Buiten Europa klopt hij niet; vul aan wanneer nodig.
- Overpass heeft geen harde garanties op beschikbaarheid. Bij een storing komt
  er een lege lijst terug en blijft de route werken op wat er al in stond.
