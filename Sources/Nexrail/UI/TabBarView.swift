import AppKit
import SwiftUI

private struct TabsContentWidthKey: PreferenceKey {
    static var defaultValue: CGFloat = 0
    static func reduce(value: inout CGFloat, nextValue: () -> CGFloat) {
        value = max(value, nextValue())
    }
}

struct TabBarView: View {
    @ObservedObject var spaceManager: SpaceManager
    @ObservedObject var windowManager: WindowManager
    @ObservedObject var settings: AppSettings
    @ObservedObject var barController: FloatingBarController
    let onOpenSettings: () -> Void

    @State private var searchQuery: String = ""
    @State private var measuredTabsWidth: CGFloat = 240
    @FocusState private var isSearchFieldFocused: Bool

    private var filteredSpaces: [SpaceItem] {
        let query = searchQuery.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !query.isEmpty else { return spaceManager.spaces }
        return spaceManager.spaces.filter {
            $0.displayTitle.localizedCaseInsensitiveContains(query) ||
            ($0.appName?.localizedCaseInsensitiveContains(query) ?? false)
        }
    }

    private var filteredWindows: [WindowItem] {
        let query = searchQuery.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !query.isEmpty else { return windowManager.windows }
        return windowManager.windows.filter {
            $0.displayTitle.localizedCaseInsensitiveContains(query) ||
            $0.appName.localizedCaseInsensitiveContains(query)
        }
    }

    private var availableMaxBarWidth: CGFloat {
        barController.availableMaxBarWidth
    }

    private var utilityClusterReserveWidth: CGFloat {
        var reserve: CGFloat = 170
        if !windowManager.hasAccessibilityPermission {
            reserve += 116
        }
        if barController.isSearchExpanded {
            reserve += 165
        }
        return reserve
    }

    private var hasAnyItems: Bool {
        switch settings.barMode {
        case .spaces: return !filteredSpaces.isEmpty
        case .windows: return !filteredWindows.isEmpty
        case .both: return !filteredSpaces.isEmpty || !filteredWindows.isEmpty
        }
    }

    private var itemCount: Int {
        switch settings.barMode {
        case .spaces: return spaceManager.spaces.count
        case .windows: return windowManager.windows.count
        case .both: return spaceManager.spaces.count
        }
    }

    private var scrollAreaWidth: CGFloat {
        let maxScroll = max(140, availableMaxBarWidth - utilityClusterReserveWidth)
        if !hasAnyItems {
            return 170
        }
        return min(maxScroll, max(60, measuredTabsWidth))
    }

