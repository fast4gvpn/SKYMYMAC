import Foundation

/// Uniform lifecycle protocol for SkyMac feature modules.
/// Makes adding, updating, or toggling modules clean and predictable.
@MainActor
public protocol SkyModule: AnyObject {
    var moduleID: String { get }
    func start()
    func stop()
    func setPopoverVisible(_ visible: Bool)
}

public extension SkyModule {
    func setPopoverVisible(_ visible: Bool) {}
}
