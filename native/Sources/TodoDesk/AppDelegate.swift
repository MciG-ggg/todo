import AppKit

@MainActor
final class AppDelegate: NSObject, NSApplicationDelegate {
    private var state: AppState?
    private var menuBar: MenuBarController?
    private var windowController: DesktopWindowController?
    private var panelController: DesktopPanelController?

    func applicationDidFinishLaunching(_ notification: Notification) {
        // The app is the main way in: it has a Dock icon and opens the board window on launch.
        // The menu bar item and the desktop panel are shortcuts to the same board.
        let state = AppState()
        self.state = state
        // The controllers are owned here, not by AppState: a controller holds a window whose
        // SwiftUI views hold AppState, so AppState holding the controller would close a cycle.
        let windowController = DesktopWindowController()
        let panelController = DesktopPanelController()
        self.windowController = windowController
        self.panelController = panelController
        state.windowController = windowController
        state.panelController = panelController
        self.menuBar = MenuBarController(state: state)
        windowController.configure(state: state)
        panelController.configure(state: state)
        panelController.setVisible(state.showDesktopPanel)
        windowController.show(page: .board)
        NSApp.setActivationPolicy(.regular)
        buildMainMenu()
    }

    /// The app's own menu bar (the one in the menu bar at the top of the screen).
    @discardableResult
    func buildMainMenu() -> NSMenu {
        let mainMenu = NSMenu()

        let appItem = NSMenuItem()
        let appMenu = NSMenu()
        appMenu.addItem(withTitle: "关于 TodoDesk", action: #selector(NSApplication.orderFrontStandardAboutPanel(_:)), keyEquivalent: "")
        appMenu.addItem(.separator())
        appMenu.addItem(withTitle: "设置…", action: #selector(openSettings), keyEquivalent: ",")
        appMenu.addItem(.separator())
        appMenu.addItem(withTitle: "隐藏 TodoDesk", action: #selector(NSApplication.hide(_:)), keyEquivalent: "h")
        appMenu.addItem(withTitle: "退出 TodoDesk", action: #selector(NSApplication.terminate(_:)), keyEquivalent: "q")
        appItem.submenu = appMenu
        mainMenu.addItem(appItem)

        let fileItem = NSMenuItem()
        let fileMenu = NSMenu()
        fileMenu.addItem(withTitle: "打开看板窗口", action: #selector(openWindow), keyEquivalent: "0")
        fileMenu.addItem(withTitle: "在浏览器里打开看板", action: #selector(openBoard), keyEquivalent: "b")
        fileMenu.addItem(.separator())
        fileMenu.addItem(withTitle: "刷新", action: #selector(refresh), keyEquivalent: "r")
        fileItem.submenu = fileMenu
        mainMenu.addItem(fileItem)

        let windowItem = NSMenuItem()
        let windowMenu = NSMenu()
        windowMenu.addItem(withTitle: "看板", action: #selector(showBoardPage), keyEquivalent: "1")
        windowMenu.addItem(withTitle: "设置", action: #selector(openSettings), keyEquivalent: "2")
        windowMenu.addItem(withTitle: "阅读清单", action: #selector(showReadingPage), keyEquivalent: "3")
        windowItem.submenu = windowMenu
        mainMenu.addItem(windowItem)

        NSApp.mainMenu = mainMenu
        return mainMenu
    }

    @objc private func openSettings() {
        windowController?.show(page: .settings)
    }

    @objc private func openWindow() {
        windowController?.show(page: .board)
    }

    @objc private func showBoardPage() {
        windowController?.show(page: .board)
    }

    @objc private func showReadingPage() {
        state?.openReading()
    }

    @objc private func openBoard() {
        state?.openBoard()
    }

    @objc private func refresh() {
        state?.refresh()
    }

    func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool {
        false
    }

    func applicationShouldHandleReopen(_ sender: NSApplication, hasVisibleWindows flag: Bool) -> Bool {
        windowController?.show(page: .board)
        return true
    }
}
