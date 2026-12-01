import AppKit
import ApplicationServices

struct WindowItem: Identifiable, Equatable {
    /// Stable identifier tied to the underlying AX window element (or fallback PID + window number)
    let id: String
    let pid: pid_t
    let bundleIdentifier: String?
    let appName: String
    let title: String
    let appIcon: NSImage
    let isActive: Bool
    let isMinimized: Bool
    let isHiddenApp: Bool
    let frame: CGRect
    let axElement: AXUIElement?
    let app: NSRunningApplication

    var displayTitle: String {
        let trimmed = title.trimmingCharacters(in: .whitespacesAndNewlines)
        return trimmed.isEmpty ? appName : trimmed
    }

    static func == (lhs: WindowItem, rhs: WindowItem) -> Bool {
        lhs.id == rhs.id &&
        lhs.pid == rhs.pid &&
        lhs.title == rhs.title &&
        lhs.isActive == rhs.isActive &&
        lhs.isMinimized == rhs.isMinimized &&
        lhs.isHiddenApp == rhs.isHiddenApp &&
        lhs.frame == rhs.frame
    }
}
