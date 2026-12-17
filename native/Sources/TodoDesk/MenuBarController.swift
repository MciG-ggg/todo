import AppKit
import SwiftUI

@MainActor
final class MenuBarController: NSObject, NSPopoverDelegate {
    private let statusItem: NSStatusItem
    private let popover = NSPopover()
    private let state: AppState
    private var lastClosedAt: Date?
    private var boardToken: ObserverToken?
    private var settingsToken: ObserverToken?
    /// Tests can observe the result instead of opening a modal alert.
    var readingOutcomeHandlerForTest: ((AppState.ReadingOutcome) -> Void)?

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
            button.sendAction(on: [.leftMouseUp, .rightMouseUp])
        }

        let hosting = NSHostingController(rootView: MenuView(state: state))
        hosting.view.frame = NSRect(x: 0, y: 0, width: 372, height: 560)
        popover.contentViewController = hosting
        popover.contentSize = NSSize(width: 372, height: 560)
        popover.behavior = .transient
        popover.animates = true
        popover.delegate = self

        // Observers, not a Combine subscription: a subscription holds the publisher, which holds
        // AppState, and the delayed callback then touches a freed object.
        boardToken = state.addBoardObserver { [weak self] in
            self?.updateStatusItem()
        }
        settingsToken = state.addSettingsObserver { [weak self] in
            self?.updateStatusItem()
        }
        updateStatusItem()
    }

    private func updateStatusItem() {
        guard let button = statusItem.button else { return }
        let scope = state.countMode == .today ? "今天" : "全部"
        guard state.board != nil else {
            button.title = ""
            button.toolTip = "正在连接看板"
            return
        }
        let counts = state.statusCounts
        button.title = " \(counts.done)/\(counts.undone)"
        button.toolTip = "\(scope) · 已做 \(counts.done) · 未做 \(counts.undone) · 点一下看列表，右键更多"
    }

    /// The right-click menu: what the number counts, the board window, the desktop panel, and quitting.
    private func buildMenu() -> NSMenu {
        let menu = NSMenu()
        let scope = NSMenuItem(title: "数字口径", action: nil, keyEquivalent: "")
        scope.submenu = NSMenu()
        for mode in CountMode.allCases {
            let item = NSMenuItem(title: mode.title, action: #selector(setCountMode(_:)), keyEquivalent: "")
            item.target = self
            item.representedObject = mode.rawValue
            item.state = state.countMode == mode ? .on : .off
            scope.submenu?.addItem(item)
        }
        menu.addItem(scope)
        menu.addItem(.separator())

        let windowItem = NSMenuItem(title: "打开看板窗口", action: #selector(openWindow), keyEquivalent: "")
        windowItem.target = self
        menu.addItem(windowItem)

        let readingItem = NSMenuItem(title: "阅读清单…", action: #selector(openReading), keyEquivalent: "")
        readingItem.target = self
        menu.addItem(readingItem)

        let addReadingItem = NSMenuItem(
            title: "从剪贴板添加链接…",
            action: #selector(addReadingFromClipboard),
            keyEquivalent: ""
        )
        addReadingItem.target = self
        menu.addItem(addReadingItem)

        let listItem = NSMenuItem(title: "快速列表", action: #selector(showList), keyEquivalent: "")
        listItem.target = self
        menu.addItem(listItem)

        let settingsItem = NSMenuItem(title: "设置…", action: #selector(openSettings), keyEquivalent: ",")
        settingsItem.target = self
        menu.addItem(settingsItem)

        let panelItem = NSMenuItem(
            title: state.showDesktopPanel ? "收桌面贴片" : "显示桌面贴片",
            action: #selector(togglePanel),
            keyEquivalent: ""
        )
        panelItem.target = self
        menu.addItem(panelItem)
        menu.addItem(.separator())

        let quitItem = NSMenuItem(title: "退出 TodoDesk", action: #selector(quit), keyEquivalent: "q")
        quitItem.target = self
        menu.addItem(quitItem)
        return menu
    }

    deinit {
        boardToken?.cancel()
        settingsToken?.cancel()
    }

    @objc private func setCountMode(_ sender: NSMenuItem) {
        guard let raw = sender.representedObject as? String, let mode = CountMode(rawValue: raw) else { return }
        state.setCountMode(mode)
    }

    @objc private func openWindow() {
        state.windowController?.show(page: .board)
    }

    @objc private func openReading() {
        state.openReading()
    }

    /// Takes the link in the clipboard, adds it through POST /api/reading, and reports the result in an alert so a
    /// menu-bar click never fails silently.
    @objc private func addReadingFromClipboard() {
        Task { @MainActor [weak self] in
            guard let self else { return }
            let outcome = await self.state.addReadingFromClipboard()
            if let handler = self.readingOutcomeHandlerForTest {
                handler(outcome)
            } else {
                self.presentReadingOutcome(outcome)
            }
        }
    }

    private func presentReadingOutcome(_ outcome: AppState.ReadingOutcome) {
        let alert = NSAlert()
        switch outcome {
        case .added(let entry):
            alert.alertStyle = .informational
            alert.messageText = "已加入阅读清单"
            let source = entry.source?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
            alert.informativeText = source.isEmpty ? entry.title : "\(entry.title)\n\(source)"
        case .batch(let added, let failures):
            alert.alertStyle = failures.isEmpty ? .informational : .warning
            alert.messageText = "批量添加完成"
            var lines = ["成功 \(added.count) 条，失败 \(failures.count) 条"]
            if !added.isEmpty {
                lines.append("成功：" + added.map(\.title).joined(separator: "、"))
            }
            for failure in failures {
                lines.append("失败：\(failure.url)\n\(failure.message)")
            }
            alert.informativeText = lines.joined(separator: "\n\n")
        case .failed(let message):
            alert.alertStyle = .warning
            alert.messageText = "没加进去"
            alert.informativeText = message
        }
        alert.addButton(withTitle: "好")
        NSApp.activate(ignoringOtherApps: true)
        alert.runModal()
    }

    @objc private func showList() {
        showPopover()
    }

    @objc private func openSettings() {
        state.windowController?.show(page: .settings)
    }

    @objc private func togglePanel() {
        state.showDesktopPanel.toggle()
    }

    @objc private func quit() {
        NSApp.terminate(nil)
    }

    @objc private func togglePopover(_ sender: Any?) {
        // A right click opens the menu; a left click opens the short list under the icon.
        if let event = NSApp.currentEvent, event.type == .rightMouseUp {
            if let button = statusItem.button {
                statusItem.menu = buildMenu()
                button.performClick(nil)
                statusItem.menu = nil
            }
            return
        }
        if popover.isShown {
            popover.performClose(sender)
            return
        }
        // The click that closed the popover must not open it again.
        if let lastClosedAt, Date().timeIntervalSince(lastClosedAt) < 0.25 {
            return
        }
        showPopover()
    }

    /// The small list that hangs off the icon, for a quick look without opening the window.
    func showPopover() {
        state.refresh()
        guard let button = statusItem.button else { return }
        NSApp.activate(ignoringOtherApps: true)
        popover.show(relativeTo: button.bounds, of: button, preferredEdge: .minY)
        popover.contentViewController?.view.window?.makeKey()
    }

    func popoverDidClose(_ notification: Notification) {
        lastClosedAt = Date()
    }

    /// Read by the tests: the right-click menu and the status button.
    func menuForTest() -> NSMenu {
        buildMenu()
    }

    var statusButtonForTest: NSStatusBarButton? {
        statusItem.button
    }

}
