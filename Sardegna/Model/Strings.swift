import Foundation

/// Interface text in both languages.
///
/// This deliberately does not use `Localizable.strings`. The app's language
/// is a setting inside the app, not the phone's — you may well want a Dutch
/// guide on an English phone, or the reverse for a passenger — and the
/// system mechanism resolves against the device language at load time,
/// which cannot be switched without relaunching.
enum StringKey: String {
    case headerEyebrow = "header.eyebrow"
    case footerNote = "footer.note"
    case audioTest = "audio.test"
    case navBack = "nav.back"

    case detailDistance = "detail.distance"
    case detailDuration = "detail.duration"
    case detailStories = "detail.stories"
    case detailCharacter = "detail.character"
    case detailBestTime = "detail.bestTime"
    case detailStart = "detail.start"
    case detailOpenMaps = "detail.openMaps"
    case detailTriggerAt = "detail.triggerAt"
    case detailNavToStart = "detail.navToStart"
    case detailNavToEnd = "detail.navToEnd"
    case detailNavToStartAlt = "detail.navToStartAlt"
    case detailNavToEndAlt = "detail.navToEndAlt"

    case driveKmh = "drive.kmh"
    case driveRepeat = "drive.repeat"
    case driveSkip = "drive.skip"
    case driveFact = "drive.fact"
    case driveNow = "drive.now"
    case driveNextUp = "drive.nextUp"
    case driveAllTold = "drive.allTold"
    case driveAllToldSub = "drive.allToldSub"
    case driveOffRoute = "drive.offRoute"
    case driveEndConfirm = "drive.endConfirm"
    case driveEnd = "drive.end"
    case driveKeepDriving = "drive.keepDriving"
    case driveRouting = "drive.routing"
    case driveSkeleton = "drive.skeleton"
    case driveThreeD = "drive.threeD"
    case driveTwoD = "drive.twoD"
    case driveRecenter = "drive.recenter"

    case settingsTitle = "settings.title"
    case settingsLanguage = "settings.language"
    case settingsVoice = "settings.voice"
    case settingsRate = "settings.rate"
    case settingsChime = "settings.chime"
    case settingsSample = "settings.sample"
    case settingsDriving = "settings.driving"
    case settingsTurnByTurn = "settings.turnByTurn"
    case settingsFacts = "settings.facts"
    case settingsInterval = "settings.interval"
    case settingsOnline = "settings.online"
    case settingsWikipedia = "settings.wikipedia"
    case settingsAppearance = "settings.appearance"
    case settingsThemeAuto = "settings.themeAuto"
    case settingsThemeLight = "settings.themeLight"
    case settingsThemeDark = "settings.themeDark"
    case settingsAudio = "settings.audio"
    case settingsDuck = "settings.duck"
    case settingsDuckHint = "settings.duckHint"
    case settingsAwake = "settings.awake"
    case settingsAwakeHint = "settings.awakeHint"
    case settingsStories = "settings.stories"
    case settingsModel = "settings.model"
    case settingsSharing = "settings.sharing"

    case importLabel = "import.label"
    case importHint = "import.hint"
    case importWorking = "import.working"
    case importDone = "import.done"
    case importSingleLang = "import.singleLang"
    case importDelete = "import.delete"
    case importDeleteConfirm = "import.deleteConfirm"
    case importCustom = "import.custom"
    case importNoHighlights = "import.noHighlights"
    case importParsing = "import.parsing"
    case importSearching = "import.searching"
    case importSummaries = "import.summaries"
    case importLocating = "import.locating"
    case importRouting = "import.routing"

    case aiExplain = "ai.explain"
    case aiNoKey = "ai.noKey"
    case aiReady = "ai.ready"
    case aiStoriesTitle = "ai.storiesTitle"
    case aiNone = "ai.none"
    case aiSome = "ai.some"
    case aiAll = "ai.all"
    case aiGenerate = "ai.generate"
    case aiRegenerate = "ai.regenerate"
    case aiNeedKey = "ai.needKey"
    case aiCancel = "ai.cancel"
    case aiWorking = "ai.working"
    case aiDoneMsg = "ai.doneMsg"
    case aiOfflineNote = "ai.offlineNote"
    case aiKeyField = "ai.keyField"

    case reverseDo = "reverse.do"
    case reverseUndo = "reverse.undo"
    case reverseBadge = "reverse.badge"
    case reverseNote = "reverse.note"

    case modePick = "mode.pick"

    case buildTitle = "build.title"
    case buildHint = "build.hint"
    case buildStyle = "build.style"
    case buildNameQuestion = "build.nameQuestion"
    case buildNamePlaceholder = "build.namePlaceholder"
    case buildFastest = "build.fastest"
    case buildCurvy = "build.curvy"

    case nodesShow = "nodes.show"
    case nodesHint = "nodes.hint"
    case nodesNone = "nodes.none"
    case nodesZoomIn = "nodes.zoomIn"
    case nodesRefresh = "nodes.refresh"
    case buildUntitled = "build.untitled"
    case buildStart = "build.start"
    case buildAddStop = "build.addStop"
    case buildFinish = "build.finish"
    case buildTapHint = "build.tapHint"
    case buildUndo = "build.undo"
    case buildClear = "build.clear"
    case buildGo = "build.go"
    case buildRouting = "build.routing"
    case buildTrying = "build.trying"
    case buildWriting = "build.writing"
    case buildSearchPlaces = "build.searchPlaces"
    case buildUseMyLocation = "build.useMyLocation"
    case buildPoints = "build.points"

