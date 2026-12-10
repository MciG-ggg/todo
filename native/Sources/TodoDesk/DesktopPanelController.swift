import AppKit
import SwiftUI

@MainActor
final class DesktopPanelController: NSObject, NSWindowDelegate {
    enum Level: String {
        case desktop
        case floating

        var title: String {
            switch self {
            case .desktop: return "桌面层"
            case .floating: return "悬浮层"
            }
        }
    }

    private var panel: NSPanel?
    private weak var state: AppState?
    private var container: NSView?
    private var dragHandle: PanelDragView?
    private var resizeHandle: PanelResizeView?
    private var workspaceObserver: NSObjectProtocol?
    private let frameKey = "TodoDesk.panelFrame"
    private let sizeKey = "TodoDesk.panelSize"
    private let levelKey = "TodoDesk.panelLevel"
    static let minSize = NSSize(width: 280, height: 300)
    static let maxSize = NSSize(width: 720, height: 1100)
    private var panelSize: NSSize {
        let width = UserDefaults.standard.double(forKey: sizeKey)
        let height = UserDefaults.standard.double(forKey: "\(sizeKey).height")
        guard width > 0, height > 0 else { return NSSize(width: 336, height: 468) }
        let size = NSSize(width: width, height: height > 0 ? height : 468)
        return NSSize(
            width: min(max(size.width, Self.minSize.width), Self.maxSize.width),
            height: min(max(size.height, Self.minSize.height), Self.maxSize.height)
        )
    }

    func configure(state: AppState) {
        self.state = state
        observeFrontmostApp()
        if state.showDesktopPanel {
            show()
        }
    }

    /// Desktop level sits below every app window, so a transparent window shows the panel through
    /// it. Floating level stays on top of app windows instead.
    var level: Level {
        get { Level(rawValue: UserDefaults.standard.string(forKey: levelKey) ?? "") ?? .desktop }
        set {
            UserDefaults.standard.set(newValue.rawValue, forKey: levelKey)
            applyLevel()
            updateVisibility()
        }
    }

    private func applyLevel() {
        guard let panel else { return }
        switch level {
        case .desktop:
            panel.level = NSWindow.Level(rawValue: Int(CGWindowLevelForKey(.desktopIconWindow)) + 1)
            panel.collectionBehavior = [.stationary, .ignoresCycle]
        case .floating:
            panel.level = .floating
            panel.collectionBehavior = [.canJoinAllSpaces, .stationary, .ignoresCycle]
        }
    }

    func setVisible(_ visible: Bool) {
        if visible {
            if !frontmostAppIsFullScreen { show() }
        } else {
            panel?.orderOut(nil)
        }
    }

    /// The panel lives on the desktop, so it steps aside when a full screen app is in front:
    /// otherwise it shows through a transparent full screen window.
    private func observeFrontmostApp() {
        workspaceObserver = NSWorkspace.shared.notificationCenter.addObserver(
            forName: NSWorkspace.didActivateApplicationNotification,
            object: nil,
            queue: .main
        ) { [weak self] _ in
            MainActor.assumeIsolated {
                self?.updateVisibility()
            }
        }
    }

    private func updateVisibility() {
        guard let state else { return }
        guard state.showDesktopPanel else {
            panel?.orderOut(nil)
            return
        }
        // In floating mode the panel is meant to be on top, full screen app or not.
        if level == .floating {
            panel?.orderFrontRegardless()
            return
        }
        if frontmostAppIsFullScreen {
            panel?.orderOut(nil)
        } else {
            panel?.orderFrontRegardless()
        }
    }

    private var frontmostAppIsFullScreen: Bool {
        guard let frontmost = NSWorkspace.shared.frontmostApplication else { return false }
        guard frontmost.processIdentifier != ProcessInfo.processInfo.processIdentifier else { return false }
        let windowList = CGWindowListCopyWindowInfo([.optionOnScreenOnly], kCGNullWindowID) as? [[String: Any]] ?? []
        for window in windowList {
            guard let pid = window[kCGWindowOwnerPID as String] as? Int, pid == frontmost.processIdentifier else { continue }
            guard let bounds = window[kCGWindowBounds as String] as? [String: Any],
                  let width = bounds["Width"] as? Double,
                  let height = bounds["Height"] as? Double else { continue }
            // A full screen window covers one whole screen, menu bar and dock included.
            let coversWholeScreen = NSScreen.screens.contains { screen in
                width >= screen.frame.width && height >= screen.frame.height
            }
            if coversWholeScreen {
                return true
            }
        }
        return false
    }

