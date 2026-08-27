# Sardegna — SwiftUI-app

De gesproken rijgids uit de webversie, nu als echte iOS-app: Apple Kaarten
voor de route en de afslagen, Apple's eigen stemmen voor de verhalen, en een
gedeelde routebibliotheek via iCloud.

---

## Wat er beter is dan de webversie

Dit zijn geen extraatjes maar precies de dingen waar de README van de
webversie een heel hoofdstuk aan wijdde omdat ze niet konden.

**De verbeterde en Premium stemmen werken.** Safari geeft websites alleen
Apple's compacte stemmen; de Xander of Claire die je in Instellingen →
Toegankelijkheid downloadt, blijft daar voor een webpagina onzichtbaar. Een
native app krijgt ze wel. De Google-omweg met een API-sleutel, vooraf
gegenereerde audio en zeven megabyte in IndexedDB is daarmee overbodig — die
zit er dan ook niet meer in.

**Muziek gaat zachter in plaats van op pauze.** De audiosessie staat als
`spokenAudio` met `duckOthers`, dezelfde afspraak die Apple Kaarten gebruikt.
Spotify, Apple Music, een podcast of de radio zakken onder de gids door en
komen er daarna weer bovenuit. Omdat iOS dit zelf regelt, hoeft de app geen
Spotify-koppeling en geen eigen radiospeler meer te hebben — die twee
hoofdstukken uit de webversie vervallen dus, inclusief het Premium-account,
de Client ID en het gedoe met CORS op zenderstreams.

**Het scherm mag uit.** De gids praat door met de telefoon in je zak, via
achtergrondaudio en achtergrondlocatie. Geen houder meer nodig, geen wakeLock
die op het ene toestel wel en op het andere niet werkt. Onder Instellingen →
Geluid kun je kiezen of het scherm aan blijft; dat is nu puur voor de kaart.
De zelfgebouwde schermdimmer is weg — die bestond alleen omdat een webpagina
de helderheid van je telefoon niet mag aanraken.

**De spraakwachtrij liegt niet meer.** Alle omwegen rond
`speechSynthesis.cancel()` — de eigen bezig-vlag, de `resume()` erachteraan,
de watchdog per fragment, het opknippen in stukken van tweehonderd tekens —
zijn verdwenen. `AVSpeechSynthesizer` doet gewoon wat je vraagt, dus een lang
verhaal gaat er in één keer doorheen en de zinsmelodie loopt over de punten
heen zoals het hoort.

**Man of vrouw, compact of premium: geen giswerk meer.** De Web Speech API
gaf geen geslacht en geen kwaliteit door, dus de webversie leidde het af uit
de naam. AVFoundation levert allebei als echt veld.

---

## Wat anders werkt

**De routering komt van Apple in plaats van OSRM.** Twee gevolgen die je kunt
merken:

- Apple routeert tussen twee punten, niet langs een lijst tussenpunten. Een
  route met twaalf waypoints wordt dus twaalf losse aanvragen achter elkaar.
  Dat gaat prima en heeft een voordeel: mislukt er één stuk, dan blijft de
  rest van de route intact en wordt dat ene stuk met een rechte lijn
  overbrugd.
- Apple schrijft de afslaginstructie zelf, in de taal van je *telefoon*. Deze
  app heeft een eigen taalinstelling, dus als die twee gelijk zijn hoor je
  Apple's zin (mét straatnaam); staan ze anders, dan valt de app terug op zijn
  eigen formulering ("sla linksaf"), zonder straatnaam maar wel in de taal die
  jij hebt gekozen.

De richting van een afslag wordt niet uit die zin gelezen maar uit de
weggeometrie gerekend: de koers over de tachtig meter vóór het punt tegen de
koers over de tachtig meter erna. Dat is taalonafhankelijk, en het is meteen
het filter dat het geratel wegneemt — bocht kleiner dan achttien graden is
geen instructie en verdwijnt.

