import AppKit
import ApplicationServices

struct SpaceItem: Identifiable, Equatable {
    let id: UInt64
    let uuid: String
    let displayIdentifier: String
    /// 1-based position across all Spaces on this display (matches Mission Control order)
    let index: Int
    /// 1-based index among regular Desktop Spaces (nil for Full-Screen App Spaces)
    let desktopNumber: Int?
    /// 0 = regular Desktop Space, 4 = Full-Screen App Space
    let type: Int
    let isActive: Bool
    let pid: pid_t?
    let fullScreenWindowID: UInt32?
    let appName: String?
    let windowTitle: String?
    let customName: String?
    let icon: NSImage
    let windowCount: Int

    var isFullScreenSpace: Bool {
        type == 4
    }

    var displayTitle: String {
        if let customName, !customName.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            return customName
        }
        if isFullScreenSpace {
            if let windowTitle, !windowTitle.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                return windowTitle
            }
            if let appName, !appName.isEmpty {
                return appName
            }
            return "Full Screen \(index)"
        }
        return "Desktop \(desktopNumber ?? index)"
    }

    var tooltipText: String {
        if isFullScreenSpace {
            if let appName, let windowTitle, !windowTitle.isEmpty, windowTitle != appName {
                return "\(appName) — \(windowTitle)"
            }
            return displayTitle
        }
        let suffix = windowCount == 1 ? "1 window" : "\(windowCount) windows"
        return "\(displayTitle) (\(suffix))"
    }

    static func == (lhs: SpaceItem, rhs: SpaceItem) -> Bool {
        lhs.id == rhs.id &&
        lhs.uuid == rhs.uuid &&
        lhs.displayIdentifier == rhs.displayIdentifier &&
        lhs.index == rhs.index &&
        lhs.desktopNumber == rhs.desktopNumber &&
        lhs.type == rhs.type &&
        lhs.isActive == rhs.isActive &&
        lhs.pid == rhs.pid &&
        lhs.fullScreenWindowID == rhs.fullScreenWindowID &&
        lhs.appName == rhs.appName &&
        lhs.windowTitle == rhs.windowTitle &&
        lhs.customName == rhs.customName &&
        lhs.windowCount == rhs.windowCount
    }
}
