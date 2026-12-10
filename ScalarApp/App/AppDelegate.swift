import AppKit
import SwiftUI
import ScalarCore

@MainActor
final class AppDelegate: NSObject, NSApplicationDelegate {
    private let settings = ScalarSettings.shared
    private let updater = UpdateManager.shared
    private var _viewModel: ScalarViewModel?
    private var statusItem: NSStatusItem?
    private var panelController: FloatingPanelController?
    private var hotKeyManager: GlobalHotKeyManager?
    private var settingsWindow: NSWindow?
    private var aboutWindow: NSWindow?
    private var updateWindow: NSWindow?
    private var statusMenu: NSMenu?
    private var checkUpdatesMenuItem: NSMenuItem?

    private var viewModel: ScalarViewModel {
        if let existing = _viewModel {
            return existing
        }
        let vm = ScalarViewModel(settings: settings)
        _viewModel = vm
        return vm
    }

    func applicationDidFinishLaunching(_ notification: Notification) {
        applyDockIconPolicy(showDockIcon: settings.showDockIcon)
        applyTheme(settings.theme)

        setupMainMenu()
        setupStatusItem()
        setupGlobalHotKey()

        // Lazily check for updates in the background after startup so launch stays instant.
        Task { @MainActor [weak self] in
            try? await Task.sleep(for: .seconds(2))
            self?.updater.startAutomaticCheckIfEnabled()
        }
    }

    func applicationWillTerminate(_ notification: Notification) {
        hotKeyManager?.unregister()
        _viewModel?.shutdownEngine()
    }

    // MARK: - Standard macOS Application & Edit Menu