De berekende route wordt op de telefoon bewaard, per route én per vervoerswijze,
dus de tweede keer werkt hij zonder bereik. Precies dezelfde belofte als eerst.

**3D-rijweergave.** Zodra je een rit start kantelt de kaart naar een
perspectiefbeeld: de kaart draait mee met je rijrichting, het terrein en de
gebouwen staan overeind (`elevation: .realistic`) en de file-kleuring staat
aan. Twee dingen schalen mee met je snelheid, omdat het niet om een afstand
gaat maar om hoeveel *tijd* je vooruit moet kunnen kijken: hoe ver de camera
boven de weg hangt, en hoe ver het middelpunt vooruit is geschoven — dat
laatste zet je in het onderste derde deel van het scherm, zodat het grootste
deel van het glas laat zien waar je heen gaat.

De kaart heeft eigen ruimte en ligt niet onder de kaartjes door. Dat was
eerst wel zo en dat was fout: de camera richt op het midden van de *kaart*,
dus met het verhaalkaartje over de onderste derde heen schoof je eigen positie
er precies achter — het ene stipje dat je wél moet zien. De bovenbalk zweeft
nog wel over de kaart, want die hangt boven de verte waar niets gebeurt.

Rechtsonder staan twee knoppen van 58 punten. De ene wisselt tussen schuin en plat (plat
blijft wel meedraaien met je rijrichting — noorden-boven betekent tijdens het
rijden dat je de halve tijd ondersteboven leest). De andere verschijnt pas
zodra je de kaart zelf hebt versleept, en brengt hem terug naar je positie;
tot je daarop tikt blijft de kaart staan waar jij hem hebt gezet. De keuze
tussen schuin en plat wordt onthouden.

Al vertelde en overgeslagen plekken verdwijnen van de rijkaart in plaats van
grijs te worden — op een gekantelde kaart stapelen ze zich op de horizon op,
precies in het stuk scherm dat het minst uitmaakt.

De routepagina houdt de vlakke kaart met noorden boven: plannen en rijden
vragen het tegenovergestelde, dus het zijn twee losse views
(`RouteMap` en `DriveMap`) in plaats van één met een schakelaar.

**Een punt naar je auto sturen.** Achter de eerstvolgende plek op het
rijscherm staat een **Stuur**-knop, en bij elke plek in de routelijst een
↗-knopje. Die openen de deelknop van iOS, met daarin de Tesla-app naast
Berichten en de rest — níét Apple Kaarten op je telefoon, want dan zet je de
bestemming in de verkeerde auto.

Twee dingen om te weten:

- **Staat Tesla niet in de rij?** Scrol de apps helemaal naar rechts, tik op
  **Meer**, en zet Tesla aan. Dat hoeft één keer.
- De gedeelde link is bewust een echte kaartlink en geen kale coördinaten.
  Tesla-eigenaren lopen er al jaren tegenaan dat de app losse lat/lon weigert,
  terwijl een gewone kaartlink prima wordt herkend. De coördinaten worden met
  de POSIX-locale opgemaakt, anders schrijft een Nederlandse telefoon
  `40,123456` en krijgt de auto een kapotte query.

**Zelf een route maken.** Op het beginscherm staat **Route maken**. Bovenaan
vul je de naam in, dan kies je hoe je gaat — **auto, motor, fiets of
wandelen** — en dan tik je een startpunt en een eindpunt op de kaart. Verdere
tikken worden tussenstops, in de volgorde waarin je ze zet.

**Snelste of bochtig, in drie standen.** Bij auto en motor kies je tussen
snelste en bochtig, en bij bochtig hoe bochtig: licht, middel of veel. Bij
fiets en wandelen staat die keuze er niet: je bent daar al van de grote weg
af, en een pad kies je om waar het heen gaat, niet om hoe het buigt.

