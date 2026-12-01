import AppKit
import SwiftUI

@MainActor
final class SettingsWindowController {
    static let shared = SettingsWindowController()
    private var window: NSWindow?

    func show() {
        if let window {
            window.makeKeyAndOrderFront(nil)
            NSApp.activate(ignoringOtherApps: true)
            return
        }

        let settingsView = SettingsView(
            settings: AppSettings.shared,
            windowManager: WindowManager.shared
        )
        let hosting = NSHostingController(rootView: settingsView)
        let window = NSWindow(contentViewController: hosting)
        window.title = "StickyWindowTabs Preferences"
        window.styleMask = [.titled, .closable]
        window.setContentSize(NSSize(width: 450, height: 460))
        window.center()
        window.isReleasedWhenClosed = false
        window.makeKeyAndOrderFront(nil)
        NSApp.activate(ignoringOtherApps: true)

        self.window = window
    }
}

struct SettingsView: View {
    @ObservedObject var settings: AppSettings
    @ObservedObject var windowManager: WindowManager

    var body: some View {
        Form {
            Section("Permissions") {
                HStack {
                    Image(systemName: windowManager.hasAccessibilityPermission ? "checkmark.shield.fill" : "exclamationmark.triangle.fill")
                        .foregroundStyle(windowManager.hasAccessibilityPermission ? .green : .orange)
                    VStack(alignment: .leading, spacing: 2) {
                        Text(windowManager.hasAccessibilityPermission ? "Accessibility Access Granted" : "Accessibility Access Required")
                            .font(.headline)
                        Text("Needed to list individual windows and switch directly to any window.")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    }
                    Spacer()
                    if !windowManager.hasAccessibilityPermission {
                        Button("Grant Access") {
                            windowManager.requestAccessibilityPermission()
                        }
                    }
                }
            }

            Section("Tab Bar Layout") {
                Picker("Show Tabs For", selection: Binding(
                    get: { settings.barMode },
                    set: { settings.barMode = $0 }
                )) {
                    ForEach(BarMode.allCases) { mode in
                        Text(mode.label).tag(mode)
                    }
                }

                VStack(alignment: .leading, spacing: 4) {
                    HStack {
                        Text("Max Tab Width")
                        Spacer()
                        Text("\(Int(settings.maxTabWidth)) px")
                            .foregroundStyle(.secondary)
                    }
                    Slider(value: $settings.maxTabWidth, in: 110...300, step: 10)
                }

                VStack(alignment: .leading, spacing: 4) {
                    HStack {
                        Text("Top Margin Below Menu Bar")
                        Spacer()
                        Text("\(Int(settings.topOffset)) px")
                            .foregroundStyle(.secondary)
                    }
                    Slider(value: $settings.topOffset, in: 0...24, step: 1)
                }

                Toggle("Compact Mode", isOn: $settings.compactMode)
                Toggle("Show Close Button on Hover", isOn: $settings.showCloseButtonOnHover)

                HStack {
                    Text(settings.hasCustomPosition ? "Bar Position: Custom" : "Bar Position: Top Center")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                    Spacer()
                    Button("Reset to Top Center") {
                        FloatingBarController.shared.resetPosition()
                    }
                    .disabled(!settings.hasCustomPosition)
                }
            }

            Section("Window Filtering") {
                Toggle("Show Minimized Windows", isOn: $settings.showMinimizedWindows)
                Toggle("Show Windows of Hidden Apps", isOn: $settings.showHiddenApps)
                Toggle("Hide Bar in Full-Screen Apps", isOn: $settings.hideWhenFullScreen)
            }

            if !settings.excludedBundleIDs.isEmpty {
                Section("Excluded Apps") {
                    ForEach(Array(settings.excludedBundleIDs).sorted(), id: \.self) { bundleID in
                        HStack {
                            Text(bundleID)
                                .font(.caption)
                            Spacer()
                            Button("Restore") {
                                settings.toggleExcluded(bundleIdentifier: bundleID)
                            }
                            .buttonStyle(.link)
                        }
                    }
                }
            }
        }
        .formStyle(.grouped)
        .frame(width: 450, height: 460)
    }
}
