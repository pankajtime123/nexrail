import AppKit
import Combine
import SwiftUI

final class FloatingPanel: NSPanel {
    var allowKeyFocus: Bool = false

    override var canBecomeKey: Bool { allowKeyFocus }
    override var canBecomeMain: Bool { false }
}

final class ClickThroughHostingView<Content: View>: NSHostingView<Content> {
    override func acceptsFirstMouse(for event: NSEvent?) -> Bool {
        true
    }
}

@MainActor
final class FloatingBarController: ObservableObject {
    static let shared = FloatingBarController()

    @Published var isManuallyHidden: Bool = false {
        didSet { updateVisibilityAndLayout() }
    }

    @Published var isSearchExpanded: Bool = false {
        didSet {
            panel?.allowKeyFocus = isSearchExpanded
            if isSearchExpanded {
                panel?.makeKeyAndOrderFront(nil)
                NSApp.activate(ignoringOtherApps: true)
            } else {
                panel?.resignKey()
            }
            updateVisibilityAndLayout()
        }
    }

    @Published var availableMaxBarWidth: CGFloat = 1200

    private var panel: FloatingPanel?
    private var hostingView: ClickThroughHostingView<AnyView>?
    private var cancellables = Set<AnyCancellable>()
    private var screenObserver: NSObjectProtocol?
    private var moveObserver: NSObjectProtocol?
    private var isProgrammaticMove: Bool = false
    private let openSettingsAction: () -> Void = {
        SettingsWindowController.shared.show()
    }

    private init() {
        setupPanel()
        setupBindings()
        updateVisibilityAndLayout()
    }

    deinit {
        if let screenObserver {
            NotificationCenter.default.removeObserver(screenObserver)
        }
        if let moveObserver {
            NotificationCenter.default.removeObserver(moveObserver)
        }
    }

    func toggleVisibility() {
        isManuallyHidden.toggle()
    }

    func showBar() {
        isManuallyHidden = false
    }

    func resetPosition() {
        AppSettings.shared.resetPosition()
        updateVisibilityAndLayout()
    }

    private func setupPanel() {
        let panel = FloatingPanel(
            contentRect: NSRect(x: 0, y: 0, width: 640, height: 42),
            styleMask: [.borderless, .nonactivatingPanel],
            backing: .buffered,
            defer: false
        )
        panel.level = .statusBar
        panel.collectionBehavior = [
            .canJoinAllSpaces,
            .fullScreenAuxiliary,
            .stationary,
            .ignoresCycle
        ]
        panel.isOpaque = false
        panel.backgroundColor = .clear
        panel.hasShadow = true
        panel.hidesOnDeactivate = false
        panel.isMovableByWindowBackground = false
        panel.acceptsMouseMovedEvents = true

        let rootView = TabBarView(
            spaceManager: SpaceManager.shared,
            windowManager: WindowManager.shared,
            settings: AppSettings.shared,
            barController: self,
            onOpenSettings: openSettingsAction
        )
        let hosting = ClickThroughHostingView(rootView: AnyView(rootView))
        hosting.translatesAutoresizingMaskIntoConstraints = false
        panel.contentView = hosting

        self.panel = panel
        self.hostingView = hosting
    }