| Stand | Wat er gebeurt | Extra rijtijd |
|---|---|---|
| **Snelste** | Wat Apple Kaarten zelf zou kiezen. | — |
| **Bochtig · licht** | Mijdt snelweg en tol, pakt de aardigste van de alternatieven. | tot 1,25× |
| **Bochtig · middel** | Probeert vijf omwegen door het achterland. | tot 1,6× |
| **Bochtig · veel** | Negen omwegen; voor als de weg het doel is. | tot 2,4× |

MapKit heeft geen "bochtige route"-knop — geen enkele routeerder heeft die,
want een routegraaf weet hoe lang een weg duurt, niet hoe hij rijdt. Wat Apple
wél geeft zijn *alternatieven* tussen twee punten, en sinds iOS 18 een manier
om snelweg en tol te mijden. Daar bovenop meet de app elke kandidaat op
**bochtigheid**: graden richtingverandering per kilometer, bemonsterd op vaste
afstand zodat een fijn getekende haarspeldbocht niet zwaarder telt dan een
grof getekende. Een snelweg zit rond de twintig, de SS125 door de Supramonte
op enkele honderden — breed genoeg om er betrouwbaar op te kiezen.

De omwegen zijn het interessante deel. De app duwt een tussenpunt zijwaarts
van de directe lijn — tien tot vijfenveertig procent van de afstand, links en
rechts om beurten — en routeert daardoorheen. De meeste komen als onzin terug
of mislukken; dat geeft niet, het zijn kandidaten en de score gooit weg wat
zijn extra tijd niet waard is. Hoger zetten koopt je meer omwegen, meer
tolerantie voor extra tijd, en een zwaarder gewicht op bochten.

De gekozen stand wordt bij de route bewaard. Dat is nodig: de route wordt
opnieuw berekend zodra je hem gaat rijden, en zonder die notitie zou MapKit je
bochtige route tussen twee waypoints alsnog over de snelweg leiden.

**De motor is een eigen vervoerswijze, geen snelle auto.** Je hoort de gids
door een helm, je kunt niet even op een scherm kijken en je hebt handschoenen
aan. Dus komt elke aankondiging eerder (400 en 60 meter in plaats van 300 en
40), zit er negen seconden tussen twee instructies in plaats van zeven, en
beginnen de verhalen dichterbij: een motorrijder kijkt naar het wegdek, niet
uit het raam naar een heuvel negenhonderd meter verderop.

**Fietsen gaat over fietspaden.** `MKDirectionsTransportType.cycling` bestaat
sinds iOS 14; een eerdere versie van deze app routeerde fietsers als
voetgangers, en dat was gewoon een fout van mij. Wandelen blijft wandelen, met
één uitzondering: Apple weigert wandelroutes boven ongeveer vijftig kilometer,
en dan valt de app terug op de fietsroute in plaats van op een foutmelding.

**Fietsknooppunten.** Bij de fiets staat er een schakelaar **Toon
fietsknooppunten**. Aanzetten laadt de genummerde knooppunten voor het gebied
dat je in beeld hebt; tik er een aan om hem als punt op je route te zetten.

Dat leek me de moeite waard omdat het is hoe mensen in Nederland en België
werkelijk plannen — niemand zegt "ik fiets naar Hilversum via de N417", ze
zeggen "21, 34, 56, 78". Genummerde bordjes aantikken past daar veel beter bij
dan anonieme punten prikken.

Twee dingen om eerlijk over te zijn. De app vindt de *knooppunten*; hij volgt
niet de *bewegwijzerde verbinding ertussen*. Apple routeert van knooppunt naar
knooppunt op eigen houtje, en met echte fietsrouting is dat meestal hetzelfde
fietspad waar de bordjes naar wijzen — de knooppunten liggen per definitie op
dat netwerk — maar het is geen belofte. En het netwerk bestaat alleen in de
Lage Landen en delen van Duitsland en Frankrijk; elders meldt hij netjes dat
hij niets vond.

