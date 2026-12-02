import AppKit
@preconcurrency import ApplicationServices
import CoreGraphics
import Foundation

// MARK: - Private SkyLight / CoreGraphics / ApplicationServices Declarations

@_silgen_name("CGSMainConnectionID")
private func _CGSMainConnectionID() -> Int32

@_silgen_name("CGSCopyManagedDisplaySpaces")
private func _CGSCopyManagedDisplaySpaces(_ cid: Int32) -> CFArray?

@_silgen_name("CGSManagedDisplaySetCurrentSpace")
private func _CGSManagedDisplaySetCurrentSpace(_ cid: Int32, _ display: CFString, _ space: UInt64)

@_silgen_name("CGSGetActiveSpace")
private func _CGSGetActiveSpace(_ cid: Int32) -> UInt64

@_silgen_name("CGSCopySpacesForWindows")
private func _CGSCopySpacesForWindows(_ cid: Int32, _ mask: Int32, _ windowIDs: CFArray) -> CFArray?

@_silgen_name("GetProcessForPID")
private func _GetProcessForPID(_ pid: pid_t, _ psn: UnsafeMutablePointer<ProcessSerialNumber>) -> OSStatus

@_silgen_name("_AXUIElementGetWindow")
private func _AXUIElementGetWindow(_ element: AXUIElement, _ wid: UnsafeMutablePointer<CGWindowID>) -> AXError

@_silgen_name("_AXUIElementCreateWithRemoteToken")
private func _AXUIElementCreateWithRemoteToken(_ data: CFData) -> Unmanaged<AXUIElement>?

private typealias SLPSSetFrontProcessWithOptionsFn = @convention(c) (
    UnsafeMutablePointer<ProcessSerialNumber>,
    UInt32,
    UInt32
) -> CGError

private typealias SLPSPostEventRecordToFn = @convention(c) (
    UnsafeMutablePointer<ProcessSerialNumber>,
    UnsafeMutablePointer<UInt8>
) -> CGError

enum SkyLightBridge {
    private static var remoteElementCache: [UInt32: AXUIElement] = [:]
    private static var failedProbeWindowIDs: Set<UInt32> = []

    private static let skyLightHandle: UnsafeMutableRawPointer? = dlopen(
        "/System/Library/PrivateFrameworks/SkyLight.framework/SkyLight",
        RTLD_LAZY
    )

    private static let setFrontProcessWithOptionsFn: SLPSSetFrontProcessWithOptionsFn? = {
        guard let handle = skyLightHandle,
              let sym = dlsym(handle, "_SLPSSetFrontProcessWithOptions") else { return nil }
        return unsafeBitCast(sym, to: SLPSSetFrontProcessWithOptionsFn.self)
    }()

    private static let postEventRecordToFn: SLPSPostEventRecordToFn? = {
        guard let handle = skyLightHandle,
              let sym = dlsym(handle, "SLPSPostEventRecordTo") else { return nil }
        return unsafeBitCast(sym, to: SLPSPostEventRecordToFn.self)
    }()

    static func clearProbeCache() {
        failedProbeWindowIDs.removeAll()
    }

    static var mainConnectionID: Int32 {
        _CGSMainConnectionID()
    }

    static func copyManagedDisplaySpaces() -> [[String: Any]] {
        (_CGSCopyManagedDisplaySpaces(mainConnectionID) as? [[String: Any]]) ?? []
    }

    static func activeSpaceID() -> UInt64 {
        _CGSGetActiveSpace(mainConnectionID)
    }

    static func spacesForWindow(_ windowID: UInt32) -> [UInt64] {
        let ids = [NSNumber(value: windowID)] as CFArray
        // 0x7 = all space types (user + fullscreen + system)
        guard let result = _CGSCopySpacesForWindows(mainConnectionID, 0x7, ids) as? [NSNumber] else {
            return []
        }
        return result.map { $0.uint64Value }
    }

    static func setCurrentSpace(_ spaceID: UInt64, displayIdentifier: String) {
        _CGSManagedDisplaySetCurrentSpace(mainConnectionID, displayIdentifier as CFString, spaceID)
    }

