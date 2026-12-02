import AppKit
import ApplicationServices
import Combine
import CoreGraphics
import Foundation
import UniformTypeIdentifiers

@MainActor
final class SpaceManager: ObservableObject {
    static let shared = SpaceManager()

    @Published private(set) var spaces: [SpaceItem] = []

    private struct SpaceWindowRef {
        let wid: UInt32
        let pid: pid_t
        let isFinder: Bool
        let title: String?
    }

    private var cachedWindowTitles: [UInt32: String] = [:]
    private var topWindowBySpace: [UInt64: SpaceWindowRef] = [:]
    private var refreshTimer: Timer?
    private var workspaceObservers: [NSObjectProtocol] = []
    private var cancellables = Set<AnyCancellable>()
    private var pendingRefreshWorkItem: DispatchWorkItem?

    private let ownPID = ProcessInfo.processInfo.processIdentifier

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
        let settings = AppSettings.shared
        let displaySpaces = SkyLightBridge.copyManagedDisplaySpaces()
        let cgWindows = (CGWindowListCopyWindowInfo([.optionAll, .excludeDesktopElements], kCGNullWindowID) as? [[String: Any]]) ?? []
        let regularApps = NSWorkspace.shared.runningApplications
            .filter { $0.activationPolicy == .regular && !$0.isTerminated }
        let regularPIDs = Set(regularApps.map(\.processIdentifier))
        let finderPIDs = Set(
            regularApps
                .filter { $0.bundleIdentifier == "com.apple.finder" }
                .map(\.processIdentifier)
        )

        var windowInfoByID: [UInt32: [String: Any]] = [:]
        var windowsBySpace: [UInt64: [SpaceWindowRef]] = [:]

        for info in cgWindows {
            guard let wid = info[kCGWindowNumber as String] as? UInt32,
                  let pid = info[kCGWindowOwnerPID as String] as? pid_t,
                  pid != ownPID else {
                continue
            }

            windowInfoByID[wid] = info

            let layer = (info[kCGWindowLayer as String] as? Int) ?? -1
            guard layer == 0 else { continue }

            let alpha = (info[kCGWindowAlpha as String] as? Double) ?? 1.0
            guard alpha > 0 else { continue }

            if let boundsDict = info[kCGWindowBounds as String] as? [String: Any],
               let width = boundsDict["Width"] as? Double,
               let height = boundsDict["Height"] as? Double,
               (width < 120 || height < 80) {
                continue
            }

            let cgTitle = (info[kCGWindowName as String] as? String)?
                .trimmingCharacters(in: .whitespacesAndNewlines)
            if let cgTitle, !cgTitle.isEmpty {
                cachedWindowTitles[wid] = cgTitle
            }

            guard regularPIDs.contains(pid) else { continue }

            let spaceIDs = SkyLightBridge.spacesForWindow(wid)
            // Skip windows assigned to "All Desktops" so Desktop switching targets a Space-specific window
            guard spaceIDs.count == 1, let targetSID = spaceIDs.first else { continue }

            let ref = SpaceWindowRef(
                wid: wid,
                pid: pid,
                isFinder: finderPIDs.contains(pid),
                title: cgTitle
            )
            windowsBySpace[targetSID, default: []].append(ref)
        }

        var nextTopWindowBySpace: [UInt64: SpaceWindowRef] = [:]
        for (sid, list) in windowsBySpace {
            if let preferred = list.first(where: { !$0.isFinder }) ?? list.first {
                nextTopWindowBySpace[sid] = preferred
            }
        }
        topWindowBySpace = nextTopWindowBySpace

        var collected: [SpaceItem] = []