De gegevens komen uit OpenStreetMap via Overpass, een gratis dienst die door
vrijwilligers draait. Daarom vraagt de app alleen als jij de schakelaar
omzet, alleen voor wat op het scherm staat, en onthoudt hij wat hij kreeg. Zoom
je te ver uit, dan zegt hij dat in plaats van een halve provincie op te vragen.

**Apple Intelligence schrijft de verhalen.** Bij een geïmporteerde of
zelfgemaakte route stond er eerst een Wikipedia-samenvatting van drie zinnen,
afgekapt. Met Apple Intelligence wordt dat één doorlopend verhaal, geschreven
op de telefoon zelf: geen sleutel, geen kosten, werkt zonder bereik — wat
uitgerekend telt op de wegen waar deze app voor is.

Het model krijgt bewust alleen herschrijfwerk. Vraag het on-device model wat
er in 238 v.Chr. in Tharros gebeurde en het verzint iets plausibels; geef het
het Wikipedia-artikel en vraag om er iets luisterbaars van te maken, en het is
er goed in.

Nodig: een **iPhone 15 Pro of nieuwer** met **iOS 26.1 of hoger** (dat is de
versie waarin Apple Intelligence Nederlands ging spreken), en Apple
Intelligence aan in Instellingen. Kan je toestel het niet, dan valt de app
terug op de samenvatting zoals eerst en zegt de routepagina waarom.

**De dubbele Wikipedia is weg.** Dat was een fout van mij. Bij de
meegeleverde routes is het verhaal met de hand geschreven, dus de
Wikipedia-alinea erna voegt echt iets toe. Bij een geïmporteerde route *was*
het verhaal de Wikipedia-samenvatting — en dan las de gids diezelfde alinea
een minuut later nog eens voor. Elk verhaal draagt nu zijn herkomst met zich
mee, en de aanvulling wordt overgeslagen als hij uit dezelfde bron komt.

**Routes hernoemen.** Op de routepagina van je eigen, geïmporteerde en
opgeslagen gedeelde routes staat een potloodje bij de omschrijving.
Meegeleverde routes niet: die worden bij een app-update in hun geheel
vervangen, dus een nieuwe naam zou zonder waarschuwing verdwijnen.

**Weetjes per streek.** Zit een route buiten Sardinië, dan staat op de
routepagina **Weetjes over deze streek** met een knop **Ophalen**. Met een
Anthropic-sleutel schrijft Claude er twintig, met het Wikipedia-artikel als
bronmateriaal; zonder sleutel bouwt de app ze uit datzelfde artikel. Weet hij
niets over een streek, dan zwijgt de gids erover — dat is beter dan een weetje
over Sardijnse kaas terwijl je langs de Friese meren fietst.

**De regio van een geïmporteerde route** wordt bepaald met `CLGeocoder` in
plaats van Nominatim. Zit al op de telefoon, geen sleutel, geen vreemde
rate limit, en de namen komen terug in de taal van de app.

**Weer** komt nog steeds van Open-Meteo en niet van WeatherKit. WeatherKit is
beter, maar vereist een betaald account met de juiste capability aangezet; zo
draait de app voor iedereen die hem opent.

---

## Wat je nodig hebt

- Een Mac met **Xcode 16 of nieuwer** (het projectbestand gebruikt de nieuwe
  gesynchroniseerde mappen; oudere Xcode-versies openen het niet).
- Een iPhone met **iOS 17 of nieuwer**.
- Een **Apple ID**. Een gratis account is genoeg om de app te bouwen en te
  gebruiken; zie hieronder wat je daarmee wel en niet krijgt.

### Gratis account of betaald Developer Program

De app is zo ingericht dat hij **out of the box bouwt met een gratis Apple
ID**. Dat is bewust: alles behalve het delen van routes werkt daarmee.

