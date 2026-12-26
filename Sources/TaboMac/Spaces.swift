import ApplicationServices

/// Which Spaces (desktops and full screen apps) a window is on. Apple has no
/// public call for this. Read only, and nil if macOS ever drops the call.
enum Spaces {
    /// False for windows that exist but are not open, which many apps keep around.
    static func isOnAny(_ id: CGWindowID) -> Bool? {
        guard let calls else { return nil }
        let everySpace: Int32 = 7   // current, other and full screen
        guard let list = calls.copy(calls.connection(), everySpace, [NSNumber(value: id)] as CFArray) else { return nil }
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
