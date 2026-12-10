import AppKit
import Combine
import SwiftUI

@MainActor
final class MenuBarController: NSObject, NSPopoverDelegate {
    private let statusItem: NSStatusItem
    private let popover = NSPopover()
    private let state: AppState
    private var cancellable: AnyCancellable?
    private var lastClosedAt: Date?

    init(state: AppState) {
        self.state = state
        self.statusItem = NSStatusBar.system.statusItem(withLength: NSStatusItem.variableLength)
        super.init()

        if let button = statusItem.button {
            let image = NSImage(systemSymbolName: "checklist", accessibilityDescription: "ToDo")
            image?.isTemplate = true
            button.image = image
            button.imagePosition = .imageLeading
            button.font = NSFont.monospacedDigitSystemFont(ofSize: 11.5, weight: .medium)
            button.target = self
            button.action = #selector(togglePopover(_:))
        }

        let hosting = NSHostingController(rootView: MenuView(state: state))
        hosting.view.frame = NSRect(x: 0, y: 0, width: 372, height: 560)
        popover.contentViewController = hosting
        popover.contentSize = NSSize(width: 372, height: 560)
        popover.behavior = .transient
        popover.animates = true
        popover.delegate = self

        cancellable = state.$board
            .receive(on: RunLoop.main)
            .sink { [weak self] _ in self?.updateStatusItem() }
        updateStatusItem()
    }

    private func updateStatusItem() {
        guard let button = statusItem.button else { return }
        let count = state.openCount
        button.title = count > 0 ? " \(count)" : ""
        button.toolTip = "\(state.openCount) 项未完成 · 今天 \(state.todayCount)"
    }

    @objc private func togglePopover(_ sender: Any?) {
        if popover.isShown {
            popover.performClose(sender)
            return
        }
        if let lastClosedAt, Date().timeIntervalSince(lastClosedAt) < 0.25 {
            return
        }
        showPopover()
    }

    func popoverDidClose(_ notification: Notification) {
        lastClosedAt = Date()
    }

    func showPopover() {
        state.refresh()
        guard let button = statusItem.button else { return }
        NSApp.activate(ignoringOtherApps: true)
        popover.show(relativeTo: button.bounds, of: button, preferredEdge: .minY)
        popover.contentViewController?.view.window?.makeKey()
    }
}
