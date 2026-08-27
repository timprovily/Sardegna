import Foundation
import AVFoundation

/// The single biggest thing a native app can do that the web version could
/// not.
///
/// In Safari, iOS treats speech from a web page as media: starting it
/// *pauses* whatever you were listening to, and the music comes back only
/// when the page falls silent. There was no way around it from inside a
/// browser. Here the session is declared as spoken audio that ducks
/// others, which is the same arrangement Apple Maps uses — Spotify, Apple
/// Music, a podcast or the radio all dip under the guide and come straight
/// back up afterwards.
///
/// The session is activated for the duration of an utterance and released
/// with `notifyOthersOnDeactivation` when the queue empties, which is what
/// tells the other app to return to full volume.
@MainActor
final class AudioSession {

    static let shared = AudioSession()

    private let session = AVAudioSession.sharedInstance()
    private var configured = false
    private var active = false

    /// Whether other audio should be ducked. Set from settings; changing
    /// it takes effect on the next activation.
    var duckOthers = true

    private init() {}

    /// Sets the category. Safe to call repeatedly; only the first call and
    /// any call that changes the options does real work.
    func configure() {
        // No Bluetooth options here, deliberately.
        //
        // `.allowBluetoothA2DP` is already implied by `.playback`, so the
        // guide reaches the car stereo in stereo without asking. Its
        // sibling `.allowBluetooth` asks for the *hands-free* profile
        // instead — mono, telephone bandwidth — and once a car negotiates
        // that route, your music goes down the same pipe and sounds like a
        // phone call. That option also became `.allowBluetoothHFP` in
        // iOS 26, so leaving it out sidesteps the rename as well.
        let options: AVAudioSession.CategoryOptions = duckOthers
            ? [.duckOthers]
            : [.mixWithOthers]

        do {
            try session.setCategory(.playback, mode: .spokenAudio, options: options)
            configured = true
        } catch {
            // A category we cannot set is not fatal — speech will still
            // come out, it just may not mix the way we asked.
            Log.warn("Audio session category refused: \(error.localizedDescription)")
        }
    }

    func activate() {
        if !configured { configure() }
        guard !active else { return }
        do {
            try session.setActive(true)
            active = true
        } catch {
            Log.warn("Audio session would not activate: \(error.localizedDescription)")
        }
    }

    /// Releases the session so the music you were listening to comes back
    /// to full volume. Called when the speech queue runs dry, not after
    /// every utterance — deactivating between two sentences would make the
    /// music pump up and down.
    func deactivate() {
        guard active else { return }
        active = false
        do {
            try session.setActive(false, options: .notifyOthersOnDeactivation)
        } catch {
            // Happens if something else grabbed the session first. The
            // other app comes back on its own; nothing to do here.
        }
    }

    /// Re-applies the category after the ducking preference changes.
    func applyDucking(_ enabled: Bool) {
        guard duckOthers != enabled else { return }
        duckOthers = enabled
        configured = false
        configure()
    }
}

/// Console logging that stays out of the way in a release build.
enum Log {
    static func warn(_ message: String) {
        #if DEBUG
        print("[Sardegna] \(message)")
        #endif
    }
}