    deinit {
        if let workspaceObserver {
            NSWorkspace.shared.notificationCenter.removeObserver(workspaceObserver)
        }
    }

    private func show() {
        guard let panel = ensurePanel() else { return }
        panel.orderFrontRegardless()
    }

    private func ensurePanel() -> NSPanel? {
        if let panel { return panel }
        guard let state else { return nil }

        let panel = NSPanel(
            contentRect: NSRect(origin: defaultOrigin(), size: panelSize),
            styleMask: [.borderless, .nonactivatingPanel],
            backing: .buffered,
            defer: false
        )
        // Above the Finder desktop and its icons, below normal app windows: the panel stays on the
        // desktop but still receives clicks and can be dragged.
        panel.level = NSWindow.Level(rawValue: Int(CGWindowLevelForKey(.desktopIconWindow)) + 1)
        // Without canJoinAllSpaces the panel belongs to the space it was made in, so it stays on the
        // desktop and does not follow into a full screen app.
        panel.collectionBehavior = [.stationary, .ignoresCycle]
        panel.isReleasedWhenClosed = false
        panel.isOpaque = false
        panel.backgroundColor = .clear
        panel.hasShadow = true
        panel.hidesOnDeactivate = false
        panel.becomesKeyOnlyIfNeeded = true
        panel.isMovableByWindowBackground = true
        panel.delegate = self
        self.panel = panel
        applyLevel()
        let container = NSView(frame: NSRect(origin: .zero, size: panelSize))
        let hosting = NSHostingView(rootView: DesktopPanelView(state: state))
        hosting.frame = container.bounds
        hosting.autoresizingMask = [.width, .height]
        // The container drives the size; SwiftUI must not push its own size back onto the panel.
        hosting.sizingOptions = []
        container.addSubview(hosting)
        // A plain AppKit view on top of the title strip moves the panel: a SwiftUI drag gesture
        // does not get the mouse in a panel that never becomes key.
        let handle = PanelDragView(frame: NSRect(x: 8, y: panelSize.height - 46, width: panelSize.width - 104, height: 46))
        handle.onDragEnd = { [weak self] in self?.saveFrame() }
        container.addSubview(handle)
        // The bottom-right corner resizes the panel: the borderless panel has no system frame to grab.
        let resize = PanelResizeView(frame: NSRect(x: panelSize.width - 20, y: 0, width: 20, height: 20))
        resize.onResizeEnd = { [weak self] in self?.saveFrame() }
        container.addSubview(resize)
        panel.contentView = container
        self.container = container
        self.dragHandle = handle
        self.resizeHandle = resize

        if let saved = savedFrame(),
           let screen = NSScreen.screens.first(where: { $0.visibleFrame.intersects(saved) }) {
            let visible = screen.visibleFrame
            var frame = saved
            let maxX = max(visible.minX, visible.maxX - frame.width)
            let maxY = max(visible.minY, visible.maxY - frame.height)
            frame.origin.x = min(max(frame.minX, visible.minX), maxX)
            frame.origin.y = min(max(frame.minY, visible.minY), maxY)
            panel.setFrame(frame, display: false)
        }
        applyPanelSize()
        return panel
    }

    /// Keeps the drag and resize handles in their corners after the panel changes size.
    private func applyPanelSize() {
        guard let panel, let container else { return }
        let size = panel.frame.size
        container.frame = NSRect(origin: .zero, size: size)
        dragHandle?.frame = NSRect(x: 8, y: size.height - 46, width: size.width - 104, height: 46)
        resizeHandle?.frame = NSRect(x: size.width - 20, y: 0, width: 20, height: 20)
    }

    private func saveFrame() {
        guard let panel else { return }
        UserDefaults.standard.set(NSStringFromRect(panel.frame), forKey: frameKey)
        UserDefaults.standard.set(panel.frame.width, forKey: sizeKey)
        UserDefaults.standard.set(panel.frame.height, forKey: "\(sizeKey).height")
    }