    static func windowID(for axElement: AXUIElement) -> UInt32? {
        var wid: CGWindowID = 0
        let err = _AXUIElementGetWindow(axElement, &wid)
        return (err == .success && wid != 0) ? wid : nil
    }

    /// Resolves an AXUIElement for a window ID even if the window is currently on another Space.
    static func remoteAXElement(pid: pid_t, windowID: UInt32) -> AXUIElement? {
        if let cached = remoteElementCache[windowID] {
            var checkWID: CGWindowID = 0
            if _AXUIElementGetWindow(cached, &checkWID) == .success, checkWID == windowID {
                return cached
            }
            remoteElementCache.removeValue(forKey: windowID)
        }

        guard AXIsProcessTrusted() else { return nil }

        // First check standard kAXWindowsAttribute (works for current-space windows)
        let appEl = AXUIElementCreateApplication(pid)
        var windowsRef: CFTypeRef?
        if AXUIElementCopyAttributeValue(appEl, kAXWindowsAttribute as CFString, &windowsRef) == .success,
           let axWindows = windowsRef as? [AXUIElement] {
            for win in axWindows {
                if self.windowID(for: win) == windowID {
                    remoteElementCache[windowID] = win
                    return win
                }
            }
        }

        // Probe remote AX token for windows on other Spaces (AltTab technique)
        guard !failedProbeWindowIDs.contains(windowID) else { return nil }

        var tokenBytes = [UInt8](repeating: 0, count: 20)
        var pidCopy = pid
        memcpy(&tokenBytes[0], &pidCopy, 4)
        var magic: Int32 = 0x636f636f // 'coco'
        memcpy(&tokenBytes[8], &magic, 4)

        for elementID: UInt64 in 0..<400 {
            var idCopy = elementID
            memcpy(&tokenBytes[12], &idCopy, 8)
            let data = Data(tokenBytes) as CFData
            guard let unmanagedEl = _AXUIElementCreateWithRemoteToken(data) else { continue }
            let axEl = unmanagedEl.takeRetainedValue()
            if self.windowID(for: axEl) == windowID {
                remoteElementCache[windowID] = axEl
                return axEl
            }
        }

        failedProbeWindowIDs.insert(windowID)
        return nil
    }

    /// Fast non-blocking AX lookup (cache + current-space kAXWindowsAttribute) for zero-latency click switching.
    static func fastAXElement(pid: pid_t, windowID: UInt32) -> AXUIElement? {
        if let cached = remoteElementCache[windowID] {
            var checkWID: CGWindowID = 0
            if _AXUIElementGetWindow(cached, &checkWID) == .success, checkWID == windowID {
                return cached
            }
            remoteElementCache.removeValue(forKey: windowID)
        }

        guard AXIsProcessTrusted() else { return nil }
        let appEl = AXUIElementCreateApplication(pid)
        var windowsRef: CFTypeRef?
        if AXUIElementCopyAttributeValue(appEl, kAXWindowsAttribute as CFString, &windowsRef) == .success,
           let axWindows = windowsRef as? [AXUIElement] {
            for win in axWindows where self.windowID(for: win) == windowID {
                remoteElementCache[windowID] = win
                return win
            }
        }
        return nil
    }

    static func title(for axElement: AXUIElement) -> String? {
        var value: CFTypeRef?
        guard AXUIElementCopyAttributeValue(axElement, kAXTitleAttribute as CFString, &value) == .success else {
            return nil
        }
        return value as? String
    }

