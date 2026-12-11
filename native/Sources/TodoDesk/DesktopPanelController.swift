import AppKit
import SwiftUI

/// Whether a full-screen window covers the screen the sticker is on.
enum PanelVisibility {
    /// `window` uses Quartz coordinates (origin at the top-left of the main display).
    /// `screen` is an AppKit frame. A window on another display does not count.
    static func covers(screen: NSRect, window: NSRect, primaryHeight: CGFloat) -> Bool {
        let appKit = NSRect(
            x: window.origin.x,
            y: primaryHeight - window.origin.y - window.height,
            width: window.width,
            height: window.height
        )
        guard appKit.width >= screen.width - 2, appKit.height >= screen.height - 2 else { return false }
        return abs(appKit.minX - screen.minX) < 8 && abs(appKit.minY - screen.minY) < 8
    }

    /// Full-screen app windows sit at the normal level, or just above it. Desktop and this
    /// sticker are below 0, so a screen-sized desktop window must not count. The Dock keeps
    /// its own screen-sized window at the Dock level; the menu bar sits above that. Neither is
    /// an app going full screen.
    static func screenIsCovered(screen: NSRect, windows: [[String: Any]], primaryHeight: CGFloat) -> Bool {
        let dock = Int(CGWindowLevelForKey(.dockWindow))
        for window in windows {
            guard let layer = window[kCGWindowLayer as String] as? Int, layer >= 0, layer < dock else { continue }
            if let alpha = window[kCGWindowAlpha as String] as? Double, alpha <= 0 { continue }
            guard let bounds = window[kCGWindowBounds as String] as? [String: Any],
                  let x = bounds["X"] as? Double,
                  let y = bounds["Y"] as? Double,
                  let width = bounds["Width"] as? Double,
                  let height = bounds["Height"] as? Double else { continue }
            let quartz = NSRect(x: x, y: y, width: width, height: height)
            if covers(screen: screen, window: quartz, primaryHeight: primaryHeight) {
                return true
            }
        }
        return false
    }
}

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
    private var workspaceObservers: [NSObjectProtocol] = []
    private let frameKey = "TodoDesk.panelFrame"
    private let sizeKey = "TodoDesk.panelSize"
    private let levelKey = "TodoDesk.panelLevel"
    static let minSize = NSSize(width: 280, height: 300)
    static let maxSize = NSSize(width: 720, height: 1100)

    /// Just under ordinary windows. The desktop-icon band belongs to Finder and WindowServer;
    /// on a second display it often only draws underneath a full-screen space.
    static let desktopLevel = NSWindow.Level(rawValue: Int(CGWindowLevelForKey(.normalWindow)) - 1)
    /// Every normal space, including while another app is frontmost. Not a full-screen space:
    /// `canJoinAllApplications` would follow another app into full screen.
    static let desktopBehavior: NSWindow.CollectionBehavior = [
        .canJoinAllSpaces, .stationary, .ignoresCycle, .fullScreenNone
    ]
    static let floatingBehavior: NSWindow.CollectionBehavior = [
        .canJoinAllSpaces, .stationary, .ignoresCycle, .fullScreenNone
    ]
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
        observeSpaces()
        if state.showDesktopPanel {
            updateVisibility()
        }
    }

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
            panel.level = Self.desktopLevel
            panel.collectionBehavior = Self.desktopBehavior
        case .floating:
            panel.level = .floating
            panel.collectionBehavior = Self.floatingBehavior
        }
    }

    func setVisible(_ visible: Bool) {
        if visible {
            updateVisibility()
        } else {
            panel?.orderOut(nil)
        }
    }

    private func observeSpaces() {
        guard workspaceObservers.isEmpty else { return }
        let names: [Notification.Name] = [
            NSWorkspace.didActivateApplicationNotification,
            NSWorkspace.activeSpaceDidChangeNotification
        ]
        for name in names {
            workspaceObservers.append(NSWorkspace.shared.notificationCenter.addObserver(
                forName: name,
                object: nil,
                queue: .main
            ) { [weak self] _ in
                MainActor.assumeIsolated {
                    self?.updateVisibility()
                }
            })
        }
    }

    /// Hide on the display that actually went full screen. Another display's full-screen app
    /// must not dismiss a sticker parked on the built-in screen.
    private func updateVisibility() {
        guard state?.showDesktopPanel == true else {
            panel?.orderOut(nil)
            return
        }
        guard let panel = ensurePanel() else { return }
        if screenIsCovered {
            panel.orderOut(nil)
        } else {
            panel.orderFrontRegardless()
        }
    }

    private var screenIsCovered: Bool {
        guard let screen = screenForPanel()?.frame else { return false }
        let primaryHeight = NSScreen.screens.first?.frame.height ?? screen.height
        let windows = CGWindowListCopyWindowInfo([.optionOnScreenOnly], kCGNullWindowID) as? [[String: Any]] ?? []
        return PanelVisibility.screenIsCovered(screen: screen, windows: windows, primaryHeight: primaryHeight)
    }

    private func screenForPanel() -> NSScreen? {
        guard let panel else { return nil }
        if let screen = panel.screen { return screen }
        let frame = panel.frame
        return NSScreen.screens.max { lhs, rhs in
            Self.area(lhs.frame.intersection(frame)) < Self.area(rhs.frame.intersection(frame))
        }
    }

    private static func area(_ rect: NSRect) -> CGFloat {
        guard !rect.isNull, !rect.isEmpty else { return 0 }
        return rect.width * rect.height
    }

    deinit {
        for observer in workspaceObservers {
            NSWorkspace.shared.notificationCenter.removeObserver(observer)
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
        panel.level = Self.desktopLevel
        panel.collectionBehavior = Self.desktopBehavior
        panel.isReleasedWhenClosed = false
        panel.isOpaque = false
        panel.backgroundColor = .clear
        panel.hasShadow = true
        panel.hidesOnDeactivate = false
        panel.canHide = false
        panel.animationBehavior = .none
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
    private var displayAtStart: UInt32?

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
        displayAtStart = Self.displayID(for: window.frame)
    }

    func drag(to mouseLocation: NSPoint) {
        guard let window else { return }
        let screens = NSScreen.screens.map(\.visibleFrame)
        let visible = (window.screen ?? NSScreen.main)?.visibleFrame ?? NSRect(x: 0, y: 0, width: 0, height: 0)
        let origin = PanelDragView.origin(
            anchor: dragOrigin,
            dragStart: dragStart,
            mouseLocation: mouseLocation,
            windowSize: window.frame.size,
            visible: visible,
            screens: screens
        )
        window.setFrameOrigin(origin)
    }

    override func mouseUp(with event: NSEvent) {
        moveOntoTheScreenItLandedOn()
        onDragEnd?()
    }

    /// Where the window goes: the anchor plus the pointer offset.
    /// One screen keeps the window inside it. Extra screens let it cross onto the display under the pointer.
    static func origin(
        anchor: NSPoint,
        dragStart: NSPoint,
        mouseLocation: NSPoint,
        windowSize: NSSize,
        visible: NSRect,
        screens: [NSRect] = []
    ) -> NSPoint {
        var origin = anchor
        origin.x += mouseLocation.x - dragStart.x
        origin.y += mouseLocation.y - dragStart.y
        let frames = (screens.isEmpty ? [visible] : screens).filter { $0.width > 0 && $0.height > 0 }
        guard !frames.isEmpty else { return origin }
        let proposed = NSRect(origin: origin, size: windowSize)
        if frames.contains(where: { $0.contains(proposed) }) {
            return origin
        }
        if frames.filter({ $0.intersects(proposed) }).count >= 2 {
            return origin
        }
        let home = frames.first(where: { $0.contains(mouseLocation) })
            ?? frames.min(by: { distance($0, mouseLocation) < distance($1, mouseLocation) })
            ?? frames[0]
        return clamp(origin, size: windowSize, to: home)
    }

    private static func clamp(_ origin: NSPoint, size: NSSize, to visible: NSRect) -> NSPoint {
        guard visible.width > 0, visible.height > 0 else { return origin }
        let maxX = max(visible.minX, visible.maxX - size.width)
        let maxY = max(visible.minY, visible.maxY - size.height)
        return NSPoint(
            x: min(max(origin.x, visible.minX), maxX),
            y: min(max(origin.y, visible.minY), maxY)
        )
    }

    private static func distance(_ rect: NSRect, _ point: NSPoint) -> CGFloat {
        let dx = max(rect.minX - point.x, point.x - rect.maxX, 0)
        let dy = max(rect.minY - point.y, point.y - rect.maxY, 0)
        return (dx * dx) + (dy * dy)
    }

    /// A desktop-level window keeps the screen it was first shown on until it is ordered out and in again.
    private func moveOntoTheScreenItLandedOn() {
        guard let window else { return }
        guard let displayAtStart, let landed = Self.displayID(for: window.frame), landed != displayAtStart else { return }
        let frame = window.frame
        window.orderOut(nil)
        window.setFrame(frame, display: true)
        window.orderFrontRegardless()
    }

    private static func displayID(for frame: NSRect) -> UInt32? {
        let screen = NSScreen.screens.max { lhs, rhs in
            area(lhs.frame.intersection(frame)) < area(rhs.frame.intersection(frame))
        }
        guard let number = screen?.deviceDescription[NSDeviceDescriptionKey("NSScreenNumber")] as? NSNumber else { return nil }
        return number.uint32Value
    }

    private static func area(_ rect: NSRect) -> CGFloat {
        guard !rect.isNull, !rect.isEmpty else { return 0 }
        return rect.width * rect.height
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