    var body: some View {
        HStack(spacing: 6) {
            dragGripHandle

            if !hasAnyItems {
                emptyStateView
                    .frame(width: 170)
            } else {
                ScrollViewReader { scrollProxy in
                    ScrollView(.horizontal, showsIndicators: false) {
                        HStack(spacing: 4) {
                            if settings.barMode == .spaces || settings.barMode == .both {
                                ForEach(filteredSpaces) { space in
                                    SpaceTabButton(
                                        space: space,
                                        maxTabWidth: CGFloat(settings.maxTabWidth),
                                        compactMode: settings.compactMode,
                                        onSelect: {
                                            if barController.isSearchExpanded {
                                                closeSearch()
                                            }
                                            spaceManager.activateSpace(space)
                                        },
                                        onRename: {
                                            spaceManager.promptRenameSpace(space)
                                        },
                                        onResetName: {
                                            settings.setCustomName(nil, forSpaceUUID: space.uuid)
                                            spaceManager.refresh()
                                        },
                                        onExitFullScreen: {
                                            spaceManager.exitFullScreen(space)
                                        }
                                    )
                                    .id("space-\(space.id)")
                                }
                            }

                            if settings.barMode == .both && !filteredSpaces.isEmpty && !filteredWindows.isEmpty {
                                Divider()
                                    .frame(height: 18)
                                    .padding(.horizontal, 4)
                                    .opacity(0.5)
                            }

                            if settings.barMode == .windows || settings.barMode == .both {
                                ForEach(filteredWindows) { item in
                                    WindowTabButton(
                                        item: item,
                                        maxTabWidth: CGFloat(settings.maxTabWidth),
                                        compactMode: settings.compactMode,
                                        showCloseOnHover: settings.showCloseButtonOnHover && windowManager.hasAccessibilityPermission,
                                        onSelect: {
                                            if barController.isSearchExpanded {
                                                closeSearch()
                                            }
                                            windowManager.focusWindow(item)
                                        },
                                        onClose: {
                                            windowManager.closeWindow(item)
                                        },
                                        onMinimize: {
                                            windowManager.minimizeWindow(item)
                                        },
                                        onHideApp: {
                                            windowManager.hideApp(item)
                                        },
                                        onExcludeApp: {
                                            settings.toggleExcluded(bundleIdentifier: item.bundleIdentifier)
                                        },
                                        onQuitApp: {
                                            windowManager.quitApp(item)
                                        }
                                    )
                                    .id("win-\(item.id)")
                                }
                            }
                        }
                        .padding(.horizontal, 2)
                        .background(
                            GeometryReader { geo in
                                Color.clear.preference(key: TabsContentWidthKey.self, value: geo.size.width)
                            }
                        )
                    }
                    .frame(width: scrollAreaWidth, height: settings.compactMode ? 28 : 32)
                    .onPreferenceChange(TabsContentWidthKey.self) { width in
                        if abs(measuredTabsWidth - width) > 1 {
                            measuredTabsWidth = width
                            DispatchQueue.main.async {
                                barController.updateVisibilityAndLayout()
                            }
                        }
                    }
                    .onChange(of: spaceManager.spaces.first(where: { $0.isActive })?.id) { activeSpaceID in
                        guard let activeSpaceID, settings.barMode != .windows else { return }
                        withAnimation(.easeInOut(duration: 0.18)) {
                            scrollProxy.scrollTo("space-\(activeSpaceID)", anchor: .center)
                        }
                    }
                    .onChange(of: windowManager.windows.first(where: { $0.isActive })?.id) { activeID in
                        guard let activeID, settings.barMode == .windows else { return }
                        withAnimation(.easeInOut(duration: 0.18)) {
                            scrollProxy.scrollTo("win-\(activeID)", anchor: .center)
                        }
                    }
                }
            }

            Divider()
                .frame(height: 18)
                .opacity(0.45)

            utilityControls
        }
        .padding(.horizontal, 8)
        .padding(.vertical, settings.compactMode ? 4 : 5)
        .background(
            ZStack {
                VisualEffectView(material: .hudWindow, blendingMode: .behindWindow, state: .active)
                WindowDragArea()
            }
        )
        .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: 12, style: .continuous)
                .strokeBorder(Color.primary.opacity(0.14), lineWidth: 1)
        )
        .onChange(of: barController.isSearchExpanded) { expanded in
            if expanded {
                DispatchQueue.main.asyncAfter(deadline: .now() + 0.05) {
                    isSearchFieldFocused = true
                }
            } else {
                searchQuery = ""
                isSearchFieldFocused = false
            }
        }
    }

    private var dragGripHandle: some View {
        ZStack {
            VStack(spacing: 2.5) {
                ForEach(0..<3, id: \.self) { _ in
                    HStack(spacing: 2.5) {
                        Circle().frame(width: 2.5, height: 2.5)
                        Circle().frame(width: 2.5, height: 2.5)
                    }
                }
            }
            .foregroundStyle(.secondary.opacity(0.75))

            WindowDragArea(useHandCursor: true) {
                barController.resetPosition()
            }
        }
        .frame(width: 14, height: settings.compactMode ? 24 : 28)
        .contentShape(Rectangle())
        .help("Drag anywhere to move bar (double-click to reset to top center)")
    }

    private var emptyStateView: some View {
        HStack(spacing: 6) {
            Image(systemName: "macwindow")
                .font(.system(size: 11))
                .foregroundStyle(.secondary)
            Text(searchQuery.isEmpty ? "No tabs" : "No matches")
                .font(.system(size: 12, weight: .medium))
                .foregroundStyle(.secondary)
                .lineLimit(1)
        }
        .padding(.horizontal, 8)
    }

    @ViewBuilder
    private var utilityControls: some View {
        HStack(spacing: 4) {
            if !windowManager.hasAccessibilityPermission {
                Button(action: {
                    windowManager.requestAccessibilityPermission()
                }) {
                    HStack(spacing: 4) {
                        Image(systemName: "lock.shield")
                            .font(.system(size: 11, weight: .semibold))
                        Text("Enable Access")
                            .font(.system(size: 11, weight: .semibold))
                    }
                    .padding(.horizontal, 8)
                    .padding(.vertical, 4)
                    .background(Color.orange.opacity(0.22))
                    .foregroundStyle(Color.orange)
                    .clipShape(RoundedRectangle(cornerRadius: 7, style: .continuous))
                }
                .buttonStyle(.plain)
                .help("Grant Accessibility permission so Nexrail can read window titles and switch directly to any Space/window")
            }

            if barController.isSearchExpanded {
                HStack(spacing: 4) {
                    Image(systemName: "magnifyingglass")
                        .font(.system(size: 11))
                        .foregroundStyle(.secondary)
                    TextField("Filter tabs...", text: $searchQuery)
                        .textFieldStyle(.plain)
                        .font(.system(size: 12))
                        .frame(width: 120)
                        .focused($isSearchFieldFocused)
                        .onSubmit {
                            if settings.barMode != .windows, let firstSpace = filteredSpaces.first {
                                closeSearch()
                                spaceManager.activateSpace(firstSpace)
                            } else if let firstWin = filteredWindows.first {
                                closeSearch()
                                windowManager.focusWindow(firstWin)
                            }
                        }
                        .onExitCommand {
                            closeSearch()
                        }
                    Button(action: closeSearch) {
                        Image(systemName: "xmark.circle.fill")
                            .font(.system(size: 11))
                            .foregroundStyle(.secondary)
                    }
                    .buttonStyle(.plain)
                }
                .padding(.horizontal, 7)
                .padding(.vertical, 4)
                .background(Color.primary.opacity(0.08))
                .clipShape(RoundedRectangle(cornerRadius: 7, style: .continuous))
            } else {
                Button(action: {
                    barController.isSearchExpanded = true
                }) {
                    Image(systemName: "magnifyingglass")
                        .font(.system(size: 12, weight: .medium))
                        .frame(width: 24, height: 24)
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .foregroundStyle(.secondary)
                .help("Filter tabs")
            }

            Button(action: cycleBarMode) {
                Image(systemName: settings.barMode == .spaces ? "rectangle.3.group" : (settings.barMode == .windows ? "macwindow" : "square.grid.2x2"))
                    .font(.system(size: 11.5, weight: .medium))
                    .frame(width: 24, height: 24)
                    .contentShape(Rectangle())
            }
            .buttonStyle(TabPressButtonStyle())
            .foregroundStyle(.secondary)
            .help("Mode: \(settings.barMode.label) (click to switch)")

            Text("\(itemCount)")
                .font(.system(size: 11, weight: .semibold, design: .rounded))
                .foregroundStyle(.secondary)
                .padding(.horizontal, 6)
                .padding(.vertical, 2)
                .background(Color.primary.opacity(0.08))
                .clipShape(Capsule())
                .help("\(itemCount) \(settings.barMode == .windows ? "open windows" : "Spaces")")

            Button(action: onOpenSettings) {
                Image(systemName: "gearshape")
                    .font(.system(size: 12, weight: .medium))
                    .frame(width: 24, height: 24)
                    .contentShape(Rectangle())
            }
            .buttonStyle(TabPressButtonStyle())
            .foregroundStyle(.secondary)
            .help("Preferences")

            Button(action: {
                barController.isManuallyHidden = true
            }) {
                Image(systemName: "chevron.up")
                    .font(.system(size: 11, weight: .semibold))
                    .frame(width: 22, height: 24)
                    .contentShape(Rectangle())
            }
            .buttonStyle(TabPressButtonStyle())
            .foregroundStyle(.secondary)
            .help("Hide bar (re-open from Menu Bar icon)")
        }
    }

    private func cycleBarMode() {
        switch settings.barMode {
        case .spaces: settings.barMode = .both
        case .both: settings.barMode = .windows
        case .windows: settings.barMode = .spaces
        }
    }

    private func closeSearch() {
        barController.isSearchExpanded = false
    }
}