    @MainActor
    static func focusWindow(pid: pid_t, windowID: UInt32, axElement: AXUIElement? = nil) {
        var psn = ProcessSerialNumber()
        let status = _GetProcessForPID(pid, &psn)
        if status == noErr {
            // 0x200 = kCPSUserGenerated (targets the exact window across Spaces)
            _ = setFrontProcessWithOptionsFn?(&psn, windowID, 0x200)
            postMakeKeyWindow(psn: &psn, windowID: windowID)
        }

        if let el = axElement ?? fastAXElement(pid: pid, windowID: windowID) {
            AXUIElementSetAttributeValue(el, kAXMainAttribute as CFString, kCFBooleanTrue)
            AXUIElementPerformAction(el, kAXRaiseAction as CFString)
        }

        if let app = NSRunningApplication(processIdentifier: pid) {
            if let bundleURL = app.bundleURL {
                let config = NSWorkspace.OpenConfiguration()
                config.activates = true
                config.addsToRecentItems = false
                NSWorkspace.shared.openApplication(at: bundleURL, configuration: config) { _, _ in
                    Task { @MainActor in
                        if let el = axElement ?? fastAXElement(pid: pid, windowID: windowID) {
                            AXUIElementSetAttributeValue(el, kAXMainAttribute as CFString, kCFBooleanTrue)
                            AXUIElementPerformAction(el, kAXRaiseAction as CFString)
                        }
                    }
                }
            } else {
                if #available(macOS 14.0, *) {
                    NSApp.yieldActivation(to: app)
                }
                app.activate(options: [.activateIgnoringOtherApps])
            }
        }
    }

    // MARK: - Dock Swipe Gesture Simulation

    private static let kCGSEventTypeField = CGEventField(rawValue: 55)!
    private static let kCGEventGestureHIDType = CGEventField(rawValue: 110)!
    private static let kCGEventGestureSwipeMotion = CGEventField(rawValue: 123)!
    private static let kCGEventGestureSwipeProgress = CGEventField(rawValue: 124)!
    private static let kCGEventGestureSwipeVelX = CGEventField(rawValue: 129)!
    private static let kCGEventGesturePhase = CGEventField(rawValue: 132)!
    private static let kCGEventScrollGestureFlagBits = CGEventField(rawValue: 135)!
    private static let kCGEventGestureZoomDeltaX = CGEventField(rawValue: 139)!

    static func performDockSwipe(right: Bool) {
        let vel: Double = right ? 600.0 : -600.0
        postDockSwipeStep(progress: 0.0, velocityX: 0.0, phase: 1, right: right)
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.015) {
            postDockSwipeStep(progress: 0.55, velocityX: vel, phase: 2, right: right)
        }
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.03) {
            postDockSwipeStep(progress: 1.0, velocityX: vel, phase: 4, right: right)
        }
    }

    private static func postDockSwipeStep(progress: Double, velocityX: Double, phase: Int64, right: Bool) {
        guard let event = CGEvent(source: nil) else { return }
        event.setIntegerValueField(kCGSEventTypeField, value: 30)       // kCGSEventDockControl
        event.setIntegerValueField(kCGEventGestureHIDType, value: 23)   // kIOHIDEventTypeDockSwipe
        event.setIntegerValueField(kCGEventGestureSwipeMotion, value: 1) // Horizontal
        event.setDoubleValueField(kCGEventGestureSwipeProgress, value: progress)
        event.setDoubleValueField(kCGEventGestureSwipeVelX, value: velocityX)
        event.setIntegerValueField(kCGEventGesturePhase, value: phase)  // 1=Began, 2=Changed, 4=Ended
        event.setIntegerValueField(kCGEventScrollGestureFlagBits, value: right ? 1 : 0)
        event.setDoubleValueField(kCGEventGestureZoomDeltaX, value: Double(Float.leastNonzeroMagnitude))
        event.post(tap: .cghidEventTap)
    }

    private static func postMakeKeyWindow(psn: inout ProcessSerialNumber, windowID: UInt32) {
        var bytes = [UInt8](repeating: 0, count: 0xf8)
        bytes[0x04] = 0xf8
        bytes[0x08] = 0x01
        bytes[0x3a] = 0x10
        var wid = windowID
        memcpy(&bytes[0x3c], &wid, 4)
        for i in 0x20..<0x30 {
            bytes[i] = 0xff
        }
        _ = postEventRecordToFn?(&psn, &bytes)

        bytes[0x08] = 0x02
        _ = postEventRecordToFn?(&psn, &bytes)
    }
}
