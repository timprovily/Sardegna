import Foundation

/// The one switch in the app that depends on what kind of Apple account you
/// have rather than on what you want.
enum Features {

    /// Whether the shared-routes library is switched on.
    ///
    /// Sharing runs on CloudKit, and CloudKit is one of the capabilities
    /// Apple reserves for the paid Developer Program. A free "Personal
    /// Team" cannot sign an app that asks for the iCloud entitlement at
    /// all — Xcode refuses before it ever gets to compiling.
    ///
    /// So this answers itself, by reading the signature the app was built
    /// with: if the build carries an iCloud container, sharing is on; if it
    /// does not, sharing is off and the library explains why. Add the
    /// capability in Xcode and it turns on by itself; remove it and it turns
    /// off. There is no flag to remember, which matters because forgetting
    /// it after replacing the source files would silently break sharing with
    /// no error to go on.
    static let cloudSharing: Bool = {
        if let entitlements = signingEntitlements() {
            let containers = entitlements["com.apple.developer.icloud-container-identifiers"] as? [String]
            return !(containers ?? []).isEmpty
        }
        // No profile to read — a simulator build, or a stripped bundle.
        // Fall back to the manual answer below.
        return manualFallback
    }()

    /// Who may see the user list and bar people from the library.
    ///
    /// Put your own CloudKit user id here and the app grows a moderation
    /// screen — for you only, on your phone. Everyone else's copy carries
    /// the same line and never matches it, because the id is CloudKit's own
    /// per-account identifier and cannot be typed in or spoofed.
    ///
    /// Your id is printed in Instellingen → Over, under "Account-ID", the
    /// first time you open the shared library. Copy it in here, rebuild, and
    /// the screen appears.
    ///
    /// Leaving it empty is fine: moderation then happens in the CloudKit
    /// Console instead, which can do everything this screen can.
    static let moderatorRecordName = "_a7e03fae2072cbf45e4de1388f09b7c4"

    /// Used only when the signature cannot be read. Left off, because the
    /// state it cannot detect is also the state where turning CloudKit on
    /// would crash: `CKContainer` answers a missing entitlement with an
    /// exception, not an error.
    private static let manualFallback = false

    /// The entitlements the app was actually signed with.
    ///
    /// Every development and ad-hoc build carries its provisioning profile
    /// inside the bundle. It is a CMS-signed blob with a plain XML property
    /// list somewhere in the middle, so the entitlements can be read out by
    /// finding that plist and parsing it — no private API, nothing but a
    /// file in our own bundle.
    private static func signingEntitlements() -> [String: Any]? {
        guard let url = Bundle.main.url(forResource: "embedded", withExtension: "mobileprovision"),
              let data = try? Data(contentsOf: url),
              // Latin-1 rather than UTF-8: the blob is mostly binary, and
              // UTF-8 decoding of arbitrary bytes fails outright where
              // Latin-1 maps every byte to something.
              let text = String(data: data, encoding: .isoLatin1),
              let start = text.range(of: "<?xml"),
              let end = text.range(of: "</plist>")
        else { return nil }

        let plistText = String(text[start.lowerBound..<end.upperBound])
        guard let plistData = plistText.data(using: .isoLatin1),
              let plist = try? PropertyListSerialization.propertyList(
                  from: plistData, options: [], format: nil
              ) as? [String: Any]
        else { return nil }

        return plist["Entitlements"] as? [String: Any]
    }
}
