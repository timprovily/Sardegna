import Foundation
import Combine
import CloudKit

/// Routes that people share with everybody.
///
/// This uses CloudKit's *public* database, which is the one part of iCloud
/// that works like a shared library rather than a private folder: anything
/// written there is readable by every user of the app, while each record
/// stays owned by whoever created it — so you can withdraw your own route
/// and nobody can quietly rewrite someone else's.
///
/// Nothing about the user goes up. A published route carries the line, the
/// places and the stories, plus whatever name you chose to put on it. Your
/// location, your other routes and your settings stay on the phone.
///
/// One thing to know if you are setting this up on a fresh container: the
/// listing query needs the record type's `createdTimestamp` marked
/// SORTABLE and `recordName` marked QUERYABLE in the CloudKit console. The
/// schema itself is created on the first publish; the indexes are not.
@MainActor
final class CloudRouteService: ObservableObject {

    static let recordType = "SharedRoute"
    static let reportRecordType = "RouteReport"

    /// One entry in the shared library, without the route itself. The
    /// payload is only downloaded when you actually save a route, so
    /// opening the library costs a list, not a hundred files.
    struct Listing: Identifiable, Hashable {
        var id: String            // the CloudKit record name
        var routeID: String
        var title: String
        var regionName: String
        var countryName: String
        /// ISO country code, so the library can show a flag and keep a
        /// folded country folded across a language switch. Absent on
        /// anything published before this field existed, which is why the
        /// grouping falls back to the name.
        var countryCode: String?
        var summary: String
        var distanceKm: Int
        var highlightCount: Int
        var travelMode: String
        var language: String
        var authorName: String
        var publishedAt: Date
        var isMine: Bool
        /// Who published it, as CloudKit's own stable identifier for that
        /// account. Blocking keys off this rather than off the name, which
        /// anyone can type anything into.
        var creatorRecordName: String?
    }

    enum State: Equatable {
        case idle
        case loading
        case ready
        /// Signed out of iCloud on this device.
        case noAccount
        /// This build was not signed with the iCloud entitlement, so there
        /// is nothing to talk to. See `Features.cloudSharing`.
        case unavailable
        case failed(String)
    }

    @Published private(set) var state: State = .idle
    @Published private(set) var listings: [Listing] = []
    @Published private(set) var isPublishing = false

    private let containerIdentifier: String?
    private var myUserRecordName: String?

    /// Built on first use, never before.
    ///
    /// `CKContainer.default()` does not return an error when the app lacks
    /// the iCloud entitlement — it raises an Objective-C exception, which
    /// Swift cannot catch, so the app simply dies. Constructing it eagerly
    /// in `init` would therefore turn a missing capability into a crash on
    /// launch. Behind a `lazy` and the guard below, it is only ever touched
    /// on a build that is allowed to.
    private lazy var container: CKContainer = {
        if let containerIdentifier {
            return CKContainer(identifier: containerIdentifier)
        }
        return CKContainer.default()
    }()

    private var database: CKDatabase { container.publicCloudDatabase }

    init(containerIdentifier: String? = nil) {
        self.containerIdentifier = containerIdentifier
    }

    /// Whether this build can reach CloudKit at all.
    var isAvailable: Bool { Features.cloudSharing }

    // ── Account ───────────────────────────────────────────────────────

    func checkAccount() async -> Bool {
        guard Features.cloudSharing else {
            state = .unavailable
            return false
        }
        do {
            let status = try await container.accountStatus()
            guard status == .available else {
                state = .noAccount
                return false
            }
            if myUserRecordName == nil {
                myUserRecordName = try? await container.userRecordID().recordName
            }
            return true
        } catch {
            state = .failed(error.localizedDescription)
            return false
        }
    }

    // ── Reading the library ───────────────────────────────────────────