| | Gratis Apple ID | Developer Program (€99/jaar) |
|---|---|---|
| De acht routes, verhalen, weetjes | ✅ | ✅ |
| Apple Kaarten + gesproken afslagen | ✅ | ✅ |
| Verbeterde/Premium stemmen | ✅ | ✅ |
| Achtergrondaudio, scherm mag uit | ✅ | ✅ |
| GPX-import, weer, gouden uur | ✅ | ✅ |
| Uitgebreide verhalen (eigen sleutel) | ✅ | ✅ |
| **Gedeelde routebibliotheek (iCloud)** | ❌ | ✅ |
| App blijft op je telefoon | 7 dagen | 1 jaar |
| Aantal apps tegelijk | 3 | onbeperkt |

Waarom delen niet kan op een gratis account: dat loopt via CloudKit, en Apple
staat de iCloud-capability alleen toe binnen het betaalde programma. Xcode
weigert dan al een provisioning profile te maken — dat is de foutmelding
*"Personal development teams do not support the iCloud capability"*. Er is
niets in de CloudKit-console dat dit omzeilt; de beslissing valt voordat
CloudKit überhaupt in beeld komt.

Achtergrondaudio en achtergrondlocatie zijn géén entitlements maar
`UIBackgroundModes` in `Info.plist`, en die werken op een gratis account
prima. De gids praat dus hoe dan ook door met het scherm uit.

**Die zeven dagen.** Een app die met een gratis account is gesigneerd stopt
na een week met starten. Je lost dat op door hem opnieuw te bouwen: iPhone
aan de Mac, ▶ in Xcode, klaar in een minuut. Je routes, instellingen en
uitgebreide verhalen blijven staan — die zitten in de app-opslag en niet in
de handtekening. Ga je twee weken naar Sardinië, bouw hem dan vlak voor
vertrek opnieuw, of neem het Developer Program.

---

## Bouwen — stap voor stap

1. Pak het archief uit en open `Sardegna.xcodeproj` in Xcode.

2. Klik links op het project **Sardegna** → tabblad **Signing & Capabilities**.

3. Zet **Team** op jouw Apple Developer-team.

4. Zet **Bundle Identifier** op iets van jezelf, bijvoorbeeld
   `nl.jouwnaam.sardegna`. De iCloud-container in het entitlements-bestand
   staat op `iCloud.$(PRODUCT_BUNDLE_IDENTIFIER)`, dus die verandert
   automatisch mee.

5. Voeg **geen** capabilities toe. Het entitlements-bestand is met opzet
   leeg, en de achtergrondmodi zitten al in `Info.plist`. Voeg je hier
   iCloud toe met een gratis account, dan is dat precies de foutmelding uit
   de vorige paragraaf.

6. Sluit je iPhone aan, kies hem bovenin als doel, en druk op ▶.

7. De eerste keer moet je op de telefoon nog **Instellingen → Algemeen →
   VPN en apparaatbeheer** openen en jezelf als ontwikkelaar vertrouwen.

### Opent het project niet?

Dan is Xcode ouder dan 16. Maak in dat geval een nieuw iOS-app-project aan met
de naam **Sardegna** en de interface **SwiftUI**, verwijder het gegenereerde
`ContentView.swift` en `SardegnaApp.swift`, en sleep de map `Sardegna` uit dit
archief in de projectnavigator (met **Create groups** aangevinkt). Zet daarna
in **Build Settings** de `Info.plist`-verwijzing en de entitlements naar de
bestanden uit die map, en volg stap 3 tot en met 7 hierboven.

---

## Gedeelde routes aanzetten (alleen met Developer Program)

Overgeslagen als je op een gratis account bouwt — de app werkt dan gewoon,
alleen de bibliotheek zegt waarom hij leeg is.

De routebibliotheek gebruikt de **publieke** CloudKit-database. Dat is het
deel van iCloud dat zich als een gedeelde bibliotheek gedraagt: wat jij
publiceert kan iedereen met de app lezen, maar de record blijft van jou — dus
jij kunt hem terugtrekken en niemand anders kan hem stilletjes herschrijven.

Er gaat niets over jou de lucht in. Een gepubliceerde route bevat de lijn, de
plekken en de verhalen, plus de naam die je er zelf bij zet. Je locatie, je
andere routes en je instellingen blijven op de telefoon.

