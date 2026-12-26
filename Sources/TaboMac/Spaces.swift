import ApplicationServices

/// Which Spaces (desktops and full screen apps) a window is on. Apple has no
/// public call for this. Read only, and nil if macOS ever drops the call.
enum Spaces {
    /// False for windows that exist but are not open, which many apps keep around.
    static func isOnAny(_ id: CGWindowID) -> Bool? { isOn(7, id) }

    /// Whether it belongs to a Space that is showing now, even if it can't be seen.
    static func isOnCurrent(_ id: CGWindowID) -> Bool? { isOn(5, id) }

    /// The full screen Space a window is on. Nil if it is on none, or on several.
    static func fullScreen(of id: CGWindowID) -> UInt64? {
        guard let calls, let type = spaceType,
              let list = calls.copy(calls.connection(), 7, [NSNumber(value: id)] as CFArray)?.takeRetainedValue() as? [UInt64],
              list.count == 1, type(calls.connection(), list[0]) == 4 else { return nil }
        return list[0]
    }

    private typealias SpaceType = @convention(c) (Int32, UInt64) -> Int32
    private static let spaceType: SpaceType? = dlsym(UnsafeMutableRawPointer(bitPattern: -2), "CGSSpaceGetType")
        .map { unsafeBitCast($0, to: SpaceType.self) }

    private static func isOn(_ spaces: Int32, _ id: CGWindowID) -> Bool? {
        guard let calls else { return nil }
        guard let list = calls.copy(calls.connection(), spaces, [NSNumber(value: id)] as CFArray) else { return nil }
        return CFArrayGetCount(list.takeRetainedValue()) > 0
    }

    private typealias Connection = @convention(c) () -> Int32
    private typealias CopySpaces = @convention(c) (Int32, Int32, CFArray) -> Unmanaged<CFArray>?
    private static let calls: (connection: Connection, copy: CopySpaces)? = {
        let anyLibrary = UnsafeMutableRawPointer(bitPattern: -2)   // RTLD_DEFAULT
        guard let connection = dlsym(anyLibrary, "CGSMainConnectionID"),
              let copy = dlsym(anyLibrary, "CGSCopySpacesForWindows") else { return nil }
        return (unsafeBitCast(connection, to: Connection.self), unsafeBitCast(copy, to: CopySpaces.self))
    }()
}
