import AppKit

@MainActor
final class AppDelegate: NSObject, NSApplicationDelegate {
    private var state: AppState?
    private var menuBar: MenuBarController?

    func applicationDidFinishLaunching(_ notification: Notification) {
        // The app is the main way in: it has a Dock icon and opens the board window on launch.
        // The menu bar item and the desktop panel are shortcuts to the same board.
        let state = AppState()
        self.state = state
        self.menuBar = MenuBarController(state: state)
        state.windowController.configure(state: state)
        state.panelController.setVisible(state.showDesktopPanel)
        state.windowController.show(page: .board)
        NSApp.setActivationPolicy(.regular)
        buildMainMenu()
    }

    /// The app's own menu bar (the one in the menu bar at the top of the screen).
    private func buildMainMenu() {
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
        windowItem.submenu = windowMenu
        mainMenu.addItem(windowItem)

        NSApp.mainMenu = mainMenu
    }

    @objc private func openSettings() {
        state?.windowController.show(page: .settings)
    }

    @objc private func openWindow() {
        state?.windowController.show(page: .board)
    }

    @objc private func showBoardPage() {
        state?.windowController.show(page: .board)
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
}