private struct SpaceTabButton: View {
    let space: SpaceItem
    let maxTabWidth: CGFloat
    let compactMode: Bool
    let onSelect: () -> Void
    let onRename: () -> Void
    let onResetName: () -> Void
    let onExitFullScreen: () -> Void

    @State private var isHovered: Bool = false

    var body: some View {
        Button(action: onSelect) {
            HStack(spacing: 6) {
                if space.isFullScreenSpace {
                    Image(nsImage: space.icon)
                        .resizable()
                        .interpolation(.high)
                        .frame(width: compactMode ? 14 : 16, height: compactMode ? 14 : 16)
                } else {
                    Image(systemName: "desktopcomputer")
                        .font(.system(size: compactMode ? 11.5 : 12.5, weight: .medium))
                        .foregroundStyle(space.isActive ? Color.accentColor : .secondary)
                        .frame(width: compactMode ? 14 : 16, height: compactMode ? 14 : 16)
                }

                Text(space.displayTitle)
                    .font(.system(size: compactMode ? 11.5 : 12, weight: space.isActive ? .semibold : .medium))
                    .foregroundStyle(space.isActive ? .primary : .secondary)
                    .lineLimit(1)
                    .truncationMode(.middle)

                if !space.isFullScreenSpace && space.windowCount > 0 {
                    Text("\(space.windowCount)")
                        .font(.system(size: 9.5, weight: .semibold, design: .rounded))
                        .foregroundStyle(space.isActive ? Color.accentColor : .secondary)
                        .padding(.horizontal, 4)
                        .padding(.vertical, 1)
                        .background(Color.primary.opacity(0.08))
                        .clipShape(Capsule())
                }
            }
            .padding(.horizontal, compactMode ? 8 : 10)
            .padding(.vertical, compactMode ? 4 : 5)
            .frame(maxWidth: maxTabWidth)
            .background(backgroundView)
            .overlay(activeBottomAccent, alignment: .bottom)
            .clipShape(RoundedRectangle(cornerRadius: 8, style: .continuous))
            .overlay(
                RoundedRectangle(cornerRadius: 8, style: .continuous)
                    .strokeBorder(borderColor, lineWidth: space.isActive ? 1 : 0.5)
            )
            .contentShape(RoundedRectangle(cornerRadius: 8, style: .continuous))
        }
        .buttonStyle(TabPressButtonStyle())
        .onHover { hovering in
            isHovered = hovering
        }
        .help(space.tooltipText)
        .contextMenu {
            Button("Switch to \(space.displayTitle)", action: onSelect)
            Divider()
            Button("Rename Space...", action: onRename)
            if space.customName != nil {
                Button("Reset Space Name", action: onResetName)
            }
            if space.isFullScreenSpace {
                Divider()
                Button("Exit Full Screen", action: onExitFullScreen)
            }
        }
    }