    private func setupBindings() {
        SpaceManager.shared.$spaces
            .receive(on: RunLoop.main)
            .sink { [weak self] _ in
                self?.updateVisibilityAndLayout()
            }
            .store(in: &cancellables)

        WindowManager.shared.$windows
            .receive(on: RunLoop.main)
            .sink { [weak self] _ in
                self?.updateVisibilityAndLayout()
            }
            .store(in: &cancellables)

        WindowManager.shared.$isFrontmostFullScreen
            .receive(on: RunLoop.main)
            .sink { [weak self] _ in
                self?.updateVisibilityAndLayout()
            }
            .store(in: &cancellables)

        WindowManager.shared.$hasAccessibilityPermission
            .receive(on: RunLoop.main)
            .sink { [weak self] _ in
                self?.updateVisibilityAndLayout()
            }
            .store(in: &cancellables)

        AppSettings.shared.objectWillChange
            .receive(on: RunLoop.main)
            .sink { [weak self] _ in
                DispatchQueue.main.async {
                    self?.updateVisibilityAndLayout()
                }
            }
            .store(in: &cancellables)

        screenObserver = NotificationCenter.default.addObserver(
            forName: NSApplication.didChangeScreenParametersNotification,
            object: nil,
            queue: .main
        ) { [weak self] _ in
            Task { @MainActor in
                self?.updateVisibilityAndLayout()
            }
        }

        if let panel {
            moveObserver = NotificationCenter.default.addObserver(
                forName: NSWindow.didMoveNotification,
                object: panel,
                queue: .main
            ) { [weak self] _ in
                Task { @MainActor in
                    self?.handlePanelDidMove()
                }
            }
        }
    }

    private func handlePanelDidMove() {
        guard !isProgrammaticMove, let panel else { return }
        let settings = AppSettings.shared
        settings.hasCustomPosition = true
        settings.customCenterX = Double(panel.frame.midX)
        settings.customTopY = Double(panel.frame.maxY)
    }

    func updateVisibilityAndLayout() {
        guard let panel, let hostingView else { return }
        let settings = AppSettings.shared
        let manager = WindowManager.shared

        let shouldHideForFullScreen = settings.hideWhenFullScreen && manager.isFrontmostFullScreen
        if isManuallyHidden || shouldHideForFullScreen {
            panel.orderOut(nil)
            return
        }

        let targetScreen: NSScreen?
        if settings.hasCustomPosition {
            let savedPoint = NSPoint(x: settings.customCenterX, y: settings.customTopY - 16)
            targetScreen = NSScreen.screens.first(where: { NSMouseInRect(savedPoint, $0.frame, false) })
                ?? NSScreen.main
                ?? NSScreen.screens.first
        } else {
            targetScreen = activeScreen() ?? NSScreen.main ?? NSScreen.screens.first
        }
        guard let screen = targetScreen else { return }

        let visibleFrame = screen.visibleFrame
        let maxBarWidth = max(360, visibleFrame.width - 28)
        if abs(availableMaxBarWidth - maxBarWidth) > 1 {
            availableMaxBarWidth = maxBarWidth
        }
        let barHeight: CGFloat = settings.compactMode ? 36 : 42

        hostingView.layoutSubtreeIfNeeded()
        let fittingWidth = hostingView.fittingSize.width
        let targetWidth = min(maxBarWidth, max(240, fittingWidth))

        let originX: CGFloat
        let originY: CGFloat

        if settings.hasCustomPosition {
            let rawX = CGFloat(settings.customCenterX) - (targetWidth / 2)
            let rawY = CGFloat(settings.customTopY) - barHeight
            let minX = screen.frame.minX + 4
            let maxX = max(minX, screen.frame.maxX - targetWidth - 4)
            let minY = screen.frame.minY + 4
            let maxY = max(minY, visibleFrame.maxY - barHeight)
            originX = min(max(rawX, minX), maxX)
            originY = min(max(rawY, minY), maxY)
        } else {
            originX = visibleFrame.midX - (targetWidth / 2)
            originY = visibleFrame.maxY - barHeight - CGFloat(settings.topOffset)
        }

        let newFrame = NSRect(x: round(originX), y: round(originY), width: round(targetWidth), height: barHeight)

        if panel.frame != newFrame {
            isProgrammaticMove = true
            panel.setFrame(newFrame, display: true)
            isProgrammaticMove = false
        }

        if !panel.isVisible {
            panel.orderFrontRegardless()
        }
    }

    private func activeScreen() -> NSScreen? {
        let mouseLocation = NSEvent.mouseLocation
        if let screenWithMouse = NSScreen.screens.first(where: { NSMouseInRect(mouseLocation, $0.frame, false) }) {
            return screenWithMouse
        }
        return NSScreen.main
    }
}