    /// Fetches the library, newest first.
    ///
    /// Two goes, deliberately. CloudKit will only sort on a field that has a
    /// SORTABLE index, and it will only answer a fetch-everything query at
    /// all if `recordName` is QUERYABLE — and neither index is created for
    /// you when the schema appears. So the first attempt asks for the sorted
    /// list, and if the server turns that down, the second asks for the same
    /// records unsorted and puts them in order here.
    ///
    /// The result: a missing sort index costs you nothing, because sorting
    /// two hundred rows on the phone is free. Only the queryable index on
    /// `recordName` is genuinely required, and if *that* is missing the
    /// message below says so by name rather than leaving you guessing.
    func refresh() async {
        guard await checkAccount() else { return }
        state = .loading

        do {
            listings = try await fetchListings(sorted: true)
            state = .ready
            return
        } catch let error as CKError where error.code == .invalidArguments {
            Log.warn("Sorted query refused, retrying unsorted: \(error.localizedDescription)")
        } catch {
            state = .failed(Self.friendlyMessage(error))
            return
        }

        do {
            listings = try await fetchListings(sorted: false)
            state = .ready
        } catch {
            state = .failed(Self.friendlyMessage(error, sortAlreadyRuledOut: true))
        }
    }

    private func fetchListings(sorted: Bool) async throws -> [Listing] {
        let query = CKQuery(recordType: Self.recordType, predicate: NSPredicate(value: true))
        if sorted {
            query.sortDescriptors = [NSSortDescriptor(key: "creationDate", ascending: false)]
        }

        let (matches, _) = try await database.records(
            matching: query,
            desiredKeys: [
                "routeID", "title", "regionName", "countryName", "summary",
                "distanceKm", "highlightCount", "travelMode", "language", "authorName"
            ],
            resultsLimit: 200
        )

        var found: [Listing] = []
        for (recordID, result) in matches {
            guard let record = try? result.get() else { continue }
            found.append(
                Listing(
                    id: recordID.recordName,
                    routeID: record["routeID"] as? String ?? recordID.recordName,
                    title: record["title"] as? String ?? "—",
                    regionName: record["regionName"] as? String ?? "",
                    countryName: record["countryName"] as? String ?? "",
                    countryCode: (record["countryCode"] as? String).flatMap { $0.isEmpty ? nil : $0 },
                    summary: record["summary"] as? String ?? "",
                    distanceKm: Int(record["distanceKm"] as? Int64 ?? 0),
                    highlightCount: Int(record["highlightCount"] as? Int64 ?? 0),
                    travelMode: record["travelMode"] as? String ?? TravelMode.defaultID,
                    language: record["language"] as? String ?? "nl",
                    authorName: record["authorName"] as? String ?? "",
                    // Creation date is record metadata, not a custom field,
                    // so it arrives regardless of `desiredKeys` — which is
                    // what makes sorting on this side possible at all.
                    publishedAt: record.creationDate ?? .distantPast,
                    isMine: record.creatorUserRecordID?.recordName == myUserRecordName,
                    // Also metadata rather than a field, so it survives
                    // `desiredKeys` — which is what makes blocking key off
                    // the account instead of off a typed-in name.
                    creatorRecordName: record.creatorUserRecordID?.recordName
                )
            )
        }
        return sorted ? found : found.sorted { $0.publishedAt > $1.publishedAt }
    }

    /// Downloads one route in full, ready to be kept on the phone.
    func fetchRoute(recordName: String) async -> Route? {
        guard Features.cloudSharing else { return nil }
        do {
            let record = try await database.record(for: CKRecord.ID(recordName: recordName))
            guard let asset = record["payload"] as? CKAsset,
                  let url = asset.fileURL,
                  let data = try? Data(contentsOf: url)
            else { return nil }

            var route = try JSONDecoder().decode(Route.self, from: data)
            route.shared = true
            route.cloudRecordName = recordName
            route.authorName = record["authorName"] as? String
            route.publishedAt = record.creationDate
            return route
        } catch {
            Log.warn("Could not fetch shared route: \(error.localizedDescription)")
            return nil
        }
    }

    // ── Publishing ────────────────────────────────────────────────────

    enum PublishResult {
        case published(recordName: String)
        case failed(String)
    }

