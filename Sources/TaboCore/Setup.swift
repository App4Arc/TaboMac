import Foundation

/// Where the app was opened from.
public enum LaunchPlace: Equatable, Sendable {
    case applications
    /// A disk image, the Downloads folder, or the hidden folder macOS runs new
    /// downloads from. TaboMac offers to install itself from there.
    case temporary
    case other

    public init(path: String, home: String) {
        // The one on the disk image is called "Install TaboMac". It stays the
        // installer wherever it is dragged.
        if path.split(separator: "/").last?.hasPrefix("Install ") == true {
            self = .temporary
        } else if path.hasPrefix("/Applications/") || path.hasPrefix(home + "/Applications/") {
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

    /// The build number decides, as it only ever goes up. The version is just the
    /// name people see: 1.0.0 (16) is newer than the test version 1.1.1 (15).
    public static func < (a: AppVersion, b: AppVersion) -> Bool {
        a.build.compare(b.build, options: .numeric) == .orderedAscending
    }
    public static func == (a: AppVersion, b: AppVersion) -> Bool {
        a.build.compare(b.build, options: .numeric) == .orderedSame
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

/// The pages of the setup assistant.
public enum SetupStep: Int, CaseIterable, Sendable {
    case welcome, options, install, done

    public var title: String {
        switch self {
        case .welcome: "Introduction"
        case .options: "Location & Options"
        case .install: "Installation"
        case .done: "Summary"
        }
    }

    /// Going back is possible until the installation starts.
    public func canJump(to target: SetupStep) -> Bool {
        target.rawValue < rawValue && self == .options
    }
}

public enum SetupTaskState: Sendable { case pending, running, done, failed }

public enum SetupProgress {
    /// From 0 to 1. A running task counts for half.
    public static func of(_ tasks: [SetupTaskState]) -> Double {
        guard !tasks.isEmpty else { return 0 }
        return tasks.reduce(0) { $0 + ($1 == .done ? 1 : $1 == .running ? 0.5 : 0) } / Double(tasks.count)
    }
}

/// The disk image an installer came from, if ejecting it is safe to ask for.
public enum InstallDisk {
    public static func path(of installer: String) -> String? {
        let parts = installer.split(separator: "/")
        guard parts.count == 3, parts[0] == "Volumes" else { return nil }
        return "/Volumes/" + parts[1]
    }
}
