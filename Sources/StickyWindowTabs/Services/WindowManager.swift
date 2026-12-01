import AppKit
import ApplicationServices
import Combine
import Foundation
import UniformTypeIdentifiers

@MainActor
final class WindowManager: ObservableObject {
    static let shared = WindowManager()

    @Published private(set) var windows: [WindowItem] = []
    @Published private(set) var hasAccessibilityPermission: Bool = AXIsProcessTrusted()
    @Published private(set) var isFrontmostFullScreen: Bool = false

    private struct TrackedElement {
        let id: String
        let pid: pid_t
        let element: AXUIElement
    }

    private var trackedElements: [TrackedElement] = []
    private var nextIDCounter: UInt64 = 0
    private var refreshTimer: Timer?
    private var axObserver: AXObserver?
    private var observedPID: pid_t = 0
    private var workspaceObservers: [NSObjectProtocol] = []
    private var cancellables = Set<AnyCancellable>()
    private var pendingRefreshWorkItem: DispatchWorkItem?

    private let ownPID = ProcessInfo.processInfo.processIdentifier
    private let ownBundleID = Bundle.main.bundleIdentifier

    private init() {
        setupObservers()
        refresh()
    }

    deinit {
        refreshTimer?.invalidate()
        for observer in workspaceObservers {
            NSWorkspace.shared.notificationCenter.removeObserver(observer)
        }
    }