**Drie stappen, in deze volgorde:**

1. Word lid van het Apple Developer Program op `developer.apple.com/programs`.
   Reken op een dag of twee wachttijd; Apple verifieert je identiteit.

2. In Xcode: **Signing & Capabilities** → **+ Capability** → **iCloud**, en
   vink **CloudKit** aan. Xcode maakt de container
   `iCloud.<jouw bundle id>` aan en schrijft de sleutels terug in
   `Sardegna.entitlements`.

3. Open `Sardegna/Model/Features.swift` en zet één regel om:

   ```swift
   static let cloudSharing = true
   ```

De volgorde is niet vrijblijvend. Zet je stap 3 zonder stap 2, dan vraagt de
app CloudKit om een container waar hij geen recht op heeft, en `CKContainer`
beantwoordt dat met een exception in plaats van een foutmelding — een crash
bij de eerste tik, geen nette melding.

### Daarna: de indexen in de CloudKit-console

1. Start de app, open een route en tik op **Deel met alle gebruikers**. Die
   eerste publicatie maakt het recordtype `SharedRoute` aan in de
   ontwikkelomgeving.

2. Ga naar `icloud.developer.apple.com/dashboard` → jouw container →
   **Schema** → **Indexes** → `SharedRoute`, en voeg toe:
   - `recordName` — **QUERYABLE** (verplicht)
   - `createdTimestamp` — **SORTABLE** (optioneel)

   Het schema maakt CloudKit vanzelf aan bij de eerste publicatie; de indexen
   niet — die kosten opslag, dus Apple laat de keuze aan jou.

   Alleen de eerste is echt nodig. Zonder een QUERYABLE `recordName` weigert
   CloudKit de vraag "geef me alles van dit type" en blijft de bibliotheek
   leeg. De tweede is comfort: de app vraagt eerst om een gesorteerde lijst,
   en als CloudKit dat weigert haalt hij dezelfde routes ongesorteerd op en
   zet ze zelf op datum. Tweehonderd regels sorteren op de telefoon is gratis,
   dus je merkt er niets van — de index scheelt alleen werk als de
   bibliotheek ooit voorbij de tweehonderd routes groeit.

3. Doe hetzelfde voor `RouteReport` (het recordtype achter de meldknop) zodra
   dat is aangemaakt: `recordName` op **QUERYABLE** volstaat.

4. En voor `Publisher` — het recordtype achter het aanmelden, zie hieronder:
   - `recordName` — **QUERYABLE**
   - `blocked` — **QUERYABLE**

   Die tweede is de enige die er echt toe doet. Zonder een QUERYABLE
   `blocked` kan de app niet opvragen wie geblokkeerd is, en heeft een
   blokkade dus geen effect op de telefoons van anderen.

5. Wil je dat andere mensen dit ook zien, dan moet je in het dashboard bij
   **Deploy Schema Changes** het schema van Development naar **Production**
   duwen. Zolang je zelf test met een debug-build praat de app tegen
   Development.

---

### Aanmelden, en wie er allemaal zijn

Voor je de gedeelde bibliotheek opent of een route deelt, vraagt de app om
een naam. Dat is de deur.

**Er was al een login — dat is nou juist het punt.** Er komt niets in de
publieke database zonder iCloud-account, en elk record draagt CloudKits eigen
`creatorUserRecordID`: een identificatie die vastligt per Apple ID per
container, die de app niet kan verzinnen en de gebruiker niet kan aanpassen.
"Inloggen met Apple" eroverheen zetten zou een tweede identiteit toevoegen
voor dezelfde persoon — met hetzelfde Apple ID eronder — en een blokkade dus
geen greintje moeilijker maken te omzeilen. Wat het wél zou toevoegen is een
account om te kunnen verwijderen, een doorstuur-e-mailadres om af te handelen
en een privacyverklaring om te schrijven.

