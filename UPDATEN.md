# Een nieuwe versie installeren

Kort antwoord: **je hoeft het project niet opnieuw op te zetten.** Je vervangt
alleen de broncode en drukt op ▶.

---

## De procedure

1. Sluit Xcode niet af; dat hoeft niet.

2. Pak het nieuwe archief ergens **buiten** je projectmap uit — op je bureaublad
   bijvoorbeeld.

3. Vervang in je bestaande projectmap alleen de map **`Sardegna`** door die uit
   het nieuwe archief.

4. **Laat `Sardegna.xcodeproj` staan.** Daar zitten je team, je bundle
   identifier en je capabilities in. Overschrijf je dat bestand, dan ben je die
   kwijt en begint het gedoe met signeren opnieuw.

5. Terug in Xcode: het project ziet de nieuwe bestanden meteen. Druk op ▶.

Dat werkt omdat het project een *gesynchroniseerde map* gebruikt in plaats van
een handmatige bestandenlijst. Nieuwe bestanden komen er vanzelf bij, verwijderde
verdwijnen vanzelf, en er valt niets aan het project te verslepen of toe te
voegen. Precies waarom dat formaat gekozen is.

---

## Wat je niet meer hoeft te doen

**De schakelaar voor delen omzetten.** `Features.cloudSharing` was een regel die
je na elke update opnieuw op `true` moest zetten, en die je zonder foutmelding
zou vergeten. Dat is weg: de app leest nu bij het starten uit zijn eigen
handtekening of hij een iCloud-container heeft. Staat de capability in Xcode,
dan is delen aan. Haal je hem weg, dan is delen uit. Niets te onthouden.

**Je entitlements terugzetten.** `Sardegna.entitlements` zit in de map die je
vervangt, dus de iCloud-sleutels die Xcode daar bij het toevoegen van de
capability in schreef, worden overschreven door een leeg bestand.

Dat is één handeling om te herstellen, en Xcode doet hem voor je: ga naar
**Signing & Capabilities**. Staat iCloud er niet meer, klik dan op
**+ Capability → iCloud** en vink **CloudKit** aan. Xcode schrijft de sleutels
terug en delen werkt weer — zonder dat je verder iets hoeft aan te passen.

Wil je dat helemaal voorkomen: bewaar vóór het vervangen een kopie van
`Sardegna/Sardegna.entitlements` en zet die er daarna weer overheen.

---

## Als je iets vreemds ziet na een update

Verwijder de app van je telefoon en kies **Product → Clean Build Folder**
(⇧⌘K). Een geïnstalleerde build houdt zijn oude entitlements vast, en dat is de
oorzaak van vrijwel elke melding die "maar het klopt toch allemaal" voelt.

Je routes, instellingen en geschreven verhalen overleven dat gewoon — die staan
in de app-opslag, niet in de handtekening. Alleen bij het verwijderen van de app
zelf gaan ze mee; wil je ze houden, deel je eigen routes dan eerst naar de
bibliotheek.