        for display in displaySpaces {
            let displayID = (display["Display Identifier"] as? String) ?? "Main"
            let currentSpaceID = extractSpaceID(from: display["Current Space"] as? [String: Any])
            let rawSpaces = (display["Spaces"] as? [[String: Any]]) ?? []

            var desktopCounter = 0

            for (idx, spaceDict) in rawSpaces.enumerated() {
                guard let spaceID = extractSpaceID(from: spaceDict) else { continue }
                let type = (spaceDict["type"] as? Int) ?? 0
                let uuid = (spaceDict["uuid"] as? String) ?? "\(spaceID)"

                // Skip dashboard/system special spaces if any
                if type != 0 && type != 4 {
                    continue
                }

                let isActive = (spaceID == currentSpaceID)
                let customName = settings.customName(forSpaceUUID: uuid)

                if type == 4 {
                    let pid = spaceDict["pid"] as? pid_t
                    let fsWID = spaceDict["fs_wid"] as? UInt32
                    let app = pid.flatMap { NSRunningApplication(processIdentifier: $0) }
                    let appName = app?.localizedName
                    let icon = app?.icon ?? defaultAppIcon

                    var resolvedTitle: String?
                    if let fsWID {
                        if let cgTitle = windowInfoByID[fsWID]?[kCGWindowName as String] as? String,
                           !cgTitle.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                            resolvedTitle = cgTitle
                        } else if let pid, AXIsProcessTrusted(),
                                  let axEl = SkyLightBridge.remoteAXElement(pid: pid, windowID: fsWID),
                                  let axTitle = SkyLightBridge.title(for: axEl),
                                  !axTitle.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                            resolvedTitle = axTitle
                        } else {
                            resolvedTitle = cachedWindowTitles[fsWID]
                        }

                        if let resolvedTitle, !resolvedTitle.isEmpty {
                            cachedWindowTitles[fsWID] = resolvedTitle
                        }
                    }

                    collected.append(
                        SpaceItem(
                            id: spaceID,
                            uuid: uuid,
                            displayIdentifier: displayID,
                            index: idx + 1,
                            desktopNumber: nil,
                            type: type,
                            isActive: isActive,
                            pid: pid,
                            fullScreenWindowID: fsWID,
                            appName: appName,
                            windowTitle: resolvedTitle,
                            customName: customName,
                            icon: icon,
                            windowCount: 1
                        )
                    )
                } else {
                    desktopCounter += 1
                    let desktopWindows = windowsBySpace[spaceID] ?? []
                    let icon = desktopIcon

                    collected.append(
                        SpaceItem(
                            id: spaceID,
                            uuid: uuid,
                            displayIdentifier: displayID,
                            index: idx + 1,
                            desktopNumber: desktopCounter,
                            type: type,
                            isActive: isActive,
                            pid: desktopWindows.first?.pid,
                            fullScreenWindowID: desktopWindows.first?.wid,
                            appName: nil,
                            windowTitle: nil,
                            customName: customName,
                            icon: icon,
                            windowCount: desktopWindows.count
                        )
                    )
                }
            }
        }

        if collected != spaces {
            spaces = collected
        }
    }

    func activateSpace(_ space: SpaceItem) {
        if space.isFullScreenSpace, let pid = space.pid, let wid = space.fullScreenWindowID {
            SkyLightBridge.focusWindow(pid: pid, windowID: wid)
            scheduleRefresh(delay: 0.35)
            return
        }

        // Desktop Space with a visible window: focusing that window triggers a smooth native Space slide
        if let topWin = topWindowBySpace[space.id] {
            SkyLightBridge.focusWindow(pid: topWin.pid, windowID: topWin.wid)
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.42) { [weak self] in
                if SkyLightBridge.activeSpaceID() != space.id {
                    self?.switchToEmptySpace(space)
                } else {
                    self?.scheduleRefresh(delay: 0.05)
                }
            }
            return
        }

        // Empty Desktop Space (never call CGSManagedDisplaySetCurrentSpace because it freezes the compositor)
        switchToEmptySpace(space)
    }

    private func switchToEmptySpace(_ space: SpaceItem) {
        let currentIndex = spaces.first(where: { $0.isActive })?.index ?? space.index
        let delta = space.index - currentIndex
        guard delta != 0 else { return }

        if triggerDesktopShortcutIfConfigured(desktopNumber: space.desktopNumber ?? space.index) {
            scheduleRefresh(delay: 0.4)
            return
        }

        // Step smoothly via native Dock swipe gestures across the required number of Spaces
        let steps = min(abs(delta), 8)
        let goRight = delta > 0
        for step in 0..<steps {
            DispatchQueue.main.asyncAfter(deadline: .now() + Double(step) * 0.22) {
                SkyLightBridge.performDockSwipe(right: goRight)
            }
        }
        scheduleRefresh(delay: Double(steps) * 0.22 + 0.25)
    }

    func exitFullScreen(_ space: SpaceItem) {
        guard space.isFullScreenSpace,
              let pid = space.pid,
              let wid = space.fullScreenWindowID,
              let axEl = SkyLightBridge.remoteAXElement(pid: pid, windowID: wid) else {
            return
        }
        AXUIElementSetAttributeValue(axEl, "AXFullScreen" as CFString, kCFBooleanFalse)
        scheduleRefresh(delay: 0.35)
    }

    func promptRenameSpace(_ space: SpaceItem) {
        let alert = NSAlert()
        alert.messageText = "Rename Space"
        alert.informativeText = "Enter a custom tab name for \(space.displayTitle) (leave blank to reset):"
        alert.addButton(withTitle: "Save")
        alert.addButton(withTitle: "Cancel")

        let input = NSTextField(frame: NSRect(x: 0, y: 0, width: 260, height: 24))
        input.stringValue = space.customName ?? ""
        input.placeholderString = space.isFullScreenSpace ? (space.appName ?? "Space name") : "Desktop \(space.desktopNumber ?? space.index)"
        alert.accessoryView = input

        NSApp.activate(ignoringOtherApps: true)
        let response = alert.runModal()
        if response == .alertFirstButtonReturn {
            AppSettings.shared.setCustomName(input.stringValue, forSpaceUUID: space.uuid)
            refresh()
        }
    }

    // MARK: - Private Helpers

    private func extractSpaceID(from dict: [String: Any]?) -> UInt64? {
        guard let dict else { return nil }
        if let id64 = dict["id64"] as? UInt64 {
            return id64
        }
        if let id64Num = dict["id64"] as? NSNumber {
            return id64Num.uint64Value
        }
        if let managed = dict["ManagedSpaceID"] as? Int {
            return UInt64(managed)
        }
        if let managedNum = dict["ManagedSpaceID"] as? NSNumber {
            return managedNum.uint64Value
        }
        return nil
    }

    private var defaultAppIcon: NSImage {
        NSWorkspace.shared.icon(for: .applicationBundle)
    }

    private var desktopIcon: NSImage {
        if let img = NSImage(systemSymbolName: "macwindow", accessibilityDescription: "Desktop") {
            let config = NSImage.SymbolConfiguration(pointSize: 13, weight: .medium)
            return img.withSymbolConfiguration(config) ?? img
        }
        return defaultAppIcon
    }

    @discardableResult
    private func triggerDesktopShortcutIfConfigured(desktopNumber: Int) -> Bool {
        // Symbolic hotkeys 118..126 correspond to "Switch to Desktop 1..9"
        let hotkeyID = 117 + desktopNumber
        guard let prefs = UserDefaults(suiteName: "com.apple.symbolichotkeys"),
              let hotkeys = prefs.dictionary(forKey: "AppleSymbolicHotKeys"),
              let entry = hotkeys["\(hotkeyID)"] as? [String: Any],
              (entry["enabled"] as? Bool) == true,
              let value = entry["value"] as? [String: Any],
              let params = value["parameters"] as? [Int],
              params.count >= 3 else {
            return false
        }

        let keyCode = CGKeyCode(params[1])
        let flags = CGEventFlags(rawValue: UInt64(params[2]))

        guard let source = CGEventSource(stateID: .hidSystemState),
              let down = CGEvent(keyboardEventSource: source, virtualKey: keyCode, keyDown: true),
              let up = CGEvent(keyboardEventSource: source, virtualKey: keyCode, keyDown: false) else {
            return false
        }
        down.flags = flags
        up.flags = flags
        down.post(tap: .cghidEventTap)
        up.post(tap: .cghidEventTap)
        return true
    }

    private func setupObservers() {
        let center = NSWorkspace.shared.notificationCenter
        let notifications: [NSNotification.Name] = [
            NSWorkspace.activeSpaceDidChangeNotification,
            NSWorkspace.didActivateApplicationNotification,
            NSWorkspace.didLaunchApplicationNotification,
            NSWorkspace.didTerminateApplicationNotification
        ]

        for name in notifications {
            let obs = center.addObserver(forName: name, object: nil, queue: .main) { [weak self] _ in
                Task { @MainActor in
                    SkyLightBridge.clearProbeCache()
                    self?.scheduleRefresh(delay: 0.05)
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

        refreshTimer = Timer.scheduledTimer(withTimeInterval: 0.9, repeats: true) { [weak self] _ in
            Task { @MainActor in
                self?.refresh()
            }
        }
    }
}
