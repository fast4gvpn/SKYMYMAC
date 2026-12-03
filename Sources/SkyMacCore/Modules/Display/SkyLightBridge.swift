import Foundation
import CoreGraphics

private typealias SLSConfigureDisplayEnabledFn = @convention(c) (CGDisplayConfigRef?, CGDirectDisplayID, Bool) -> CGError
private typealias SLSGetDisplayListFn = @convention(c) (UInt32, UnsafeMutablePointer<CGDirectDisplayID>?, UnsafeMutablePointer<UInt32>?) -> CGError
private typealias SLSSetDisplayRotationFn = @convention(c) (CGDirectDisplayID, Int32) -> CGError

private let skyLightHandle: UnsafeMutableRawPointer? = {
    dlopen("/System/Library/PrivateFrameworks/SkyLight.framework/SkyLight", RTLD_NOW)
}()

private let slsConfigureDisplayEnabledPtr: SLSConfigureDisplayEnabledFn? = {
    guard let handle = skyLightHandle, let sym = dlsym(handle, "SLSConfigureDisplayEnabled") else { return nil }
    return unsafeBitCast(sym, to: SLSConfigureDisplayEnabledFn.self)
}()

private let slsGetDisplayListPtr: SLSGetDisplayListFn? = {
    guard let handle = skyLightHandle, let sym = dlsym(handle, "SLSGetDisplayList") else { return nil }
    return unsafeBitCast(sym, to: SLSGetDisplayListFn.self)
}()

private let slsSetDisplayRotationPtr: SLSSetDisplayRotationFn? = {
    guard let handle = skyLightHandle, let sym = dlsym(handle, "SLSSetDisplayRotation") else { return nil }
    return unsafeBitCast(sym, to: SLSSetDisplayRotationFn.self)
}()

public func SkySLSConfigureDisplayEnabled(_ config: CGDisplayConfigRef?, _ display: CGDirectDisplayID, _ enabled: Bool) -> CGError {
    if let fn = slsConfigureDisplayEnabledPtr {
        return fn(config, display, enabled)
    }
    return .failure
}

public func SkySLSGetDisplayList(_ maxDisplays: UInt32, _ displays: UnsafeMutablePointer<CGDirectDisplayID>?, _ count: UnsafeMutablePointer<UInt32>?) -> CGError {
    if let fn = slsGetDisplayListPtr {
        return fn(maxDisplays, displays, count)
    }
    return CGGetOnlineDisplayList(maxDisplays, displays, count)
}

public func SkySLSSetDisplayRotation(_ display: CGDirectDisplayID, _ degrees: Int32) -> CGError {
    if let fn = slsSetDisplayRotationPtr {
        return fn(display, degrees)
    }
    return .failure
}