    @ViewBuilder
    private var backgroundView: some View {
        if space.isActive {
            Color.accentColor.opacity(0.22)
        } else if isHovered {
            Color.primary.opacity(0.11)
        } else {
            Color.primary.opacity(0.045)
        }
    }

    private var borderColor: Color {
        if space.isActive {
            return Color.accentColor.opacity(0.65)
        } else if isHovered {
            return Color.primary.opacity(0.18)
        } else {
            return Color.primary.opacity(0.07)
        }
    }

    @ViewBuilder
    private var activeBottomAccent: some View {
        if space.isActive {
            Capsule()
                .fill(Color.accentColor)
                .frame(width: 18, height: 2)
                .padding(.bottom, 1)
        }
    }
}

private struct WindowTabButton: View {
    let item: WindowItem
    let maxTabWidth: CGFloat
    let compactMode: Bool
    let showCloseOnHover: Bool
    let onSelect: () -> Void
    let onClose: () -> Void
    let onMinimize: () -> Void
    let onHideApp: () -> Void
    let onExcludeApp: () -> Void
    let onQuitApp: () -> Void

    @State private var isHovered: Bool = false

    private var tooltipText: String {
        if item.displayTitle == item.appName {
            return item.appName
        }
        return "\(item.appName) — \(item.displayTitle)"
    }