Dus gebruikt de app de identiteit die er al is, en voegt de twee dingen toe
die echt ontbraken:

- **Een `Publisher`-record per gebruiker.** Dat ís je gebruikerslijst: naam,
  aantal gedeelde routes, datum van aanmelden. Te bekijken in het dashboard
  onder **Records** → `Publisher`, of in de app zelf (zie hieronder).
- **Een `blocked`-vlag.** Zet die op `1` en die maker verdwijnt uit de
  bibliotheek van *iedereen*, en komt zelf de deur niet meer door.

**De moderatieknop in de app.** Handiger dan het dashboard, want je hebt hem
in je zak:

1. Open **Instellingen** in de app. Onder *Delen* staat **Jouw account-ID** —
   een lange code. Houd hem ingedrukt en kopieer hem.
2. Plak hem in `Sardegna/Model/Features.swift`, bij
   `static let moderatorRecordName = ""`.
3. Bouw opnieuw. In Instellingen staat nu **Gebruikers**: iedereen die zich
   ooit heeft aangemeld, met achter elke naam een knop **Blokkeer**.

Die regel staat straks in elke kopie van de app, ook bij anderen — maar hij
matcht alleen bij jou, want het is CloudKits eigen account-ID en dat kun je
niet intypen of vervalsen. Laat je het veld leeg, dan verschijnt het scherm
bij niemand en doe je alles in de console. Dat kan net zo goed.

**Wat een blokkade wel en niet doet.** Wel: de routes van die persoon
verdwijnen uit ieders bibliotheek, en zijn eigen app laat hem niet meer
binnen. Niet: hem beletten naar CloudKit te schrijven. Een publieke database
kent die regel niet — daar zou een eigen server vóór moeten staan. Wil je de
inhoud écht weg hebben in plaats van verborgen, verwijder dan zijn
`SharedRoute`-records in de console. Dát is definitief.

**Melden en zelf blokkeren blijven bestaan.** Bij elke gedeelde route van
iemand anders staat een menuutje met **Meld deze route** en **Blokkeer deze
maker**. Melden zet een `RouteReport`-record in dezelfde database, dat je in
het dashboard bekijkt. Zelf blokkeren gebeurt op het toestel: die maker
verdwijnt uit *jouw* bibliotheek zonder dat het een oordeel wordt waar
iedereen mee moet leven. Twee lagen dus — het filter van de gebruiker, en
jouw oordeel als beheerder.

Dat is geen luxe. Apple eist voor apps met door gebruikers gemaakte inhoud
(richtlijn 1.2) dat melden én blokkeren mogelijk zijn en dat er
contactinformatie is. Zonder die twee komt de app de beoordeling niet door.

**Let op bij het uitdelen:** een TestFlight- of App Store-build praat tegen de
**Production**-omgeving van CloudKit, niet tegen Development. Zet je schema
over met **Deploy Schema Changes** vóór je uitdeelt, en houd er rekening mee
dat Production leeg begint — de routes die je in Development publiceerde staan
daar niet.

---

## Voor je wegrijdt

1. Koppel je telefoon met de auto via Bluetooth.
2. Open de app en tik linksboven op **Test**. Hoor je de zin door de speakers
   van de auto, dan staat alles goed.
3. iOS vraagt de eerste keer om locatietoestemming — kies **Bij gebruik van
   de app**. Zonder dat werkt geen enkele highlight.
4. Zet een betere stem: **Instellingen → Toegankelijkheid → Gesproken
   materiaal → Stemmen → Nederlands**, download er een met **Verbeterd** of
   **Premium** erachter, en kies hem daarna in de app onder Instellingen →
   Stem. Anders dan bij de webversie ziet de app hem meteen.

---

## Bestandenoverzicht

