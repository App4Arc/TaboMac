import Foundation

/// Where the app was opened from.
public enum LaunchPlace: Equatable, Sendable {
    case applications
    /// A disk image, the Downloads folder, or the hidden folder macOS runs new
    /// downloads from. TaboMac offers to install itself from there.
    case temporary
    case other

    public init(path: String, home: String) {
        if path.hasPrefix("/Applications/") || path.hasPrefix(home + "/Applications/") {
            self = .applications
        } else if path.hasPrefix("/Volumes/") || path.contains("/AppTranslocation/") || path.hasPrefix(home + "/Downloads/") {
            self = .temporary
        } else {
            self = .other
        }
    }
}

public struct AppVersion: Comparable, Sendable {
    public let version: String, build: String
    public init(version: String, build: String) { self.version = version; self.build = build }

    public static func < (a: AppVersion, b: AppVersion) -> Bool {
        switch a.version.compare(b.version, options: .numeric) {
        case .orderedAscending: return true
        case .orderedDescending: return false
        case .orderedSame: return a.build.compare(b.build, options: .numeric) == .orderedAscending
        }
    }
}

/// What installing would do.
public enum InstallPlan: Equatable, Sendable {
    case install, update, reinstall
    /// The installed one is newer.
    case goBack

    public init(own: AppVersion, installed: AppVersion?) {
        guard let installed else { self = .install; return }
        self = installed < own ? .update : own < installed ? .goBack : .reinstall
    }
}

/// Opening at login is turned on once, the first time the app runs from
/// Applications. After that it is the user's choice.
public enum StartAtLogin {
    public enum Status: Sendable { case on, off, needsApproval }

    public static func shouldTurnOn(wasDone: Bool, place: LaunchPlace, status: Status) -> Bool {
        !wasDone && place == .applications && status == .off
    }
}

/// Which of two copies of the app keeps running. Two would both catch the
/// shortcut, and macOS may open an old copy that is still somewhere on the disk.
public enum CopyPlan: Equatable, Sendable {
    case keepOwn, keepOther

    /// The newer version. Of two equal ones, the one opened last.
    public init(own: AppVersion, other: AppVersion, ownIsLater: Bool) {
        self = own < other || (!(other < own) && !ownIsLater) ? .keepOther : .keepOwn
    }
}
