import AppKit
import SwiftUI

/// The board in a normal window, laid out like the web page: the section title on the left, its cards on the right.
@MainActor
final class DesktopWindowController: NSObject, NSWindowDelegate {
    private var window: NSWindow?
    private weak var state: AppState?
    private let frameKey = "TodoDesk.windowFrame"
    private var boardToken: ObserverToken?

    func configure(state: AppState) {
        self.state = state
        // A callback list, not a Combine subscription: a subscription holds the publisher, which
        // holds AppState, and the delayed callback then touches a freed object (see the crash in
        // ~/Library/Logs/DiagnosticReports). A plain list of observers has no such cycle.
        boardToken = state.addBoardObserver { [weak self] in
            self?.refresh()
        }
    }

    deinit {
        boardToken?.cancel()
    }

    func show(page: DesktopPage = .board) {
        guard let state else { return }
        state.refresh()
        state.page = page
        let window = ensureWindow()
        NSApp.activate(ignoringOtherApps: true)
        window.makeKeyAndOrderFront(nil)
    }

    func toggle() {
        if let window, window.isVisible {
            window.orderOut(nil)
        } else {
            show()
        }
    }

    var isVisible: Bool { window?.isVisible ?? false }

    /// The window, for the tests.
    var windowForTest: NSWindow? { window }


    private func ensureWindow() -> NSWindow {
        if let window {
            return window
        }
        guard let state else {
            return NSWindow()
        }

        let window = NSWindow(
            contentRect: NSRect(x: 0, y: 0, width: 1040, height: 760),
            styleMask: [.titled, .closable, .miniaturizable, .resizable, .fullSizeContentView],
            backing: .buffered,
            defer: false
        )
        // NSWindow releases itself when closed by default. This controller keeps a strong
        // reference to the window, so a closed window would leave it pointing at freed memory
        // and the next click on the menu bar icon would crash in objc_retain.
        window.isReleasedWhenClosed = false
        window.title = "ToDo"
        window.titlebarAppearsTransparent = true
        window.titleVisibility = .hidden
        window.minSize = NSSize(width: 760, height: 460)
        window.tabbingMode = .disallowed
        window.delegate = self
        let content = NSView(frame: NSRect(origin: .zero, size: window.frame.size))
        let hosting = NSHostingView(rootView: DesktopWindowView(state: state))
        hosting.frame = content.bounds
        hosting.autoresizingMask = [.width, .height]
        hosting.sizingOptions = []
        content.addSubview(hosting)
        window.contentView = content
        self.window = window

        if let saved = UserDefaults.standard.string(forKey: frameKey).map(NSRectFromString) {
            window.setFrame(saved, display: false)
        } else {
            window.center()
        }
        return window
    }

    private func refresh() {
        guard let window, let state else { return }
        window.title = state.boardTitle
    }

    func windowDidMove(_ notification: Notification) {
        guard let window else { return }
        UserDefaults.standard.set(NSStringFromRect(window.frame), forKey: frameKey)
    }

    func windowDidResize(_ notification: Notification) {
        guard let window else { return }
        UserDefaults.standard.set(NSStringFromRect(window.frame), forKey: frameKey)
    }
}
