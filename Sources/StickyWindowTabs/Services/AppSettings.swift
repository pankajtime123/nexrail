import Foundation
import SwiftUI

enum BarMode: String, CaseIterable, Identifiable {
    case spaces = "spaces"
    case windows = "windows"
    case both = "both"

    var id: String { rawValue }

    var label: String {
        switch self {
        case .spaces: return "Spaces & Full-Screen"
        case .windows: return "Current Space Windows"
        case .both: return "Spaces + Windows"
        }
    }
}

@MainActor
final class AppSettings: ObservableObject {
    static let shared = AppSettings()

    @AppStorage("barMode") var barModeRaw: String = BarMode.spaces.rawValue
    @AppStorage("maxTabWidth") var maxTabWidth: Double = 210
    @AppStorage("showMinimizedWindows") var showMinimizedWindows: Bool = true
    @AppStorage("showHiddenApps") var showHiddenApps: Bool = false
    @AppStorage("showCloseButtonOnHover") var showCloseButtonOnHover: Bool = true
    @AppStorage("hideWhenFullScreen") var hideWhenFullScreen: Bool = false
    @AppStorage("compactMode") var compactMode: Bool = false
    @AppStorage("topOffset") var topOffset: Double = 6
    @AppStorage("autoHideBar") var autoHideBar: Bool = false
    @AppStorage("hasCustomPosition") var hasCustomPosition: Bool = false
    @AppStorage("customCenterX") var customCenterX: Double = 0
    @AppStorage("customTopY") var customTopY: Double = 0
    @AppStorage("excludedBundleIDsRaw") var excludedBundleIDsRaw: String = ""

    func resetPosition() {
        hasCustomPosition = false
        customCenterX = 0
        customTopY = 0
    }
    @AppStorage("customSpaceNamesJSON") private var customSpaceNamesJSON: String = "{}"

    var barMode: BarMode {
        get { BarMode(rawValue: barModeRaw) ?? .spaces }
        set {
            barModeRaw = newValue.rawValue
            objectWillChange.send()
        }
    }

    var excludedBundleIDs: Set<String> {
        get {
            Set(
                excludedBundleIDsRaw
                    .split(separator: ",")
                    .map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }
                    .filter { !$0.isEmpty }
            )
        }
        set {
            excludedBundleIDsRaw = newValue.sorted().joined(separator: ",")
        }
    }

    func isExcluded(bundleIdentifier: String?) -> Bool {
        guard let bundleIdentifier else { return false }
        return excludedBundleIDs.contains(bundleIdentifier)
    }

    func toggleExcluded(bundleIdentifier: String?) {
        guard let bundleIdentifier, !bundleIdentifier.isEmpty else { return }
        var current = excludedBundleIDs
        if current.contains(bundleIdentifier) {
            current.remove(bundleIdentifier)
        } else {
            current.insert(bundleIdentifier)
        }
        excludedBundleIDs = current
    }

    var customSpaceNames: [String: String] {
        get {
            guard let data = customSpaceNamesJSON.data(using: .utf8),
                  let dict = try? JSONDecoder().decode([String: String].self, from: data) else {
                return [:]
            }
            return dict
        }
        set {
            guard let data = try? JSONEncoder().encode(newValue),
                  let json = String(data: data, encoding: .utf8) else {
                return
            }
            customSpaceNamesJSON = json
            objectWillChange.send()
        }
    }

    func customName(forSpaceUUID uuid: String) -> String? {
        customSpaceNames[uuid]
    }

    func setCustomName(_ name: String?, forSpaceUUID uuid: String) {
        var names = customSpaceNames
        let trimmed = name?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        if trimmed.isEmpty {
            names.removeValue(forKey: uuid)
        } else {
            names[uuid] = trimmed
        }
        customSpaceNames = names
    }
}