    private func defaultOrigin() -> NSPoint {
        let screen = NSScreen.main ?? NSScreen.screens.first
        let visible = screen?.visibleFrame ?? NSRect(x: 0, y: 0, width: 1440, height: 900)
        return NSPoint(x: visible.maxX - panelSize.width - 24, y: visible.maxY - panelSize.height - 24)
    }

    private func savedFrame() -> NSRect? {
        guard let text = UserDefaults.standard.string(forKey: frameKey) else { return nil }
        let rect = NSRectFromString(text)
        return rect.width > 50 && rect.height > 50 ? rect : nil
    }

    func windowDidMove(_ notification: Notification) {
        saveFrame()
    }

    func windowDidResize(_ notification: Notification) {
        applyPanelSize()
        saveFrame()
    }
}

/// Moves its window while the mouse is dragged over it.
final class PanelDragView: NSView {
    var onDragEnd: (() -> Void)?

    private var dragOrigin: NSPoint = .zero
    private var dragStart: NSPoint = .zero

    override func mouseDown(with event: NSEvent) {
        beginDrag(at: NSEvent.mouseLocation)
    }

    override func mouseDragged(with event: NSEvent) {
        drag(to: NSEvent.mouseLocation)
    }

    func beginDrag(at mouseLocation: NSPoint) {
        guard let window else { return }
        dragOrigin = window.frame.origin
        dragStart = mouseLocation
    }

    func drag(to mouseLocation: NSPoint) {
        guard let window else { return }
        let visible = (window.screen ?? NSScreen.main)?.visibleFrame ?? NSRect(x: 0, y: 0, width: 0, height: 0)
        let origin = PanelDragView.origin(
            anchor: dragOrigin,
            dragStart: dragStart,
            mouseLocation: mouseLocation,
            windowSize: window.frame.size,
            visible: visible
        )
        window.setFrameOrigin(origin)
    }

    override func mouseUp(with event: NSEvent) {
        onDragEnd?()
    }

    /// Where the window goes: the anchor plus the pointer offset, kept inside the visible screen.
    static func origin(anchor: NSPoint, dragStart: NSPoint, mouseLocation: NSPoint, windowSize: NSSize, visible: NSRect) -> NSPoint {
        var origin = anchor
        origin.x += mouseLocation.x - dragStart.x
        origin.y += mouseLocation.y - dragStart.y
        guard visible.width > 0, visible.height > 0 else { return origin }
        origin.x = min(max(origin.x, visible.minX), visible.maxX - windowSize.width)
        origin.y = min(max(origin.y, visible.minY), visible.maxY - windowSize.height)
        return origin
    }
}

/// Resizes its window while the mouse is dragged over the bottom-right corner.
final class PanelResizeView: NSView {
    var onResizeEnd: (() -> Void)?

    private var dragStart: NSPoint = .zero
    private var startSize: NSSize = .zero

    override func mouseDown(with event: NSEvent) {
        guard let window else { return }
        dragStart = NSEvent.mouseLocation
        startSize = window.frame.size
    }

    override func mouseDragged(with event: NSEvent) {
        guard let window else { return }
        let now = NSEvent.mouseLocation
        let size = PanelResizeView.size(
            from: startSize,
            dragStart: dragStart,
            mouseLocation: now,
            minimum: DesktopPanelController.minSize,
            maximum: DesktopPanelController.maxSize
        )
        var frame = window.frame
        frame.size = size
        window.setFrame(frame, display: true)
    }

    override func mouseUp(with event: NSEvent) {
        onResizeEnd?()
    }

    /// The new size: the start size plus the pointer offset, clamped to the allowed range.
    static func size(from start: NSSize, dragStart: NSPoint, mouseLocation: NSPoint, minimum: NSSize, maximum: NSSize) -> NSSize {
        let width = start.width + (mouseLocation.x - dragStart.x)
        // Screen coordinates grow upwards, so dragging up makes the panel taller.
        let height = start.height + (mouseLocation.y - dragStart.y)
        return NSSize(
            width: min(max(width, minimum.width), maximum.width),
            height: min(max(height, minimum.height), maximum.height)
        )
    }
}
