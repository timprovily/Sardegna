import Foundation
import Combine
import CloudKit

/// Who is using the shared library, and who is no longer welcome in it.
///
/// **There is already a login.** Nothing reaches the public database without
/// an iCloud account, and every record carries `creatorUserRecordID` — an
/// identifier that is stable for one Apple ID in this one container, that the
/// app cannot forge and the user cannot edit. Bolting Sign in with Apple on
/// top of that would add a second identity for the same person: a name and an
/// email address, but the *same Apple ID underneath*, so it would not make a
/// ban any harder to evade. What it would add is an account to delete, a
/// relay address to handle, and a privacy policy to write.
///
/// So this uses the identity that is already there, and adds the two things
/// that were genuinely missing: a record of who is out there, and a flag that
/// takes someone out of everyone's library rather than only your own.
///
/// What it is honest about: the flag is enforced by the app, not by the
/// server. CloudKit's public database cannot express "this account may no
/// longer write" without a server in front of it. A blocked publisher is
/// hidden from every copy of the real app, and their existing routes can be
/// deleted outright from the dashboard — which is the part that actually
/// removes the content.
@MainActor
final class PublisherDirectory: ObservableObject {

    static let recordType = "Publisher"

    struct Entry: Identifiable, Hashable {
        /// The CloudKit user record name. Opaque, stable, and not typed in
        /// by anyone.
        var id: String
        var displayName: String
        var routeCount: Int
        var firstSeen: Date
        var blocked: Bool
    }

    enum Membership: Equatable {
        case unknown
        /// Not signed in to iCloud on this device.
        case signedOut
        /// Signed in, but has not chosen a name yet.
        case needsName
        case member(String)
        /// Barred by the person who runs the library.
        case blocked
        case failed(String)

        var canUseLibrary: Bool {
            if case .member = self { return true }
            return false
        }
    }

    @Published private(set) var membership: Membership = .unknown
    /// Publishers the moderator has taken out of circulation. Their routes
    /// are hidden from the list for everyone.
    @Published private(set) var blockedIDs: Set<String> = []

    private let container: CKContainer?
    private var database: CKDatabase? { container?.publicCloudDatabase }
    /// Published, because Instellingen shows it and the moderation screen
    /// only appears once it is known.
    @Published private(set) var myRecordName: String?

    init(containerIdentifier: String? = nil) {
        guard Features.cloudSharing else {
            container = nil
            return
        }
        container = containerIdentifier.map(CKContainer.init(identifier:)) ?? .default()
    }

    // ── Signing in ────────────────────────────────────────────────────

    /// Learns your account id without asking you for anything.
    ///
    /// Instellingen uses it so the id is there to copy — into
    /// `Features.moderatorRecordName`, or into a message about a route
    /// someone reported.
    func identify() async {
        guard Features.cloudSharing, let container, myRecordName == nil else { return }
        guard (try? await container.accountStatus()) == .available else { return }
        myRecordName = try? await container.userRecordID().recordName
    }

    /// Establishes who you are and makes sure the library knows it.
    ///
    /// Called before the library opens and before anything is published —
    /// the two moments the user asked to be gated.
    @discardableResult
    func signIn(displayName: String, language: Language) async -> Membership {
        guard Features.cloudSharing, let container, let database else {
            membership = .failed(Strings.text(.shareUnavailable, language))
            return membership
        }

        do {
            guard try await container.accountStatus() == .available else {
                membership = .signedOut
                return membership
            }
        } catch {
            membership = .failed(error.localizedDescription)
            return membership
        }

        // Learned before the name is checked, so that Instellingen can show
        // it even to someone who has not signed in yet — the id is what you
        // quote when you report or bar an account.
        if myRecordName == nil {
            myRecordName = try? await container.userRecordID().recordName
        }

        let trimmed = displayName.trimmingCharacters(in: .whitespacesAndNewlines)
        guard trimmed.count >= 2 else {
            membership = .needsName
            return membership
        }

        do {
            let userID = try await container.userRecordID()
            myRecordName = userID.recordName

            // The publisher record is keyed on the user id itself, so there
            // is exactly one per person and no way to end up with two.
            let recordID = CKRecord.ID(recordName: userID.recordName)
            let record: CKRecord
            if let existing = try? await database.record(for: recordID) {
                record = existing
            } else {
                record = CKRecord(recordType: Self.recordType, recordID: recordID)
            }

            if (record["blocked"] as? Int64 ?? 0) == 1 {
                membership = .blocked
                return membership
            }

            record["displayName"] = trimmed as CKRecordValue
            record["lastSeen"] = Date() as CKRecordValue
            // Written explicitly, even though zero is the default, so the
            // field exists in the schema from the first sign-in. CloudKit
            // creates fields from the records it is given, and a query on a
            // field nobody has ever written is simply refused.
            if record["blocked"] == nil {
                record["blocked"] = Int64(0) as CKRecordValue
            }
            if record["routeCount"] == nil {
                record["routeCount"] = Int64(0) as CKRecordValue
            }
            _ = try? await database.save(record)

            membership = .member(trimmed)
            await refreshBlocked()
            return membership
        } catch {
            membership = .failed(CloudRouteService.friendlyMessage(error))
            return membership
        }
    }

