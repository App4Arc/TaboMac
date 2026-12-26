import AppKit
import ImageIO
import TaboCore

/// Shows and controls what Spotify or Apple Music is playing, through their own
/// AppleScript commands. Only for an app that is already running, and only
/// while its Dock panel is open. The scripts are fixed: nothing from outside
/// ever becomes part of one.
enum MusicApp: String, CaseIterable, Sendable {
    case spotify = "com.spotify.client"
    case appleMusic = "com.apple.Music"

    var name: String { self == .spotify ? "Spotify" : "Music" }

    enum Command: String { case previous = "previous track", playPause = "playpause", next = "next track" }

    /// The running check comes first, because `tell` would open the app. The
    /// time limit keeps a frozen app from holding things up for long.
    private func script(_ body: String) -> String {
        """
        if application id "\(rawValue)" is running then
            with timeout of 2 seconds
                tell application id "\(rawValue)"
                    \(body)
                end tell
            end timeout
        end if
        """
    }

    var readScript: String {
        script("""
        if player state is stopped then return {"stopped"}
                    set isOn to "paused"
                    if player state is playing then set isOn to "playing"
                    return {isOn, name of current track, artist of current track}
        """)
    }

    func script(for command: Command) -> String { script(command.rawValue) }

    /// Spotify only offers a web address for its artwork, and TaboMac never
    /// uses the network, so its icon stands in.
    var artworkScript: String? {
        self == .appleMusic ? script("return raw data of artwork 1 of current track") : nil
    }
}

struct NowPlaying: Equatable, Sendable {
    var isPlaying: Bool
    var track: String
    var artist: String

    /// Nil when nothing is loaded.
    init?(_ answer: NSAppleEventDescriptor) {
        guard answer.numberOfItems >= 3, let state = answer.atIndex(1)?.stringValue, let track = answer.atIndex(2)?.stringValue
        else { return nil }
        self.init(isPlaying: state == "playing", track: Limits.text(track), artist: Limits.text(answer.atIndex(3)?.stringValue ?? ""))
    }

    init(isPlaying: Bool, track: String, artist: String) {
        self.isPlaying = isPlaying; self.track = track; self.artist = artist
    }
}

/// The picture inside a music file can come from anywhere, so only ordinary
/// picture formats of a sensible size are read, and only as a small copy.
enum Artwork {
    static func image(_ data: Data) -> NSImage? {
        guard data.count < 30_000_000, let source = CGImageSourceCreateWithData(data as CFData, nil),
              let type = CGImageSourceGetType(source) as String?, ["public.jpeg", "public.png"].contains(type),
              let image = CGImageSourceCreateThumbnailAtIndex(source, 0, [
                  kCGImageSourceCreateThumbnailFromImageAlways: true, kCGImageSourceThumbnailMaxPixelSize: 144
              ] as CFDictionary) else { return nil }
        return NSImage(cgImage: image, size: .zero)
    }
}

/// Runs the scripts one after another, away from the main thread, because the
/// other app may take its time.
final class ScriptRunner: @unchecked Sendable {
    static let shared = ScriptRunner()
    private let queue = DispatchQueue(label: "com.tabomac.scripts", qos: .userInitiated)
    private var compiled: [String: NSAppleScript] = [:]   // used on `queue` only

    func run(_ source: String) async -> NSAppleEventDescriptor? {
        await withCheckedContinuation { continuation in
            queue.async { [self] in
                let script = compiled[source] ?? NSAppleScript(source: source)
                compiled[source] = script
                var error: NSDictionary?
                let answer = script?.executeAndReturnError(&error)
                nonisolated(unsafe) let result = error == nil ? answer : nil
                continuation.resume(returning: result)
            }
        }
    }
}

/// The permission to control one music app.
enum MusicAccess {
    enum State: Equatable, Sendable { case allowed, notAsked, denied, notRunning }

    /// With `ask`, macOS shows its question, and this waits for the answer.
    static func check(_ app: MusicApp, ask: Bool = false) async -> State {
        await withCheckedContinuation { continuation in
            DispatchQueue.global(qos: .userInitiated).async {
                let target = NSAppleEventDescriptor(bundleIdentifier: app.rawValue)
                let status = withExtendedLifetime(target) {
                    AEDeterminePermissionToAutomateTarget(target.aeDesc, typeWildCard, typeWildCard, ask)
                }
                switch Int(status) {
                case 0: continuation.resume(returning: .allowed)
                case Int(errAEEventNotPermitted): continuation.resume(returning: .denied)
                case Int(procNotFound): continuation.resume(returning: .notRunning)
                default: continuation.resume(returning: .notAsked)
                }
            }
        }
    }
}