    var body: some View {
        HStack(spacing: 4) {
            Button(action: onSelect) {
                HStack(spacing: 6) {
                    ZStack(alignment: .bottomTrailing) {
                        Image(nsImage: item.appIcon)
                            .resizable()
                            .interpolation(.high)
                            .frame(width: compactMode ? 14 : 16, height: compactMode ? 14 : 16)

                        if item.isMinimized {
                            Circle()
                                .fill(Color.orange)
                                .frame(width: 6, height: 6)
                                .overlay(Circle().stroke(Color.black.opacity(0.35), lineWidth: 0.5))
                        }
                    }

                    Text(item.displayTitle)
                        .font(.system(size: compactMode ? 11.5 : 12, weight: item.isActive ? .semibold : .medium))
                        .foregroundStyle(item.isActive ? .primary : .secondary)
                        .lineLimit(1)
                        .truncationMode(.tail)
                }
                .contentShape(Rectangle())
            }
            .buttonStyle(TabPressButtonStyle())

            if showCloseOnHover && isHovered {
                Button(action: onClose) {
                    Image(systemName: "xmark")
                        .font(.system(size: 9, weight: .bold))
                        .foregroundStyle(.secondary)
                        .frame(width: 15, height: 15)
                        .background(Color.primary.opacity(0.12))
                        .clipShape(Circle())
                }
                .buttonStyle(.plain)
                .help("Close window")
            }
        }
        .padding(.horizontal, compactMode ? 8 : 10)
        .padding(.vertical, compactMode ? 4 : 5)
        .frame(maxWidth: maxTabWidth)
        .background(backgroundView)
        .overlay(activeBottomAccent, alignment: .bottom)
        .clipShape(RoundedRectangle(cornerRadius: 8, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: 8, style: .continuous)
                .strokeBorder(borderColor, lineWidth: item.isActive ? 1 : 0.5)
        )
        .opacity(item.isMinimized ? 0.65 : 1.0)
        .contentShape(RoundedRectangle(cornerRadius: 8, style: .continuous))
        .onHover { hovering in
            isHovered = hovering
        }
        .help(tooltipText)
        .contextMenu {
            Button("Focus Window", action: onSelect)
            Button(item.isMinimized ? "Restore Window" : "Minimize Window", action: onMinimize)
            Button("Close Window", action: onClose)
            Divider()
            Button("Hide \(item.appName)", action: onHideApp)
            if item.bundleIdentifier != nil {
                Button("Exclude \(item.appName) from Bar", action: onExcludeApp)
            }
            Divider()
            Button("Quit \(item.appName)", action: onQuitApp)
        }
    }

    @ViewBuilder
    private var backgroundView: some View {
        if item.isActive {
            Color.accentColor.opacity(0.22)
        } else if isHovered {
            Color.primary.opacity(0.11)
        } else {
            Color.primary.opacity(0.045)
        }
    }

    private var borderColor: Color {
        if item.isActive {
            return Color.accentColor.opacity(0.65)
        } else if isHovered {
            return Color.primary.opacity(0.18)
        } else {
            return Color.primary.opacity(0.07)
        }
    }

    @ViewBuilder
    private var activeBottomAccent: some View {
        if item.isActive {
            Capsule()
                .fill(Color.accentColor)
                .frame(width: 18, height: 2)
                .padding(.bottom, 1)
        }
    }
}

private struct TabPressButtonStyle: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .scaleEffect(configuration.isPressed ? 0.96 : 1.0)
            .opacity(configuration.isPressed ? 0.85 : 1.0)
            .animation(.easeOut(duration: 0.08), value: configuration.isPressed)
    }
}