    /// Counts one more route against your name, so the moderator's list
    /// shows who is actually contributing.
    func recordPublication() async {
        guard let database, let myRecordName else { return }
        let recordID = CKRecord.ID(recordName: myRecordName)
        guard let record = try? await database.record(for: recordID) else { return }
        let previous = (record["routeCount"] as? Int64) ?? 0
        record["routeCount"] = (previous + 1) as CKRecordValue
        _ = try? await database.save(record)
    }

    // ── Who is barred ─────────────────────────────────────────────────

    /// Fetches the barred publishers so their routes can be left out of the
    /// list.
    ///
    /// Only the barred ones, deliberately: the whole directory is readable
    /// by anyone — it is a public database — but there is no reason for the
    /// app to pull down a roster of everyone who uses it just to hide two
    /// people.
    func refreshBlocked() async {
        guard let database else { return }
        let query = CKQuery(
            recordType: Self.recordType,
            predicate: NSPredicate(format: "blocked == 1")
        )
        guard let (matches, _) = try? await database.records(
            matching: query, desiredKeys: [], resultsLimit: 200
        ) else {
            // Usually the missing index on `blocked`. Local blocking still
            // works; the moderator's flag simply has no effect until the
            // index exists.
            Log.warn("Could not read the blocked list — is `blocked` QUERYABLE?")
            return
        }
        blockedIDs = Set(matches.map { $0.0.recordName })
    }

    func isBlocked(_ creatorRecordName: String?) -> Bool {
        guard let creatorRecordName else { return false }
        return blockedIDs.contains(creatorRecordName)
    }

    // ── The moderator's side ──────────────────────────────────────────

    /// True only on the phone whose account id is written into
    /// `Features.moderatorRecordName`.
    var isModerator: Bool {
        guard !Features.moderatorRecordName.isEmpty, let myRecordName else { return false }
        return myRecordName == Features.moderatorRecordName
    }

    /// Everyone who has ever opened the shared library, newest first.
    ///
    /// Fetched on demand rather than kept in memory: this is a screen one
    /// person opens occasionally, not something the app needs to know.
    enum Roster {
        case ok([Entry])
        case failed(String)
    }

    func allPublishers(language: Language) async -> Roster {
        guard let database else { return .failed(Strings.text(.shareUnavailable, language)) }
        let query = CKQuery(
            recordType: Self.recordType,
            predicate: NSPredicate(value: true)
        )
        do {
            let (matches, _) = try await database.records(
                matching: query, resultsLimit: 400
            )
            let entries: [Entry] = matches.compactMap { recordID, result in
                guard let record = try? result.get() else { return nil }
                return Entry(
                    id: recordID.recordName,
                    displayName: record["displayName"] as? String ?? "—",
                    routeCount: Int(record["routeCount"] as? Int64 ?? 0),
                    firstSeen: record.creationDate ?? .distantPast,
                    blocked: (record["blocked"] as? Int64 ?? 0) == 1
                )
            }
            return .ok(entries.sorted { $0.firstSeen > $1.firstSeen })
        } catch {
            return .failed(CloudRouteService.friendlyMessage(error))
        }
    }

    /// Bars someone, or lets them back in.
    ///
    /// What this does and does not do, plainly: it hides everything they
    /// have published from every copy of the app, and it stops their own
    /// copy at the door. It cannot stop the account from writing to
    /// CloudKit, because a public database has no rule for that — only a
    /// server in front of it would. To remove the content itself rather
    /// than hide it, delete their SharedRoute records in the CloudKit
    /// Console; that part is final.
    @discardableResult
    func setBlocked(_ recordName: String, blocked: Bool) async -> Bool {
        guard let database else { return false }
        let recordID = CKRecord.ID(recordName: recordName)
        guard let record = try? await database.record(for: recordID) else { return false }
        record["blocked"] = Int64(blocked ? 1 : 0) as CKRecordValue
        guard (try? await database.save(record)) != nil else { return false }
        if blocked {
            blockedIDs.insert(recordName)
        } else {
            blockedIDs.remove(recordName)
        }
        return true
    }
}