    case renameTitle = "rename.title"
    case renameAction = "rename.action"
    case renameSave = "rename.save"

    case intelligenceTitle = "intelligence.title"
    case intelligenceReady = "intelligence.ready"
    case intelligenceOff = "intelligence.off"
    case intelligenceUnsupported = "intelligence.unsupported"
    case intelligenceOldXcode = "intelligence.oldXcode"
    case intelligenceRun = "intelligence.run"
    case intelligenceWorking = "intelligence.working"
    case intelligenceDone = "intelligence.done"
    case intelligenceExplain = "intelligence.explain"
    case intelligenceUse = "intelligence.use"

    case regionNearby = "region.nearby"
    case regionNoLocation = "region.noLocation"
    case regionOwn = "region.own"

    case voiceAuto = "voice.auto"
    case voiceNone = "voice.none"
    case voiceHint = "voice.hint"
    case voicePlay = "voice.play"
    case voiceOnlyBasic = "voice.onlyBasic"
    case voiceFemale = "voice.female"
    case voiceMale = "voice.male"
    case voicePremium = "voice.premium"
    case voiceEnhanced = "voice.enhanced"
    case voiceCompact = "voice.compact"

    case shareTitle = "share.title"
    case shareSend = "share.send"
    case shareShort = "share.short"
    case sharePublish = "share.publish"
    case sharePublishing = "share.publishing"
    case sharePublished = "share.published"
    case shareWithdraw = "share.withdraw"
    case shareWithdrawConfirm = "share.withdrawConfirm"
    case shareBadge = "share.badge"
    case shareBy = "share.by"
    case shareLibrary = "share.library"
    case shareLibraryHint = "share.libraryHint"
    case shareEmpty = "share.empty"
    case shareRefresh = "share.refresh"
    case shareLoading = "share.loading"
    case shareNoAccount = "share.noAccount"
    case shareUnavailable = "share.unavailable"
    case shareNameField = "share.nameField"
    case shareNameHint = "share.nameHint"
    case shareSave = "share.save"
    case shareSaved = "share.saved"
    case shareRemove = "share.remove"
    case shareExplain = "share.explain"
    case shareReport = "share.report"
    case shareReported = "share.reported"
    case shareBlock = "share.block"
    case shareBlocked = "share.blocked"
    case shareBlockedCount = "share.blockedCount"
    case shareUnblockAll = "share.unblockAll"
    case shareMore = "share.more"

    case loginTitle = "login.title"
    case loginNamePlaceholder = "login.namePlaceholder"
    case loginNameHint = "login.nameHint"
    case loginContinue = "login.continue"
    case loginPrivacy = "login.privacy"
    case loginBlocked = "login.blocked"
    case loginPurposeLibrary = "login.purposeLibrary"
    case loginPurposePublish = "login.purposePublish"
    case loginSignedInAs = "login.signedInAs"
    case loginChangeName = "login.changeName"

    case adminTitle = "admin.title"
    case adminCount = "admin.count"
    case adminEmpty = "admin.empty"
    case adminRoutes = "admin.routes"
    case adminBlock = "admin.block"
    case adminUnblock = "admin.unblock"
    case adminBlockedBadge = "admin.blockedBadge"
    case adminBlockExplain = "admin.blockExplain"
    case adminYou = "admin.you"
    case adminYourID = "admin.yourID"

    case weatherTitle = "weather.title"
    case weatherSunrise = "weather.sunrise"
    case weatherSunset = "weather.sunset"
    case weatherDepart = "weather.depart"
    case weatherDepartHint = "weather.departHint"
    case weatherTooLate = "weather.tooLate"

    case diningTitle = "dining.title"
    case diningNow = "dining.now"

    case factsTitle = "facts.title"
    case factsNone = "facts.none"
    case factsHave = "facts.have"
    case factsBundled = "facts.bundled"
    case factsGet = "facts.get"
    case factsRedo = "facts.redo"
    case factsWorking = "facts.working"
    case factsDone = "facts.done"
    case factsNoKey = "facts.noKey"

    case sampleText = "sample.text"
    case testText = "test.text"

    case errorTitle = "error.title"
    case errorLocation = "error.location"
    case errorRouting = "error.routing"
    case ok = "common.ok"
    case cancel = "common.cancel"
    case delete = "common.delete"
    case close = "common.close"

    case pointsTitle = "points.title"
    case pointsOpen = "points.open"
    case pointsOpenHint = "points.openHint"
    case pointsAlongTheWay = "points.alongTheWay"
    case pointsSkipped = "points.skipped"
    case pointsRestore = "points.restore"
    case pointsRestoreOriginal = "points.restoreOriginal"
    case pointsCount = "points.count"
    case pointsUndo = "points.undo"
    case pointsAdd = "points.add"
    case pointsRemove = "points.remove"
    case pointsReplace = "points.replace"
    case pointsPin = "points.pin"
    case pointsPinHint = "points.pinHint"
    case pointsPosition = "points.position"
    case pointsAlongRoute = "points.alongRoute"
    case pointsRole = "points.role"
    case pointsRoleWaypointHint = "points.role.waypointHint"
    case pointsRoleDetourHint = "points.role.detourHint"
    case pointsRoleSpurHint = "points.role.spurHint"
    case pointsRoleDriveByHint = "points.role.driveByHint"
    case pointsRoleSkippedHint = "points.role.skippedHint"
    case pointsMeasuring = "points.measuring"
    case pointsWeighing = "points.weighing"
    case pointsRouting = "points.routing"
    case pointsSearching = "points.searching"
    case pointsSearchPrompt = "points.searchPrompt"
    case pointsNothingNearby = "points.nothingNearby"
    case pointsRoadside = "points.roadside"
    case pointsOffRoute = "points.offRoute"
    case pointsDroppedBanner = "points.droppedBanner"
    case pointsDoublesBack = "points.doublesBack"
    case pointsFooter = "points.footer"
    case pointsEdited = "points.edited"
    case homeCollapseAll = "home.collapseAll"
    case homeExpandAll = "home.expandAll"
}