    private func setupMainMenu() {
        let mainMenu = NSMenu()

        let appMenuItem = NSMenuItem()
        let appMenu = NSMenu(title: "Scalar")
        let aboutItem = NSMenuItem(title: "About Scalar", action: #selector(openAboutAction), keyEquivalent: "")
        aboutItem.target = self
        appMenu.addItem(aboutItem)

        let updatesItem = NSMenuItem(title: "Check for Updates…", action: #selector(checkForUpdatesAction), keyEquivalent: "")
        updatesItem.target = self
        appMenu.addItem(updatesItem)

        appMenu.addItem(.separator())

        let settingsItem = NSMenuItem(title: "Settings…", action: #selector(openSettingsAction), keyEquivalent: ",")
        settingsItem.target = self
        appMenu.addItem(settingsItem)

        appMenu.addItem(.separator())

        let quitItem = NSMenuItem(title: "Quit Scalar", action: #selector(quitAction), keyEquivalent: "q")
        quitItem.target = self
        appMenu.addItem(quitItem)

        appMenuItem.submenu = appMenu
        mainMenu.addItem(appMenuItem)

        // Standard Edit menu so ⌘C / ⌘V / ⌘X / ⌘A / ⌘Z work cleanly in Settings & About windows
        let editMenuItem = NSMenuItem()
        let editMenu = NSMenu(title: "Edit")
        editMenu.addItem(withTitle: "Undo", action: Selector(("undo:")), keyEquivalent: "z")
        editMenu.addItem(withTitle: "Redo", action: Selector(("redo:")), keyEquivalent: "Z")
        editMenu.addItem(.separator())
        editMenu.addItem(withTitle: "Cut", action: #selector(NSText.cut(_:)), keyEquivalent: "x")
        editMenu.addItem(withTitle: "Copy", action: #selector(NSText.copy(_:)), keyEquivalent: "c")
        editMenu.addItem(withTitle: "Paste", action: #selector(NSText.paste(_:)), keyEquivalent: "v")
        editMenu.addItem(withTitle: "Select All", action: #selector(NSText.selectAll(_:)), keyEquivalent: "a")
        editMenuItem.submenu = editMenu
        mainMenu.addItem(editMenuItem)

        NSApp.mainMenu = mainMenu
    }

    // MARK: - Menu Bar Status Item

    private func setupStatusItem() {
        let item = NSStatusBar.system.statusItem(withLength: NSStatusItem.squareLength)
        if let button = item.button {
            let symbolConfig = NSImage.SymbolConfiguration(pointSize: 14, weight: .medium)
            let image = NSImage(systemSymbolName: "function", accessibilityDescription: "Scalar")?
                .withSymbolConfiguration(symbolConfig)
            image?.isTemplate = true
            button.image = image
            button.toolTip = "Scalar (\(HotKeyFormatter.displayString(keyCode: settings.globalHotkeyKeyCode, carbonModifiers: settings.globalHotkeyModifiers)))"
            button.target = self
            button.action = #selector(statusBarButtonClicked(_:))
            button.sendAction(on: [.leftMouseUp, .rightMouseUp])
        }

        let menu = NSMenu()
        let toggleItem = NSMenuItem(title: "Toggle Scalar", action: #selector(togglePanelAction), keyEquivalent: "")
        toggleItem.target = self
        menu.addItem(toggleItem)

        let workbenchItem = NSMenuItem(title: "Open Workbench", action: #selector(openWorkbenchAction), keyEquivalent: "")
        workbenchItem.target = self
        menu.addItem(workbenchItem)

        menu.addItem(.separator())

        let checkUpdatesItem = NSMenuItem(title: "Check for Updates…", action: #selector(checkForUpdatesAction), keyEquivalent: "")
        checkUpdatesItem.target = self
        menu.addItem(checkUpdatesItem)
        self.checkUpdatesMenuItem = checkUpdatesItem

        let aboutItem = NSMenuItem(title: "About Scalar", action: #selector(openAboutAction), keyEquivalent: "")
        aboutItem.target = self
        menu.addItem(aboutItem)

        let settingsItem = NSMenuItem(title: "Settings…", action: #selector(openSettingsAction), keyEquivalent: ",")
        settingsItem.target = self
        menu.addItem(settingsItem)

        menu.addItem(.separator())

        let quitItem = NSMenuItem(title: "Quit Scalar", action: #selector(quitAction), keyEquivalent: "q")
        quitItem.target = self
        menu.addItem(quitItem)

        self.statusMenu = menu
        self.statusItem = item
    }

    private func refreshUpdateMenuBadge() {
        switch updater.state {
        case .available(let release):
            checkUpdatesMenuItem?.title = "Update Available (v\(release.version))…"
        case .readyToInstall(let release, _):
            checkUpdatesMenuItem?.title = "Install Update (v\(release.version))…"
        default:
            checkUpdatesMenuItem?.title = "Check for Updates…"
        }
    }

    @objc private func statusBarButtonClicked(_ sender: NSStatusBarButton) {
        guard let event = NSApp.currentEvent else {
            ensurePanelController().toggle()
            return
        }
        if event.type == .rightMouseUp || event.modifierFlags.contains(.control) {
            refreshUpdateMenuBadge()
            if let menu = statusMenu {
                statusItem?.menu = menu
                statusItem?.button?.performClick(nil)
                statusItem?.menu = nil
            }
        } else {
            ensurePanelController().toggle()
        }
    }

    @objc private func togglePanelAction() {
        ensurePanelController().toggle()
    }

    @objc private func openWorkbenchAction() {
        let vm = viewModel
        vm.isComprehensiveMode = true
        let controller = ensurePanelController()
        controller.setComprehensiveMode(true, animated: false)
        controller.show()
        vm.evaluateActiveSheet()
    }

    @objc private func checkForUpdatesAction() {
        openUpdateWindow(initiateCheck: true)
    }

    @objc private func openAboutAction() {
        openAboutWindow()
    }

    @objc private func openSettingsAction() {
        openSettingsWindow()
    }

    @objc private func quitAction() {
        NSApp.terminate(nil)
    }

    // MARK: - Floating NSPanel (Lazy)

    @discardableResult
    private func ensurePanelController() -> FloatingPanelController {
        if let existing = panelController {
            return existing
        }
        let vm = viewModel
        let rootView = MainPanelView(
            vm: vm,
            onSetComprehensiveMode: { [weak self] expanded in
                self?.panelController?.setComprehensiveMode(expanded, animated: true)
            },
            onUpdateQuickHeight: { [weak self] height in
                self?.panelController?.setQuickHeight(height, animated: true)
            },
            onGlassIntensityChanged: { [weak self] intensity in
                self?.panelController?.updateGlassStyle(intensity: intensity)
            },
            onOpenSettings: { [weak self] in
                self?.openSettingsWindow()
            },
            onDismiss: { [weak self] in
                self?.panelController?.hide()
            }
        )

        let controller = FloatingPanelController(rootView: rootView)
        controller.updateGlassStyle(intensity: settings.glassIntensity)
        controller.shouldHideOnBlur = { [weak self] in
            self?.settings.hideOnBlur ?? true
        }
        controller.onPanelShown = { [weak self] in
            self?._viewModel?.focusTrigger &+= 1
        }
        self.panelController = controller
        return controller
    }

    // MARK: - Global Hotkey

    private func setupGlobalHotKey() {
        let manager = GlobalHotKeyManager { [weak self] in
            self?.ensurePanelController().toggle()
        }
        manager.register(
            keyCode: settings.globalHotkeyKeyCode,
            carbonModifiers: settings.globalHotkeyModifiers
        )
        self.hotKeyManager = manager
    }

    func updateGlobalHotKey(keyCode: UInt32, modifiers: UInt32) {
        hotKeyManager?.register(keyCode: keyCode, carbonModifiers: modifiers)
        statusItem?.button?.toolTip = "Scalar (\(HotKeyFormatter.displayString(keyCode: keyCode, carbonModifiers: modifiers)))"
    }

    // MARK: - Settings, About & Software Update Windows

    func openSettingsWindow() {
        if let existing = settingsWindow {
            existing.makeKeyAndOrderFront(nil)
            NSApp.activate(ignoringOtherApps: true)
            return
        }

        let settingsView = SettingsView(
            settings: viewModel.settings,
            updater: updater,
            onHotKeyChanged: { [weak self] keyCode, mods in
                self?.updateGlobalHotKey(keyCode: keyCode, modifiers: mods)
            },
            onDockIconChanged: { [weak self] showDock in
                self?.applyDockIconPolicy(showDockIcon: showDock)
            },
            onThemeChanged: { [weak self] theme in
                self?.applyTheme(theme)
            },
            onRestartEngine: { [weak self] in
                self?.viewModel.restartEngine()
            },
            engineStatusText: viewModel.engineStatusText
        )

        let hosting = NSHostingController(rootView: settingsView)
        let window = NSWindow(contentViewController: hosting)
        window.title = "Scalar Settings"
        window.styleMask = [.titled, .closable, .miniaturizable]
        window.toolbarStyle = .preference
        window.isReleasedWhenClosed = false
        window.center()
        window.makeKeyAndOrderFront(nil)
        NSApp.activate(ignoringOtherApps: true)
        self.settingsWindow = window
    }

    func openAboutWindow() {
        let aboutView = AboutScalarView(
            engineStatusText: _viewModel?.engineStatusText ?? "Idle (auto-starts on eval)",
            onCheckForUpdates: { [weak self] in
                self?.openUpdateWindow(initiateCheck: true)
            }
        )

        if let existing = aboutWindow {
            existing.contentViewController = NSHostingController(rootView: aboutView)
            existing.makeKeyAndOrderFront(nil)
            NSApp.activate(ignoringOtherApps: true)
            return
        }

        let hosting = NSHostingController(rootView: aboutView)
        let window = NSWindow(contentViewController: hosting)
        window.title = "About Scalar"
        window.styleMask = [.titled, .closable]
        window.isReleasedWhenClosed = false
        window.center()
        window.makeKeyAndOrderFront(nil)
        NSApp.activate(ignoringOtherApps: true)
        self.aboutWindow = window
    }

    func openUpdateWindow(initiateCheck: Bool) {
        if let existing = updateWindow {
            existing.makeKeyAndOrderFront(nil)
            NSApp.activate(ignoringOtherApps: true)
        } else {
            let updateView = UpdateWindowView(
                updater: updater,
                onClose: { [weak self] in
                    self?.updateWindow?.orderOut(nil)
                }
            )
            let hosting = NSHostingController(rootView: updateView)
            let window = NSWindow(contentViewController: hosting)
            window.title = "Software Update"
            window.styleMask = [.titled, .closable]
            window.isReleasedWhenClosed = false
            window.center()
            window.makeKeyAndOrderFront(nil)
            NSApp.activate(ignoringOtherApps: true)
            self.updateWindow = window
        }

        if initiateCheck {
            switch updater.state {
            case .downloading, .readyToInstall:
                break
            default:
                Task { @MainActor [weak self] in
                    await self?.updater.checkForUpdates(userInitiated: true)
                    self?.refreshUpdateMenuBadge()
                }
            }
        }
    }

    // MARK: - Appearance & Dock Icon Policy

    func applyDockIconPolicy(showDockIcon: Bool) {
        NSApp.setActivationPolicy(showDockIcon ? .regular : .accessory)
    }

    func applyTheme(_ theme: AppTheme) {
        switch theme {
        case .system:
            NSApp.appearance = nil
        case .dark:
            NSApp.appearance = NSAppearance(named: .darkAqua)
        case .light:
            NSApp.appearance = NSAppearance(named: .aqua)
        }
        panelController?.refreshAppearance()
    }
}