    func requestAccessibilityPermission() {
        let options = [kAXTrustedCheckOptionPrompt.takeUnretainedValue() as String: true] as CFDictionary
        _ = AXIsProcessTrustedWithOptions(options)

        if let url = URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_Accessibility") {
            NSWorkspace.shared.open(url)
        }
    }

    func scheduleRefresh(delay: TimeInterval = 0.05) {
        pendingRefreshWorkItem?.cancel()
        let workItem = DispatchWorkItem { [weak self] in
            Task { @MainActor in
                self?.refresh()
            }
        }
        pendingRefreshWorkItem = workItem
        DispatchQueue.main.asyncAfter(deadline: .now() + delay, execute: workItem)
    }

    func refresh() {
        let trusted = AXIsProcessTrustedWithOptions(nil)
        if trusted != hasAccessibilityPermission {
            hasAccessibilityPermission = trusted
            if trusted {
                SpaceManager.shared.scheduleRefresh(delay: 0.02)
            }
        }

        let frontmostApp = NSWorkspace.shared.frontmostApplication
        if let frontPID = frontmostApp?.processIdentifier, frontPID != ownPID {
            ensureAXObserver(for: frontPID)
        }

        guard trusted else {
            refreshFallbackWithoutAccessibility(frontmostPID: frontmostApp?.processIdentifier)
            isFrontmostFullScreen = false
            return
        }

        let settings = AppSettings.shared
        let runningApps = NSWorkspace.shared.runningApplications.filter { app in
            app.activationPolicy == .regular &&
            !app.isTerminated &&
            app.processIdentifier != ownPID &&
            app.bundleIdentifier != ownBundleID &&
            !settings.isExcluded(bundleIdentifier: app.bundleIdentifier)
        }

        // Determine focused window of frontmost app
        var frontmostFocusedWindow: AXUIElement?
        var fullScreenDetected = false
        if let frontApp = frontmostApp, frontApp.processIdentifier != ownPID {
            let appEl = AXUIElementCreateApplication(frontApp.processIdentifier)
            if let focused = copyAXElement(appEl, attribute: kAXFocusedWindowAttribute) {
                frontmostFocusedWindow = focused
                if let fs = copyBool(focused, attribute: "AXFullScreen"), fs {
                    fullScreenDetected = true
                }
            }
        }
        if fullScreenDetected != isFrontmostFullScreen {
            isFrontmostFullScreen = fullScreenDetected
        }

        var discovered: [WindowItem] = []
        var aliveTrackers: [TrackedElement] = []

        for app in runningApps {
            if app.isHidden && !settings.showHiddenApps {
                continue
            }

            let pid = app.processIdentifier
            let appElement = AXUIElementCreateApplication(pid)
            guard let axWindows = copyAXElementArray(appElement, attribute: kAXWindowsAttribute) else {
                continue
            }

            let appName = app.localizedName ?? "App"
            let appIcon = app.icon ?? defaultAppIcon
            let isFrontApp = (pid == frontmostApp?.processIdentifier)

            for axWin in axWindows {
                let role = copyString(axWin, attribute: kAXRoleAttribute)
                if let role, role != kAXWindowRole {
                    continue
                }

                let subrole = copyString(axWin, attribute: kAXSubroleAttribute)
                // Keep standard windows (and standard dialogs if sizable), skip floating/system helper popups
                if let subrole,
                   subrole != kAXStandardWindowSubrole,
                   subrole != kAXDialogSubrole {
                    continue
                }

                let isMinimized = copyBool(axWin, attribute: kAXMinimizedAttribute) ?? false
                if isMinimized && !settings.showMinimizedWindows {
                    continue
                }

                let size = copySize(axWin) ?? .zero
                // Ignore tiny invisible helper windows (e.g. 1x1 Electron/Chrome workers)
                if !isMinimized && (size.width < 100 || size.height < 60) {
                    continue
                }

                let origin = copyPosition(axWin) ?? .zero
                let frame = CGRect(origin: origin, size: size)
                let title = copyString(axWin, attribute: kAXTitleAttribute) ?? ""

                // Some apps (e.g. Finder desktop / invisible helper windows) have empty title and no close/minimize buttons
                if title.isEmpty && subrole != kAXStandardWindowSubrole {
                    continue
                }

                let id = stableID(for: axWin, pid: pid, aliveTrackers: &aliveTrackers)

                let isActive: Bool
                if isFrontApp, let frontmostFocusedWindow {
                    isActive = CFEqual(axWin, frontmostFocusedWindow)
                } else {
                    isActive = false
                }

                discovered.append(
                    WindowItem(
                        id: id,
                        pid: pid,
                        bundleIdentifier: app.bundleIdentifier,
                        appName: appName,
                        title: title,
                        appIcon: appIcon,
                        isActive: isActive,
                        isMinimized: isMinimized,
                        isHiddenApp: app.isHidden,
                        frame: frame,
                        axElement: axWin,
                        app: app
                    )
                )
            }
        }

        // Preserve stable tab order from previous snapshot, append new windows at the end
        let previousOrder = Dictionary(uniqueKeysWithValues: windows.enumerated().map { ($0.element.id, $0.offset) })
        discovered.sort { lhs, rhs in
            let leftIndex = previousOrder[lhs.id] ?? Int.max
            let rightIndex = previousOrder[rhs.id] ?? Int.max
            if leftIndex != rightIndex {
                return leftIndex < rightIndex
            }
            if lhs.appName != rhs.appName {
                return lhs.appName.localizedCaseInsensitiveCompare(rhs.appName) == .orderedAscending
            }
            return lhs.id < rhs.id
        }

        trackedElements = aliveTrackers
        if discovered != windows {
            windows = discovered
        }
    }

    func focusWindow(_ item: WindowItem) {
        if item.isHiddenApp {
            item.app.unhide()
        }

        if let axElement = item.axElement {
            if item.isMinimized {
                AXUIElementSetAttributeValue(axElement, kAXMinimizedAttribute as CFString, kCFBooleanFalse)
            }
            AXUIElementSetAttributeValue(axElement, kAXMainAttribute as CFString, kCFBooleanTrue)
            AXUIElementPerformAction(axElement, kAXRaiseAction as CFString)
        }

        activateApp(item.app)

        // Re-raise briefly after activation so multi-window apps (Chrome, VS Code, Finder) focus the exact tab's window
        if let axElement = item.axElement {
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.04) { [weak self] in
                AXUIElementSetAttributeValue(axElement, kAXMainAttribute as CFString, kCFBooleanTrue)
                AXUIElementPerformAction(axElement, kAXRaiseAction as CFString)
                self?.scheduleRefresh(delay: 0.06)
            }
        } else {
            scheduleRefresh(delay: 0.06)
        }
    }

    func minimizeWindow(_ item: WindowItem) {
        guard let axElement = item.axElement else { return }
        let targetValue: CFBoolean = item.isMinimized ? kCFBooleanFalse : kCFBooleanTrue
        AXUIElementSetAttributeValue(axElement, kAXMinimizedAttribute as CFString, targetValue)
        if item.isMinimized {
            focusWindow(item)
        } else {
            scheduleRefresh(delay: 0.08)
        }
    }

    func closeWindow(_ item: WindowItem) {
        guard let axElement = item.axElement else { return }
        if let closeButton = copyAXElement(axElement, attribute: kAXCloseButtonAttribute) {
            AXUIElementPerformAction(closeButton, kAXPressAction as CFString)
            scheduleRefresh(delay: 0.12)
        }
    }

    func hideApp(_ item: WindowItem) {
        item.app.hide()
        scheduleRefresh(delay: 0.08)
    }

    func quitApp(_ item: WindowItem) {
        item.app.terminate()
        scheduleRefresh(delay: 0.2)
    }

    // MARK: - Private Helpers

    private var defaultAppIcon: NSImage {
        NSWorkspace.shared.icon(for: .applicationBundle)
    }

    private func activateApp(_ app: NSRunningApplication) {
        if #available(macOS 14.0, *) {
            NSApp.yieldActivation(to: app)
        }
        app.activate(options: [.activateIgnoringOtherApps])
    }

    private func stableID(
        for axWin: AXUIElement,
        pid: pid_t,
        aliveTrackers: inout [TrackedElement]
    ) -> String {
        if let existing = trackedElements.first(where: { $0.pid == pid && CFEqual($0.element, axWin) }) {
            aliveTrackers.append(TrackedElement(id: existing.id, pid: pid, element: axWin))
            return existing.id
        }
        nextIDCounter += 1
        let newID = "\(pid)-\(nextIDCounter)"
        aliveTrackers.append(TrackedElement(id: newID, pid: pid, element: axWin))
        return newID
    }

    private func refreshFallbackWithoutAccessibility(frontmostPID: pid_t?) {
        let settings = AppSettings.shared
        let runningApps = NSWorkspace.shared.runningApplications.filter { app in
            app.activationPolicy == .regular &&
            !app.isTerminated &&
            app.processIdentifier != ownPID &&
            app.bundleIdentifier != ownBundleID &&
            !settings.isExcluded(bundleIdentifier: app.bundleIdentifier)
        }

        let items = runningApps.map { app in
            WindowItem(
                id: "app-\(app.processIdentifier)",
                pid: app.processIdentifier,
                bundleIdentifier: app.bundleIdentifier,
                appName: app.localizedName ?? "App",
                title: app.localizedName ?? "App",
                appIcon: app.icon ?? defaultAppIcon,
                isActive: app.processIdentifier == frontmostPID,
                isMinimized: false,
                isHiddenApp: app.isHidden,
                frame: .zero,
                axElement: nil,
                app: app
            )
        }
        if items != windows {
            windows = items
        }
    }

    private func setupObservers() {
        let center = NSWorkspace.shared.notificationCenter
        let notifications: [NSNotification.Name] = [
            NSWorkspace.didActivateApplicationNotification,
            NSWorkspace.didDeactivateApplicationNotification,
            NSWorkspace.didLaunchApplicationNotification,
            NSWorkspace.didTerminateApplicationNotification,
            NSWorkspace.didHideApplicationNotification,
            NSWorkspace.didUnhideApplicationNotification,
            NSWorkspace.activeSpaceDidChangeNotification
        ]

        for name in notifications {
            let obs = center.addObserver(forName: name, object: nil, queue: .main) { [weak self] _ in
                Task { @MainActor in
                    self?.scheduleRefresh(delay: 0.04)
                }
            }
            workspaceObservers.append(obs)
        }

        AppSettings.shared.objectWillChange
            .receive(on: RunLoop.main)
            .sink { [weak self] _ in
                self?.scheduleRefresh(delay: 0.05)
            }
            .store(in: &cancellables)

        refreshTimer = Timer.scheduledTimer(withTimeInterval: 0.85, repeats: true) { [weak self] _ in
            Task { @MainActor in
                self?.refresh()
            }
        }
    }

    private func ensureAXObserver(for pid: pid_t) {
        guard pid != observedPID, AXIsProcessTrusted() else { return }

        if let existing = axObserver {
            CFRunLoopRemoveSource(
                CFRunLoopGetMain(),
                AXObserverGetRunLoopSource(existing),
                .defaultMode
            )
            axObserver = nil
            observedPID = 0
        }

        var observer: AXObserver?
        let callback: AXObserverCallback = { _, _, _, refcon in
            guard let refcon else { return }
            let manager = Unmanaged<WindowManager>.fromOpaque(refcon).takeUnretainedValue()
            Task { @MainActor in
                manager.scheduleRefresh(delay: 0.04)
            }
        }

        guard AXObserverCreate(pid, callback, &observer) == .success, let observer else {
            return
        }

        let appElement = AXUIElementCreateApplication(pid)
        let refcon = Unmanaged.passUnretained(self).toOpaque()
        let axEvents: [String] = [
            kAXWindowCreatedNotification,
            kAXUIElementDestroyedNotification,
            kAXFocusedWindowChangedNotification,
            kAXTitleChangedNotification,
            kAXWindowMiniaturizedNotification,
            kAXWindowDeminiaturizedNotification
        ]

        for event in axEvents {
            AXObserverAddNotification(observer, appElement, event as CFString, refcon)
        }

        CFRunLoopAddSource(
            CFRunLoopGetMain(),
            AXObserverGetRunLoopSource(observer),
            .defaultMode
        )

        axObserver = observer
        observedPID = pid
    }

    // MARK: - AX Attribute Helpers

    private func copyAXElement(_ element: AXUIElement, attribute: String) -> AXUIElement? {
        var value: CFTypeRef?
        let err = AXUIElementCopyAttributeValue(element, attribute as CFString, &value)
        guard err == .success, let value else { return nil }
        guard CFGetTypeID(value) == AXUIElementGetTypeID() else { return nil }
        return unsafeBitCast(value, to: AXUIElement.self)
    }

    private func copyAXElementArray(_ element: AXUIElement, attribute: String) -> [AXUIElement]? {
        var value: CFTypeRef?
        let err = AXUIElementCopyAttributeValue(element, attribute as CFString, &value)
        guard err == .success, let array = value as? [AXUIElement] else { return nil }
        return array
    }

    private func copyString(_ element: AXUIElement, attribute: String) -> String? {
        var value: CFTypeRef?
        let err = AXUIElementCopyAttributeValue(element, attribute as CFString, &value)
        guard err == .success else { return nil }
        return value as? String
    }

    private func copyBool(_ element: AXUIElement, attribute: String) -> Bool? {
        var value: CFTypeRef?
        let err = AXUIElementCopyAttributeValue(element, attribute as CFString, &value)
        guard err == .success else { return nil }
        return value as? Bool
    }

    private func copySize(_ element: AXUIElement) -> CGSize? {
        var value: CFTypeRef?
        let err = AXUIElementCopyAttributeValue(element, kAXSizeAttribute as CFString, &value)
        guard err == .success, let value else { return nil }
        guard CFGetTypeID(value) == AXValueGetTypeID() else { return nil }
        var size = CGSize.zero
        let axVal = unsafeBitCast(value, to: AXValue.self)
        return AXValueGetValue(axVal, .cgSize, &size) ? size : nil
    }

    private func copyPosition(_ element: AXUIElement) -> CGPoint? {
        var value: CFTypeRef?
        let err = AXUIElementCopyAttributeValue(element, kAXPositionAttribute as CFString, &value)
        guard err == .success, let value else { return nil }
        guard CFGetTypeID(value) == AXValueGetTypeID() else { return nil }
        var point = CGPoint.zero
        let axVal = unsafeBitCast(value, to: AXValue.self)
        return AXValueGetValue(axVal, .cgPoint, &point) ? point : nil
    }
}