```
Sardegna.xcodeproj            projectbestand (Xcode 16-formaat)
Sardegna/
  SardegnaApp.swift             opstartpunt, environment, licht/donker
  AppModel.swift                bindt de services aan elkaar, stuurt de rit
  Info.plist                    achtergrondmodi, locatieteksten
  Sardegna.entitlements         iCloud/CloudKit
  Model/
    Route.swift                  routes, highlights, eetadressen, weetjes
    RouteStyle.swift             snelste/bochtig + de bochtigheidsmeter
    TravelMode.swift             auto/motor/fiets/wandelen en hun drempelwaarden
    Geo.swift                    afstanden, lijnen, koersen
    AppSettings.swift            instellingen + taal
    Strings.swift                alle NL/EN interfaceteksten
    Features.swift               de aan/uit-schakelaar voor het delen
  Services/
    SpeechService.swift          AVSpeechSynthesizer, wachtrij, stemmen
    AudioSession.swift           dimmen van andere audio, achtergrondgeluid
    LocationService.swift        locatie, ook op de achtergrond
    RoutePlanner.swift           MKDirections per traject, afslagen, cache
    NavigationEngine.swift       wanneer welke afslag klinkt, herberekenen
    TourEngine.swift             welk verhaal wanneer, weetjes, overslaan
    EnrichmentService.swift      Wikipedia-samenvattingen en foto's
    RegionFacts.swift            weetjes per streek
    StoryStore.swift             uitgebreide verhalen + sleutelhanger
    RouteStore.swift             meegeleverde en eigen routes, groeperen
    CloudRouteService.swift      publiceren en ophalen via CloudKit
    PublisherDirectory.swift     aanmelden, gebruikerslijst, blokkeren
    GPXImporter.swift            GPX inlezen
    HighlightFinder.swift        bezienswaardigheden zoeken langs een lijn
    RouteBuilder.swift           route zoeken en scoren op stijl
    IntelligenceService.swift    Apple Intelligence, op het toestel
    CycleNodeService.swift       fietsknooppunten uit OpenStreetMap
    WeatherService.swift         weer en gouden-uur vertrektijd
    SunTimes.swift               zonsopkomst/-ondergang voor het thema
    Reverse.swift                een route omgekeerd rijden
  Views/
    Palette.swift                kleuren, kaartjes, badges
    HomeView.swift               beginscherm met overzichtskaart
    OverviewMap.swift            alle routes op één kaart + routekaart
    RouteBuilderView.swift       route tekenen op de kaart
    DriveMap.swift               3D-rijkaart die met je meedraait
    RouteDetailView.swift        routepagina
    DriveView.swift              rijscherm
    SettingsView.swift           instellingen + stemkiezer
    SharedLibraryView.swift      gedeelde routes
    PublisherGate.swift          de aanmeld-deur vóór delen en bibliotheek
    ModerationView.swift         gebruikerslijst en blokkeerknop (beheerder)
  Resources/
    data/                        dezelfde acht routes en veertig weetjes
    chime.wav                    het toontje vóór een verhaal
  Assets.xcassets/               app-icoon en accentkleur
```

De acht routebestanden zijn onveranderd overgenomen uit de webversie, dus een
route die je daar met de hand hebt geschreven werkt hier zonder aanpassing.

---

## Een route meeleveren in plaats van importeren

Kopieer een bestand in `Sardegna/Resources/data/`, hernoem het naar
`route-<iets>.json`, en zet de bestandsnaam er ook bij in
`routes-manifest.json`. Bouwen en klaar.

---

## Wat er nog niet in zit

- **Spotify-bediening en internetradio.** Bewust weggelaten: het probleem dat
  ze oplosten — muziek die pauzeert bij elk verhaal — bestaat hier niet meer.
  Bedien je muziek gewoon vanuit het bedieningspaneel of het stuur.
- **CarPlay.** Kan wel, maar vraagt een aparte entitlement die je bij Apple
  moet aanvragen, en dat duurt.
- **Vertalen van geïmporteerde verhalen.** Een geïmporteerde of gedeelde route
  wordt in één taal opgebouwd en blijft dat, ook als je de app omschakelt.
  Machinaal vertalen zou het subtiel fout doen.