enum Strings {

    static func text(_ key: StringKey, _ language: Language, _ vars: [String: String] = [:]) -> String {
        let table = language == .nl ? dutch : english
        var value = table[key.rawValue] ?? dutch[key.rawValue] ?? key.rawValue
        for (name, replacement) in vars {
            value = value.replacingOccurrences(of: "{\(name)}", with: replacement)
        }
        return value
    }

    private static let dutch: [String: String] = [
        "header.eyebrow": "Gesproken rijgids",
        "footer.note": "Routes en verhalen zitten in de app zelf en werken zonder bereik. Navigatie en Wikipedia-extra's hebben een verbinding nodig.",
        "audio.test": "Test",
        "nav.back": "Terug",

        "detail.distance": "Afstand",
        "detail.duration": "Rijtijd",
        "detail.stories": "Verhalen",
        "detail.character": "Karakter",
        "detail.bestTime": "Beste moment",
        "detail.start": "Start de rit",
        "detail.openMaps": "Open in Kaarten",
        "detail.triggerAt": "Start op {m} m afstand",
        "detail.navToStart": "Navigeer naar het startpunt",
        "detail.navToEnd": "Navigeer naar het eindpunt",
        "detail.navToStartAlt": "Of navigeer naar het startpunt",
        "detail.navToEndAlt": "Of navigeer naar het eindpunt",

        "drive.kmh": "km/u",
        "drive.repeat": "Opnieuw",
        "drive.skip": "Overslaan",
        "drive.fact": "Weetje",
        "drive.now": "Nu",
        "drive.nextUp": "Volgende",
        "drive.allTold": "Alle verhalen verteld",
        "drive.allToldSub": "De gids blijft af en toe iets over de streek vertellen.",
        "drive.offRoute": "Je bent {d} van de route.",
        "drive.endConfirm": "Rit beëindigen?",
        "drive.end": "Beëindigen",
        "drive.keepDriving": "Doorrijden",
        "drive.routing": "Route berekenen…",
        "drive.skeleton": "Geen verbinding — de gesproken afslagen ontbreken. De verhalen werken gewoon.",
        "drive.threeD": "Schuine weergave",
        "drive.twoD": "Platte weergave",
        "drive.recenter": "Terug naar mijn positie",

        "settings.title": "Instellingen",
        "settings.language": "Taal",
        "settings.voice": "Stem",
        "settings.rate": "Spreeksnelheid",
        "settings.chime": "Toon vóór elk verhaal",
        "settings.sample": "Beluister een voorbeeld",
        "settings.driving": "Onderweg",
        "settings.turnByTurn": "Navigatie-instructies",
        "settings.facts": "Weetjes tussendoor",
        "settings.interval": "Na hoeveel stilte",
        "settings.online": "Online extra's",
        "settings.wikipedia": "Extra achtergrond van Wikipedia",
        "settings.appearance": "Weergave",
        "settings.themeAuto": "Automatisch",
        "settings.themeLight": "Licht",
        "settings.themeDark": "Donker",
        "settings.audio": "Geluid",
        "settings.duck": "Muziek zachter tijdens een verhaal",
        "settings.duckHint": "De gids praat door je muziek heen in plaats van hem te pauzeren. Dit is iets wat de webversie niet kon.",
        "settings.awake": "Scherm aan houden tijdens de rit",
        "settings.awakeHint": "De gids praat ook door met het scherm uit — dit is puur voor de kaart. Zet het uit om stroom te sparen.",
        "settings.stories": "Verhalen",
        "settings.model": "Model",
        "settings.sharing": "Delen",

        "import.label": "Route toevoegen uit GPX",
        "import.hint": "Exporteer een route als GPX uit Komoot, Strava, Wikiloc of RideWithGPS en voeg hem hier toe. De app zoekt zelf de bezienswaardigheden erbij.",
        "import.working": "Bezig…",
        "import.done": "Route toegevoegd",
        "import.singleLang": "Deze route is in één taal opgebouwd. De verhalen blijven in die taal, ook als je de app omschakelt.",
        "import.delete": "Deze route verwijderen",
        "import.deleteConfirm": "Deze route verwijderen?",
        "import.custom": "EIGEN",
        "import.noHighlights": "Geen bezienswaardigheden gevonden langs deze route. De route is wel toegevoegd — je krijgt onderweg alleen weetjes over de streek.",
        "import.parsing": "Bestand lezen…",
        "import.searching": "Zoeken naar bezienswaardigheden…",
        "import.summaries": "Achtergrond ophalen…",
        "import.locating": "Regio bepalen…",
        "import.routing": "Route over de weg berekenen…",

        "ai.explain": "Met je eigen Anthropic-sleutel schrijft de app veel uitgebreidere verhalen. Doe dit thuis op wifi; daarna werken ze offline. De sleutel blijft in de sleutelhanger van dit toestel.",
        "ai.noKey": "Nog geen sleutel ingevuld.",
        "ai.ready": "Sleutel opgeslagen op dit toestel.",
        "ai.storiesTitle": "Uitgebreide verhalen",
        "ai.none": "Nog geen uitgebreide verhalen voor deze route.",
        "ai.some": "{n} van de {total} plekken heeft een lang verhaal.",
        "ai.all": "Alle {total} plekken hebben een lang verhaal.",
        "ai.generate": "Schrijven",
        "ai.regenerate": "Opnieuw",
        "ai.needKey": "Sleutel nodig",
        "ai.cancel": "Stoppen",
        "ai.working": "Bezig met schrijven…",
        "ai.doneMsg": "Klaar: {done} geschreven, {failed} mislukt.",
        "ai.offlineNote": "Deze verhalen staan op je telefoon en werken zonder bereik.",
        "ai.keyField": "API-sleutel",

        "reverse.do": "Rijd deze route omgekeerd",
        "reverse.undo": "Terug naar de oorspronkelijke richting",
        "reverse.badge": "OMGEKEERD",
        "reverse.note": "Links en rechts worden in de verhalen meegedraaid. Begin- en slotzinnen zijn geschreven voor de andere richting en kloppen soms niet.",

        "mode.pick": "Hoe ga je deze route doen?",

        "build.title": "Route maken",
        "build.hint": "Tik op de kaart om een startpunt te zetten, dan een eindpunt. Extra tikken worden tussenstops, in de volgorde waarin je ze zet.",
        "build.style": "Wat voor route",
        "build.nameQuestion": "Hoe heet de route?",
        "build.namePlaceholder": "Bijvoorbeeld: Zondagrondje Barbagia",
        "build.fastest": "Snelste",
        "build.curvy": "Bochtig",

        "nodes.show": "Toon fietsknooppunten",
        "nodes.hint": "Tik een knooppunt aan om het als punt op je route te zetten. De app volgt tussen twee knooppunten de fietsroute van Apple Kaarten, niet per se de bewegwijzerde verbinding.",
        "nodes.none": "Geen knooppunten in dit gebied. Het netwerk ligt in Nederland, België en delen van Duitsland en Frankrijk.",
        "nodes.zoomIn": "Zoom verder in om knooppunten te laden.",
        "nodes.refresh": "Opnieuw laden voor dit gebied",
        "build.untitled": "Naamloze route",
        "build.start": "Start",
        "build.addStop": "Tussenstop",
        "build.finish": "Eind",
        "build.tapHint": "Tik op de kaart",
        "build.undo": "Laatste weg",
        "build.clear": "Alles wissen",
        "build.go": "Route berekenen",
        "build.routing": "Route zoeken…",
        "build.trying": "Omwegen proberen…",
        "build.writing": "Verhalen schrijven op het toestel…",
        "build.searchPlaces": "Zoek een plaats",
        "build.useMyLocation": "Begin waar ik nu ben",
        "build.points": "{n} punten",

        "rename.title": "Naam wijzigen",
        "rename.action": "Naam wijzigen",
        "rename.save": "Bewaar",

        "intelligence.title": "Apple Intelligence",
        "intelligence.ready": "Beschikbaar op dit toestel. Werkt zonder bereik en zonder sleutel.",
        "intelligence.off": "Apple Intelligence staat uit of is nog aan het downloaden. Zet het aan bij Instellingen → Apple Intelligence en Siri.",
        "intelligence.unsupported": "Dit toestel of deze iOS-versie ondersteunt het niet. Je hebt een iPhone 15 Pro of nieuwer nodig, met iOS 26.1 of hoger voor Nederlands.",
        "intelligence.oldXcode": "Deze app is gebouwd met een Xcode die het framework nog niet kent. Werk Xcode bij en bouw opnieuw.",
        "intelligence.run": "Verhalen herschrijven",
        "intelligence.working": "Bezig op het toestel…",
        "intelligence.done": "Klaar: {n} verhalen herschreven.",
        "intelligence.explain": "Maakt van de Wikipedia-tekst één doorlopend verhaal in plaats van een afgekapte samenvatting. Gebeurt op de telefoon zelf: geen sleutel, geen kosten, werkt zonder bereik.",
        "intelligence.use": "Verhalen schrijven met Apple Intelligence",

        "region.nearby": "In de buurt",
        "region.noLocation": "Zet locatie aan om te zien welke routes bij je in de buurt liggen.",
        "region.own": "Eigen routes",

        "voice.auto": "Automatisch (beste beschikbare)",
        "voice.none": "Geen stemmen voor deze taal gevonden op dit toestel.",
        "voice.hint": "Klinkt het blikkerig? Download een betere stem via Instellingen → Toegankelijkheid → Gesproken materiaal → Stemmen. Kies er een met Verbeterd of Premium erachter. In tegenstelling tot de webversie kan deze app die stemmen wél gebruiken.",
        "voice.play": "Beluister",
        "voice.onlyBasic": "Er staat alleen een basisstem op dit toestel. Download er een via Instellingen → Toegankelijkheid → Gesproken materiaal → Stemmen.",
        "voice.female": "vrouw",
        "voice.male": "man",
        "voice.premium": "Premium",
        "voice.enhanced": "Verbeterd",
        "voice.compact": "Compact",

        "share.title": "Delen",
        "share.send": "Stuur naar navigatie",
        "share.short": "Stuur",
        "share.publish": "Deel met alle gebruikers",
        "share.publishing": "Bezig met delen…",
        "share.published": "Gedeeld. Iedereen met de app ziet deze route nu.",
        "share.withdraw": "Uit de bibliotheek halen",
        "share.withdrawConfirm": "Deze route uit de gedeelde bibliotheek halen? Andere gebruikers zien hem dan niet meer.",
        "share.badge": "GEDEELD",
        "share.by": "van {name}",
        "share.library": "Gedeelde routes",
        "share.libraryHint": "Routes die andere gebruikers hebben gedeeld. Tik om er een op te slaan op je telefoon.",
        "share.empty": "Nog geen gedeelde routes.",
        "share.refresh": "Vernieuwen",
        "share.loading": "Ophalen…",
        "share.noAccount": "Log in bij iCloud op dit toestel om routes te delen en op te halen.",
        "share.unavailable": "Routes delen loopt via iCloud, en dat mag Apple alleen met een betaald Developer Program-account. Deze versie is gebouwd met een gratis account, dus alles werkt behalve de gedeelde bibliotheek. Zie LEESMIJ.md om het aan te zetten.",
        "share.nameField": "Naam bij je routes",
        "share.nameHint": "Deze naam staat bij de routes die je deelt. Laat leeg om anoniem te delen.",
        "share.save": "Bewaar op mijn telefoon",
        "share.saved": "Opgeslagen bij je eigen routes.",
        "share.remove": "Van mijn telefoon halen",
        "share.explain": "Een gedeelde route bevat de lijn, de plekken en de verhalen — geen locatiegegevens van jou.",
        "share.report": "Meld deze route",
        "share.reported": "Gemeld. Bedankt.",
        "share.block": "Blokkeer deze maker",
        "share.blocked": "Geblokkeerd. Je ziet niets meer van deze maker.",
        "share.blockedCount": "{n} maker(s) geblokkeerd.",
        "share.unblockAll": "Blokkades opheffen",
        "share.more": "Meer",

        "login.title": "Even aanmelden",
        "login.namePlaceholder": "Je naam",
        "login.nameHint": "Deze naam staat bij de routes die je deelt, zodat anderen weten van wie ze zijn.",
        "login.continue": "Doorgaan",
        "login.privacy": "Je meldt je aan met het iCloud-account dat al op deze telefoon staat. Er gaat geen e-mailadres of wachtwoord naar de app, en je locatie blijft op je telefoon.",
        "login.blocked": "Dit account is geblokkeerd voor de gedeelde bibliotheek. Neem contact op als je denkt dat dit onterecht is.",
        "login.purposeLibrary": "De gedeelde bibliotheek is voor aangemelde gebruikers. Zo kunnen we iemand die routes misbruikt weren.",
        "login.purposePublish": "Meld je aan om je route te delen. Zo weten anderen van wie de route is.",
        "login.signedInAs": "Aangemeld als {name}",
        "login.changeName": "Naam wijzigen",

        "admin.title": "Gebruikers",
        "admin.count": "{n} gebruiker(s) van de gedeelde bibliotheek.",
        "admin.empty": "Nog niemand aangemeld.",
        "admin.routes": "{n} route(s)",
        "admin.block": "Blokkeer",
        "admin.unblock": "Deblokkeer",
        "admin.blockedBadge": "Geblokkeerd",
        "admin.blockExplain": "Een geblokkeerde gebruiker verdwijnt uit de bibliotheek van iedereen en komt zelf niet meer binnen. Wil je de routes zelf weghalen, verwijder dan zijn SharedRoute-records in de CloudKit Console — dat is definitief.",
        "admin.you": "Dit ben jij.",
        "admin.yourID": "Jouw account-ID",

        "weather.title": "Weer op het startpunt",
        "weather.sunrise": "Zonsopkomst",
        "weather.sunset": "Zonsondergang",
        "weather.depart": "Vertrek om {time}",
        "weather.departHint": "Dan val je met het laatste stuk in het gouden uur, met ruimte voor foto's en koffie.",
        "weather.tooLate": "Voor het gouden uur van vandaag is het te laat; morgen weer.",

        "dining.title": "Eten onderweg",
        "dining.now": "Nu",

        "facts.title": "Weetjes over deze streek",
        "facts.none": "Nog geen weetjes over {region}. Haal ze eenmalig op, daarna werken ze offline.",
        "facts.have": "{n} weetjes over {region}, opgeslagen op je telefoon.",
        "facts.bundled": "Weetjes over {region} zitten in de app.",
        "facts.get": "Ophalen",
        "facts.redo": "Opnieuw",
        "facts.working": "Bezig…",
        "facts.done": "Klaar: {n} weetjes over {region}.",
        "facts.noKey": "Zonder API-sleutel maakt de app ze uit het Wikipedia-artikel van de streek. Met een sleutel worden ze een stuk beter.",

        "sample.text": "Zo klinkt de gids. Rechts van je ligt een Spaanse wachttoren uit 1580.",
        "test.text": "Zo klinkt de gids in je auto. Als je dit hoort, staat alles goed.",

        "error.title": "Er ging iets mis",
        "error.location": "De app heeft je locatie nodig om de gids te laten werken. Zet dat aan bij Instellingen → Sardegna → Locatie.",
        "error.routing": "De route over de weg kon niet berekend worden. De verhalen werken gewoon; de gesproken afslagen niet.",
        "common.ok": "Oké",
        "common.cancel": "Annuleer",
        "common.delete": "Verwijder",
        "common.close": "Sluit",
    
        "points.title": "Routepunten",
        "points.open": "Routepunten",
        "points.openHint": "Bekijk wat de route met elk punt doet, en pas het aan.",
        "points.alongTheWay": "Onderweg",
        "points.skipped": "Overgeslagen",
        "points.restore": "Terugzetten",
        "points.restoreOriginal": "Herstel origineel",
        "points.count": "Punten",
        "points.undo": "Ongedaan maken",
        "points.add": "Punt toevoegen",
        "points.remove": "Uit de route halen",
        "points.replace": "Vervang door…",
        "points.pin": "Vastzetten",
        "points.pinHint": "Een vastgezet punt blijft staan, ook als de omweg buiten het tijdsbudget valt.",
        "points.position": "Ligging",
        "points.alongRoute": "{d} na de start",
        "points.role": "Wat doet de route hiermee",
        "points.role.waypointHint": "De route gaat hier gegarandeerd doorheen.",
        "points.role.detourHint": "De route buigt om naar dit punt.",
        "points.role.spurHint": "Doodlopend: {s}. Overweeg onderweg vertellen, of overslaan.",
        "points.role.driveByHint": "De route blijft zoals hij is; het punt wordt verteld terwijl je passeert.",
        "points.role.skippedHint": "Blijft in de lijst staan, maar wordt niet verteld en verandert de route niet.",
        "points.measuring": "Punten meten langs de route",
        "points.weighing": "Omweg wegen ({n}/{total})",
        "points.routing": "Route opnieuw berekenen",
        "points.searching": "Zoeken in de buurt",
        "points.searchPrompt": "Plaats of bezienswaardigheid",
        "points.nothingNearby": "Hier in de buurt staat verder niets op Wikipedia.",
        "points.roadside": "aan de weg",
        "points.offRoute": "{d} van de route",
        "points.droppedBanner": "{n} punten overgeslagen. Ze staan onderaan, met de reden erbij.",
        "points.doublesBack": "Deze route rijdt op meerdere plekken over zichzelf heen. Zet een omweg op onderweg vertellen of haal hem eruit.",
        "points.footer": "Punten aan de weg worden verteld terwijl je passeert. Alleen een omweg verandert de route zelf.",
        "points.edited": "AANGEPAST",
        "home.collapseAll": "Alles inklappen",
        "home.expandAll": "Alles uitklappen",
    ]

