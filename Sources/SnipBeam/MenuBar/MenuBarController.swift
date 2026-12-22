import AppKit

@MainActor
final class MenuBarController: NSObject {
    var onSelect: (() -> Void)?
    var onPause: (() -> Void)?
    var onStop: (() -> Void)?
    var onCursor: (() -> Void)?
    var onTitleBar: (() -> Void)?
    var onHiddenApps: (() -> Void)?
    private let statusItem = NSStatusBar.system.statusItem(withLength: NSStatusItem.squareLength)
    private let selectItem = NSMenuItem(title: "Select Region…", action: #selector(selectRegion), keyEquivalent: "s")
    private let pauseItem = NSMenuItem(title: "Pause", action: #selector(togglePause), keyEquivalent: "p")
    let stopItem = NSMenuItem(title: "Stop Sharing", action: #selector(stopSharing), keyEquivalent: "")
    private let cursorItem = NSMenuItem(title: "Show Cursor", action: #selector(toggleCursor), keyEquivalent: "")
    private let titleBarItem = NSMenuItem(title: "Hide Title Bar", action: #selector(toggleTitleBar), keyEquivalent: "")
    private let hiddenAppsItem = NSMenuItem(title: "Hidden Apps…", action: #selector(showHiddenApps), keyEquivalent: "")

    override init() {
        super.init()
        statusItem.button?.image = NSImage(systemSymbolName: "viewfinder", accessibilityDescription: "SnipBeam")
        statusItem.button?.toolTip = "SnipBeam — share a screen region"
        let menu = NSMenu()
        menu.autoenablesItems = false
        for item in [selectItem, pauseItem, stopItem, cursorItem, titleBarItem, hiddenAppsItem] {
            item.target = self
            menu.addItem(item)
        }
        menu.addItem(.separator())
        menu.addItem(withTitle: "About SnipBeam", action: #selector(showAbout), keyEquivalent: "").target = self
        let quit = menu.addItem(withTitle: "Quit SnipBeam", action: #selector(NSApplication.terminate(_:)), keyEquivalent: "q")
        quit.target = NSApp
        statusItem.menu = menu

        // A standard app menu also makes Command-Q work while the preview is key.
        let mainMenu = NSMenu()
        let appItem = NSMenuItem()
        let appMenu = NSMenu(title: "SnipBeam")
        appMenu.addItem(withTitle: "About SnipBeam", action: #selector(showAbout), keyEquivalent: "").target = self
        appMenu.addItem(.separator())
        appMenu.addItem(withTitle: "Quit SnipBeam", action: #selector(NSApplication.terminate(_:)), keyEquivalent: "q")
        appItem.submenu = appMenu
        mainMenu.addItem(appItem)
        NSApp.mainMenu = mainMenu
    }

    func update(state: CaptureState, busy: Bool, hasPreview: Bool, showsCursor: Bool, hidesTitleBar: Bool) {
        selectItem.isEnabled = !busy && !state.isSelecting
        pauseItem.title = state.isPaused ? "Resume" : "Pause"
        pauseItem.isEnabled = !busy && state.region != nil
        stopItem.isEnabled = hasPreview
        cursorItem.state = showsCursor ? .on : .off
        cursorItem.isEnabled = !busy && !state.isSelecting
        titleBarItem.state = hidesTitleBar ? .on : .off
        titleBarItem.isEnabled = !busy && !state.isSelecting
        hiddenAppsItem.isEnabled = !busy && !state.isSelecting
    }

    @objc private func selectRegion() { onSelect?() }
    @objc private func togglePause() { onPause?() }
    @objc private func stopSharing() { onStop?() }
    @objc private func toggleCursor() { onCursor?() }
    @objc private func toggleTitleBar() { onTitleBar?() }
    @objc private func showHiddenApps() { onHiddenApps?() }

    @objc private func showAbout() {
        NSApp.activate(ignoringOtherApps: true)
        NSApp.orderFrontStandardAboutPanel(nil)
    }
}
