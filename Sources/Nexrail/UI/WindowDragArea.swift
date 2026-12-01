import AppKit
import SwiftUI

struct WindowDragArea: NSViewRepresentable {
    var useHandCursor: Bool = false
    var onDoubleClick: (() -> Void)? = nil

    func makeNSView(context: Context) -> WindowDragNSView {
        let view = WindowDragNSView()
        view.useHandCursor = useHandCursor
        view.onDoubleClick = onDoubleClick
        return view
    }

    func updateNSView(_ nsView: WindowDragNSView, context: Context) {
        nsView.useHandCursor = useHandCursor
        nsView.onDoubleClick = onDoubleClick
        nsView.window?.invalidateCursorRects(for: nsView)
    }
}

final class WindowDragNSView: NSView {
    var useHandCursor: Bool = false
    var onDoubleClick: (() -> Void)?

    override func acceptsFirstMouse(for event: NSEvent?) -> Bool {
        true
    }

    override var mouseDownCanMoveWindow: Bool {
        true
    }

    override func resetCursorRects() {
        if useHandCursor {
            addCursorRect(bounds, cursor: .openHand)
        }
    }

    override func mouseDown(with event: NSEvent) {
        if event.clickCount == 2, let onDoubleClick {
            onDoubleClick()
            return
        }
        window?.performDrag(with: event)
    }
}