    func publish(_ route: Route, authorName: String, language: Language) async -> PublishResult {
        guard Features.cloudSharing else {
            return .failed(Strings.text(.shareUnavailable, language))
        }
        guard await checkAccount() else {
            return .failed(Strings.text(.shareNoAccount, language))
        }
        isPublishing = true
        defer { isPublishing = false }

        // Strip anything that is about this device rather than about the
        // route. A published route should look the same to everyone who
        // downloads it.
        var payload = route
        payload.shared = nil
        payload.cloudRecordName = nil
        payload.publishedAt = nil
        payload.authorName = nil
        payload.reversed = nil
        payload.baseID = nil

        guard let data = try? JSONEncoder().encode(payload) else {
            return .failed("encode")
        }

        let temporaryURL = FileManager.default.temporaryDirectory
            .appendingPathComponent("\(UUID().uuidString).json")
        do {
            try data.write(to: temporaryURL, options: .atomic)
        } catch {
            return .failed(error.localizedDescription)
        }
        defer { try? FileManager.default.removeItem(at: temporaryURL) }

        let record = CKRecord(recordType: Self.recordType)
        record["routeID"] = route.id as CKRecordValue
        record["title"] = route.name[language] as CKRecordValue
        record["summary"] = String(route.summary[language].prefix(400)) as CKRecordValue
        record["regionName"] = (route.place?.region ?? route.region[language]) as CKRecordValue
        record["countryName"] = (route.place?.country ?? "") as CKRecordValue
        record["countryCode"] = (route.place?.countryCode ?? "") as CKRecordValue
        record["distanceKm"] = Int64(route.distanceKm) as CKRecordValue
        record["highlightCount"] = Int64(route.highlights.count) as CKRecordValue
        record["travelMode"] = route.mode.id as CKRecordValue
        record["language"] = (route.sourceLanguage ?? language).rawValue as CKRecordValue
        record["authorName"] = authorName as CKRecordValue
        record["payload"] = CKAsset(fileURL: temporaryURL)

        do {
            let saved = try await database.save(record)
            await refresh()
            return .published(recordName: saved.recordID.recordName)
        } catch {
            return .failed(Self.friendlyMessage(error))
        }
    }

    /// Takes your own route back out of the library. CloudKit only permits
    /// this for the record's creator, which is exactly the rule we want.
    func withdraw(recordName: String) async -> Bool {
        guard Features.cloudSharing else { return false }
        do {
            _ = try await database.deleteRecord(withID: CKRecord.ID(recordName: recordName))
            listings.removeAll { $0.id == recordName }
            return true
        } catch {
            Log.warn("Could not withdraw: \(error.localizedDescription)")
            return false
        }
    }

    /// Flags someone else's route. Reports are their own records, because
    /// the public database rightly will not let one user write to another
    /// user's record.
    func report(recordName: String, reason: String) async {
        guard Features.cloudSharing else { return }
        let record = CKRecord(recordType: Self.reportRecordType)
        record["targetRecordName"] = recordName as CKRecordValue
        record["reason"] = String(reason.prefix(500)) as CKRecordValue
        _ = try? await database.save(record)
    }

    // ── Errors ────────────────────────────────────────────────────────

    /// An error a person can act on, rather than one Apple can.
    ///
    /// `sortAlreadyRuledOut` marks the second attempt: by then we know the
    /// sort index is not what is missing, so the remaining explanation is
    /// the queryable one — and naming which index, and where, is the
    /// difference between a dead end and a two-minute fix.
    static func friendlyMessage(_ error: Error, sortAlreadyRuledOut: Bool = false) -> String {
        guard let ckError = error as? CKError else { return error.localizedDescription }
        switch ckError.code {
        case .networkUnavailable, .networkFailure:
            return "Geen verbinding."
        case .notAuthenticated:
            return "Niet ingelogd bij iCloud."
        case .quotaExceeded:
            return "iCloud-opslag vol."
        case .unknownItem:
            // The usual cause on a fresh container: the record type does
            // not exist yet because nobody has published anything.
            return "Nog geen gedeelde routes."
        case .invalidArguments where sortAlreadyRuledOut:
            return "CloudKit geeft deze lijst niet zolang er geen index op staat.\n\n"
                + "Ga naar icloud.developer.apple.com/dashboard → je container → "
                + "Schema → Indexes → SharedRoute, en zet recordName op QUERYABLE. "
                + "Voeg createdTimestamp als SORTABLE toe als je de nieuwste routes "
                + "bovenaan wilt."
        case .invalidArguments:
            return "De gedeelde bibliotheek is nog niet ingericht (index ontbreekt in CloudKit)."
        case .serverRejectedRequest:
            return "CloudKit weigerde het verzoek. Staat het schema al in Production?"
        default:
            return ckError.localizedDescription
        }
    }
}
