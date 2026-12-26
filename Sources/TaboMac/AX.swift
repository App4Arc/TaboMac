import ApplicationServices
import TaboCore

/// Small helpers around the Accessibility C API. Calls can wait on the other
/// app, so use them off the main thread.
extension AXUIElement {
    static func app(_ pid: pid_t) -> AXUIElement {
        let element = AXUIElementCreateApplication(pid)
        AXUIElementSetMessagingTimeout(element, 0.4)   // don't wait long for a frozen app
        return element
    }

    func value(_ attribute: String) -> (error: AXError, value: CFTypeRef?) {
        var value: CFTypeRef?
        let error = AXUIElementCopyAttributeValue(self, attribute as CFString, &value)
        return (error, value)
    }

    func string(_ attribute: String) -> String? { value(attribute).value as? String }
    func bool(_ attribute: String) -> Bool { value(attribute).value as? Bool ?? false }

    func element(_ attribute: String) -> AXUIElement? {
        guard let v = value(attribute).value, CFGetTypeID(v) == AXUIElementGetTypeID() else { return nil }
        return (v as! AXUIElement)
    }

    func elements(_ attribute: String) -> [AXUIElement] { value(attribute).value as? [AXUIElement] ?? [] }

    /// Position and size, counted from the top left of the first screen.
    var frame: CGRect? {
        guard let p = value(kAXPositionAttribute).value, CFGetTypeID(p) == AXValueGetTypeID(),
              let s = value(kAXSizeAttribute).value, CFGetTypeID(s) == AXValueGetTypeID() else { return nil }
        var origin = CGPoint.zero, size = CGSize.zero
        guard AXValueGetValue(p as! AXValue, .cgPoint, &origin), AXValueGetValue(s as! AXValue, .cgSize, &size) else { return nil }
        return CGRect(origin: origin, size: size)
    }

    @discardableResult
    func set(_ attribute: String, _ flag: Bool) -> Bool {
        AXUIElementSetAttributeValue(self, attribute as CFString, flag ? kCFBooleanTrue : kCFBooleanFalse) == .success
    }

    @discardableResult
    func set(_ attribute: String, _ point: CGPoint) -> Bool {
        var point = point
        guard let value = AXValueCreate(.cgPoint, &point) else { return false }
        return AXUIElementSetAttributeValue(self, attribute as CFString, value) == .success
    }

    @discardableResult
    func set(_ attribute: String, _ size: CGSize) -> Bool {
        var size = size
        guard let value = AXValueCreate(.cgSize, &size) else { return false }
        return AXUIElementSetAttributeValue(self, attribute as CFString, value) == .success
    }

    func isSettable(_ attribute: String) -> Bool {
        var settable: DarwinBoolean = false
        return AXUIElementIsAttributeSettable(self, attribute as CFString, &settable) == .success && settable.boolValue
    }

    @discardableResult
    func perform(_ action: String) -> Bool {
        AXUIElementPerformAction(self, action as CFString) == .success
    }

    /// The window number the rest of macOS uses. Apple has no public call for
    /// this. Other window tools use the same one.
    var windowID: CGWindowID? {
        guard let getWindow = Self.getWindow else { return nil }
        var id: CGWindowID = 0
        return getWindow(self, &id) == .success && id != 0 ? id : nil
    }

    /// An app's element by its internal number. This reaches windows on other
    /// Spaces, which apps leave out of their window list. Undocumented too.
    static func numbered(_ number: UInt64, in pid: pid_t) -> AXUIElement? {
        guard let create = createWithToken else { return nil }
        return create(RemoteToken.data(pid: pid, number: number) as CFData)?.takeRetainedValue()
    }

    private typealias CreateWithToken = @convention(c) (CFData) -> Unmanaged<AXUIElement>?
    private static let createWithToken: CreateWithToken? = {
        let anyLibrary = UnsafeMutableRawPointer(bitPattern: -2)   // RTLD_DEFAULT
        guard let symbol = dlsym(anyLibrary, "_AXUIElementCreateWithRemoteToken") else { return nil }
        return unsafeBitCast(symbol, to: CreateWithToken.self)
    }()

    private typealias GetWindow = @convention(c) (AXUIElement, UnsafeMutablePointer<CGWindowID>) -> AXError
    private static let getWindow: GetWindow? = {
        let anyLibrary = UnsafeMutableRawPointer(bitPattern: -2)   // RTLD_DEFAULT
        guard let symbol = dlsym(anyLibrary, "_AXUIElementGetWindow") else { return nil }
        return unsafeBitCast(symbol, to: GetWindow.self)
    }()
}