    private static let english: [String: String] = [
        "header.eyebrow": "Spoken road guide",
        "footer.note": "Routes and stories live in the app itself and work without a signal. Navigation and Wikipedia extras need a connection.",
        "audio.test": "Test",
        "nav.back": "Back",

        "detail.distance": "Distance",
        "detail.duration": "Driving time",
        "detail.stories": "Stories",
        "detail.character": "Character",
        "detail.bestTime": "Best time",
        "detail.start": "Start the drive",
        "detail.openMaps": "Open in Maps",
        "detail.triggerAt": "Triggers at {m} m",
        "detail.navToStart": "Navigate to the start",
        "detail.navToEnd": "Navigate to the finish",
        "detail.navToStartAlt": "Or navigate to the start",
        "detail.navToEndAlt": "Or navigate to the finish",

        "drive.kmh": "km/h",
        "drive.repeat": "Repeat",
        "drive.skip": "Skip",
        "drive.fact": "Fact",
        "drive.now": "Now",
        "drive.nextUp": "Next up",
        "drive.allTold": "Every story told",
        "drive.allToldSub": "The guide will still offer the odd fact about the region.",
        "drive.offRoute": "You're {d} off the route.",
        "drive.endConfirm": "End the drive?",
        "drive.end": "End drive",
        "drive.keepDriving": "Keep driving",
        "drive.routing": "Working out the route…",
        "drive.skeleton": "No connection — spoken turns are unavailable. The stories work as normal.",
        "drive.threeD": "Tilted view",
        "drive.twoD": "Flat view",
        "drive.recenter": "Back to my position",

        "settings.title": "Settings",
        "settings.language": "Language",
        "settings.voice": "Voice",
        "settings.rate": "Speech rate",
        "settings.chime": "Chime before each story",
        "settings.sample": "Play a sample",
        "settings.driving": "While travelling",
        "settings.turnByTurn": "Turn-by-turn instructions",
        "settings.facts": "Facts between highlights",
        "settings.interval": "After this much silence",
        "settings.online": "Online extras",
        "settings.wikipedia": "Extra background from Wikipedia",
        "settings.appearance": "Appearance",
        "settings.themeAuto": "Automatic",
        "settings.themeLight": "Light",
        "settings.themeDark": "Dark",
        "settings.audio": "Sound",
        "settings.duck": "Lower music during a story",
        "settings.duckHint": "The guide talks over your music instead of pausing it — something the web version could not do.",
        "settings.awake": "Keep the screen on while travelling",
        "settings.awakeHint": "The guide keeps talking with the screen off — this is purely for the map. Turn it off to save power.",
        "settings.stories": "Stories",
        "settings.model": "Model",
        "settings.sharing": "Sharing",

        "import.label": "Add a route from GPX",
        "import.hint": "Export a route as GPX from Komoot, Strava, Wikiloc or RideWithGPS and add it here. The app finds the sights along it by itself.",
        "import.working": "Working…",
        "import.done": "Route added",
        "import.singleLang": "This route was built in one language. Its stories stay in that language even if you switch the app over.",
        "import.delete": "Delete this route",
        "import.deleteConfirm": "Delete this route?",
        "import.custom": "YOURS",
        "import.noHighlights": "No sights found along this route. It has been added anyway — you will only get facts about the region while travelling.",
        "import.parsing": "Reading the file…",
        "import.searching": "Looking for sights…",
        "import.summaries": "Fetching background…",
        "import.locating": "Locating…",
        "import.routing": "Working out the roads…",

        "ai.explain": "With your own Anthropic key the app writes much fuller stories. Do this at home on wifi; afterwards they work offline. The key stays in this device's keychain.",
        "ai.noKey": "No key entered yet.",
        "ai.ready": "Key saved on this device.",
        "ai.storiesTitle": "Expanded stories",
        "ai.none": "No expanded stories for this route yet.",
        "ai.some": "{n} of {total} places have a long story.",
        "ai.all": "All {total} places have a long story.",
        "ai.generate": "Write",
        "ai.regenerate": "Redo",
        "ai.needKey": "Key needed",
        "ai.cancel": "Stop",
        "ai.working": "Writing…",
        "ai.doneMsg": "Done: {done} written, {failed} failed.",
        "ai.offlineNote": "These stories live on your phone and work without a signal.",
        "ai.keyField": "API key",

        "reverse.do": "Drive this route in reverse",
        "reverse.undo": "Back to the original direction",
        "reverse.badge": "REVERSED",
        "reverse.note": "Left and right are flipped in the stories. Opening and closing lines were written for the other direction and may not fit.",

        "mode.pick": "How will you travel this route?",

        "build.title": "Create a route",
        "build.hint": "Tap the map to drop a start, then a finish. Further taps become stops along the way, in the order you place them.",
        "build.style": "What kind of route",
        "build.nameQuestion": "What is this route called?",
        "build.namePlaceholder": "For example: Sunday loop through the Barbagia",
        "build.fastest": "Fastest",
        "build.curvy": "Twisty",

        "nodes.show": "Show cycle nodes",
        "nodes.hint": "Tap a node to put it on your route. Between two nodes the app follows Apple Maps' cycling route, which is not necessarily the signposted connection.",
        "nodes.none": "No nodes in this area. The network covers the Netherlands, Belgium and parts of Germany and France.",
        "nodes.zoomIn": "Zoom in further to load nodes.",
        "nodes.refresh": "Reload for this area",
        "build.untitled": "Untitled route",
        "build.start": "Start",
        "build.addStop": "Stop",
        "build.finish": "Finish",
        "build.tapHint": "Tap the map",
        "build.undo": "Remove last",
        "build.clear": "Clear all",
        "build.go": "Work out the route",
        "build.routing": "Looking for a route…",
        "build.trying": "Trying detours…",
        "build.writing": "Writing stories on the device…",
        "build.searchPlaces": "Search for a place",
        "build.useMyLocation": "Start where I am now",
        "build.points": "{n} points",

        "rename.title": "Change the name",
        "rename.action": "Change the name",
        "rename.save": "Save",

        "intelligence.title": "Apple Intelligence",
        "intelligence.ready": "Available on this device. Works with no signal and no key.",
        "intelligence.off": "Apple Intelligence is switched off or still downloading. Turn it on in Settings → Apple Intelligence & Siri.",
        "intelligence.unsupported": "This device or iOS version cannot run it. You need an iPhone 15 Pro or later, on iOS 26.1 or above for Dutch.",
        "intelligence.oldXcode": "This build was made with an Xcode that predates the framework. Update Xcode and build again.",
        "intelligence.run": "Rewrite the stories",
        "intelligence.working": "Working on the device…",
        "intelligence.done": "Done: {n} stories rewritten.",
        "intelligence.explain": "Turns the Wikipedia text into one flowing passage instead of a truncated summary. It happens on the phone itself: no key, no cost, works with no signal.",
        "intelligence.use": "Write the stories with Apple Intelligence",

        "region.nearby": "Nearby",
        "region.noLocation": "Turn on location to see which routes are close to you.",
        "region.own": "Your routes",

        "voice.auto": "Automatic (best available)",
        "voice.none": "No voices for this language found on this device.",
        "voice.hint": "Sounds tinny? Download a better voice via Settings → Accessibility → Spoken Content → Voices. Pick one marked Enhanced or Premium. Unlike the web version, this app can actually use them.",
        "voice.play": "Play",
        "voice.onlyBasic": "Only a basic voice is installed on this device. Download one via Settings → Accessibility → Spoken Content → Voices.",
        "voice.female": "female",
        "voice.male": "male",
        "voice.premium": "Premium",
        "voice.enhanced": "Enhanced",
        "voice.compact": "Compact",

        "share.title": "Share",
        "share.send": "Send to navigation",
        "share.short": "Send",
        "share.publish": "Share with everyone",
        "share.publishing": "Sharing…",
        "share.published": "Shared. Everyone with the app can see this route now.",
        "share.withdraw": "Remove from the library",
        "share.withdrawConfirm": "Take this route out of the shared library? Other people will no longer see it.",
        "share.badge": "SHARED",
        "share.by": "by {name}",
        "share.library": "Shared routes",
        "share.libraryHint": "Routes other people have shared. Tap one to keep it on your phone.",
        "share.empty": "No shared routes yet.",
        "share.refresh": "Refresh",
        "share.loading": "Fetching…",
        "share.noAccount": "Sign in to iCloud on this device to share and fetch routes.",
        "share.unavailable": "Sharing routes runs on iCloud, which Apple only permits with a paid Developer Program account. This build was signed with a free one, so everything works except the shared library. See LEESMIJ.md to switch it on.",
        "share.nameField": "Name on your routes",
        "share.nameHint": "This name appears on the routes you share. Leave it empty to share anonymously.",
        "share.save": "Keep on my phone",
        "share.saved": "Saved with your own routes.",
        "share.remove": "Remove from my phone",
        "share.explain": "A shared route carries the line, the places and the stories — none of your location data.",
        "share.report": "Report this route",
        "share.reported": "Reported. Thank you.",
        "share.block": "Block this publisher",
        "share.blocked": "Blocked. You will not see anything from them again.",
        "share.blockedCount": "{n} publisher(s) blocked.",
        "share.unblockAll": "Unblock everyone",
        "share.more": "More",

        "login.title": "Sign in first",
        "login.namePlaceholder": "Your name",
        "login.nameHint": "This name goes on the routes you share, so other people know whose they are.",
        "login.continue": "Continue",
        "login.privacy": "You sign in with the iCloud account already on this phone. No email address or password reaches the app, and your location stays on the device.",
        "login.blocked": "This account has been barred from the shared library. Get in touch if you think that is a mistake.",
        "login.purposeLibrary": "The shared library is for signed-in users, so that someone who abuses it can be kept out.",
        "login.purposePublish": "Sign in to share your route, so other people know whose it is.",
        "login.signedInAs": "Signed in as {name}",
        "login.changeName": "Change name",

        "admin.title": "Users",
        "admin.count": "{n} user(s) of the shared library.",
        "admin.empty": "Nobody has signed in yet.",
        "admin.routes": "{n} route(s)",
        "admin.block": "Block",
        "admin.unblock": "Unblock",
        "admin.blockedBadge": "Blocked",
        "admin.blockExplain": "A blocked user disappears from everyone's library and is stopped at the door themselves. To remove the routes rather than hide them, delete their SharedRoute records in the CloudKit Console — that part is final.",
        "admin.you": "That is you.",
        "admin.yourID": "Your account ID",

        "weather.title": "Weather at the start",
        "weather.sunrise": "Sunrise",
        "weather.sunset": "Sunset",
        "weather.depart": "Set off at {time}",
        "weather.departHint": "That puts the last stretch in the golden hour, with room for photos and coffee.",
        "weather.tooLate": "Too late for today's golden hour; tomorrow again.",

        "dining.title": "Eating along the way",
        "dining.now": "Now",

        "facts.title": "Facts about this region",
        "facts.none": "No facts about {region} yet. Fetch them once and they work offline afterwards.",
        "facts.have": "{n} facts about {region}, stored on your phone.",
        "facts.bundled": "Facts about {region} ship with the app.",
        "facts.get": "Fetch",
        "facts.redo": "Redo",
        "facts.working": "Working…",
        "facts.done": "Done: {n} facts about {region}.",
        "facts.noKey": "Without an API key the app builds them from the region's Wikipedia article. With a key they are considerably better.",

        "sample.text": "This is how the guide sounds. On your right stands a Spanish watchtower from 1580.",
        "test.text": "This is how the guide will sound in your car. If you can hear this, you're set.",

        "error.title": "Something went wrong",
        "error.location": "The app needs your location for the guide to work. Turn it on in Settings → Sardegna → Location.",
        "error.routing": "The road route could not be worked out. The stories work as normal; the spoken turns do not.",
        "common.ok": "OK",
        "common.cancel": "Cancel",
        "common.delete": "Delete",
        "common.close": "Close",
    
        "points.title": "Route points",
        "points.open": "Route points",
        "points.openHint": "See what the route does with each place, and change it.",
        "points.alongTheWay": "Along the way",
        "points.skipped": "Skipped",
        "points.restore": "Put back",
        "points.restoreOriginal": "Restore original",
        "points.count": "Places",
        "points.undo": "Undo",
        "points.add": "Add a place",
        "points.remove": "Take out of the route",
        "points.replace": "Replace with…",
        "points.pin": "Pin",
        "points.pinHint": "A pinned place stays, even when its detour blows the time budget.",
        "points.position": "Position",
        "points.alongRoute": "{d} in",
        "points.role": "What the route does with it",
        "points.role.waypointHint": "The route is guaranteed to pass through here.",
        "points.role.detourHint": "The route bends to reach this place.",
        "points.role.spurHint": "Dead end: {s}. Consider telling it in passing, or skipping it.",
        "points.role.driveByHint": "The route stays as it is; the place is told as you pass.",
        "points.role.skippedHint": "Stays in the list, but is not told and does not change the route.",
        "points.measuring": "Measuring places along the route",
        "points.weighing": "Weighing detour ({n}/{total})",
        "points.routing": "Recalculating the route",
        "points.searching": "Searching nearby",
        "points.searchPrompt": "Town or landmark",
        "points.nothingNearby": "Nothing else nearby is on Wikipedia.",
        "points.roadside": "roadside",
        "points.offRoute": "{d} off the route",
        "points.droppedBanner": "{n} places skipped. They are at the bottom, with the reason.",
        "points.doublesBack": "This route runs back over itself in places. Set a detour to tell-in-passing, or take it out.",
        "points.footer": "Places on the road are told as you pass. Only a detour changes the route itself.",
        "points.edited": "EDITED",
        "home.collapseAll": "Collapse all",
        "home.expandAll": "Expand all",
    ]
}
