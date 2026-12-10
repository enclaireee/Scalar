import AppKit
import ServiceManagement
import SwiftUI
import ScalarCore

@MainActor
final class AppDelegate: NSObject, NSApplicationDelegate {
    private let settings = ScalarSettings.shared
    private let updater = UpdateManager.shared
    private var _viewModel: ScalarViewModel?
    private var statusItem: NSStatusItem?
    private var panelController: FloatingPanelController?
    private var workbenchControllers: [WorkbenchWindowController] = []
    private var hotKeyManager: GlobalHotKeyManager?
    private var settingsWindow: NSWindow?
    private var settingsHostingController: NSViewController?
    private var aboutWindow: NSWindow?
    private var updateWindow: NSWindow?
    private var onboardingController: OnboardingWindowController?
    private var statusMenu: NSMenu?
    private var checkUpdatesMenuItem: NSMenuItem?

    private var viewModel: ScalarViewModel {
        if let existing = _viewModel {
            return existing
        }
        let vm = ScalarViewModel(settings: settings)
        vm.onOpenWorkbench = { [weak self] expr, plotTab in
            self?.openWorkbenchWindow(fromQuickExpr: expr, openPlotTab: plotTab, forceNewWindow: false)
        }
        _viewModel = vm
        return vm
    }

    func applicationDidFinishLaunching(_ notification: Notification) {
        updateActivationPolicy()
        applyTheme(settings.theme)

        setupMainMenu()
        setupStatusItem()
        setupGlobalHotKey()

        // First launch (or a newer onboarding revision): greet the user with the welcome tour.
        // Pass `-ScalarShowOnboarding YES` as a launch argument to preview it at any time.
        if settings.needsOnboarding || UserDefaults.standard.bool(forKey: "ScalarShowOnboarding") {
            Task { @MainActor [weak self] in
                try? await Task.sleep(for: .milliseconds(250))
                self?.showOnboarding()
            }
        }

        // Lazily check for updates in the background after startup so launch stays instant.
        Task { @MainActor [weak self] in
            try? await Task.sleep(for: .seconds(2))
            self?.updater.startAutomaticCheckIfEnabled()
        }
    }

    func applicationShouldHandleReopen(_ sender: NSApplication, hasVisibleWindows flag: Bool) -> Bool {
        // While the welcome tour is open, the Dock icon or opening Scalar again leads back to it.
        if let onboardingController {
            onboardingController.present()
            return false
        }
        if !flag {
            if let existing = frontmostWorkbenchController() {
                existing.showAndFocus()
            } else {
                openWorkbenchWindow(forceNewWindow: false)
            }
        } else if let existing = frontmostWorkbenchController() {
            existing.showAndFocus()
        }
        return true
    }

    func applicationWillTerminate(_ notification: Notification) {
        hotKeyManager?.unregister()
        _viewModel?.shutdownEngine()
    }

    // MARK: - Native macOS Main Menu (Scalar / File / Edit / Window)

    private func setupMainMenu() {
        let mainMenu = NSMenu()

        // Scalar (Application Menu)
        let appMenuItem = NSMenuItem()
        let appMenu = NSMenu(title: "Scalar")

        let aboutItem = NSMenuItem(title: "About Scalar", action: #selector(openAboutAction), keyEquivalent: "")
        aboutItem.target = self
        appMenu.addItem(aboutItem)

        let welcomeItem = NSMenuItem(title: "Welcome Tour…", action: #selector(showOnboardingAction), keyEquivalent: "")
        welcomeItem.target = self
        appMenu.addItem(welcomeItem)

        let updatesItem = NSMenuItem(title: "Check for Updates…", action: #selector(checkForUpdatesAction), keyEquivalent: "")
        updatesItem.target = self
        appMenu.addItem(updatesItem)

        appMenu.addItem(.separator())

        let settingsItem = NSMenuItem(title: "Settings…", action: #selector(openSettingsAction), keyEquivalent: ",")
        settingsItem.target = self
        appMenu.addItem(settingsItem)

        appMenu.addItem(.separator())

        let hideItem = NSMenuItem(title: "Hide Scalar", action: #selector(NSApplication.hide(_:)), keyEquivalent: "h")
        appMenu.addItem(hideItem)

        let hideOthersItem = NSMenuItem(title: "Hide Others", action: #selector(NSApplication.hideOtherApplications(_:)), keyEquivalent: "h")
        hideOthersItem.keyEquivalentModifierMask = [.command, .option]
        appMenu.addItem(hideOthersItem)

        let showAllItem = NSMenuItem(title: "Show All", action: #selector(NSApplication.unhideAllApplications(_:)), keyEquivalent: "")
        appMenu.addItem(showAllItem)

        appMenu.addItem(.separator())

        let quitItem = NSMenuItem(title: "Quit Scalar", action: #selector(quitAction), keyEquivalent: "q")
        quitItem.target = self
        appMenu.addItem(quitItem)

        appMenuItem.submenu = appMenu
        mainMenu.addItem(appMenuItem)

        // File Menu
        let fileMenuItem = NSMenuItem()
        let fileMenu = NSMenu(title: "File")

        let newWindowItem = NSMenuItem(title: "New Workbench Window", action: #selector(newWorkbenchWindowAction), keyEquivalent: "n")
        newWindowItem.target = self
        fileMenu.addItem(newWindowItem)

        let toggleQuickItem = NSMenuItem(title: "Toggle Quick Bar", action: #selector(togglePanelAction), keyEquivalent: "")
        toggleQuickItem.target = self
        fileMenu.addItem(toggleQuickItem)

        fileMenu.addItem(.separator())

        let closeWindowItem = NSMenuItem(title: "Close Window", action: #selector(NSWindow.performClose(_:)), keyEquivalent: "w")
        fileMenu.addItem(closeWindowItem)

        fileMenuItem.submenu = fileMenu
        mainMenu.addItem(fileMenuItem)

        // Standard Edit Menu so ⌘C / ⌘V / ⌘X / ⌘A / ⌘Z work cleanly across all windows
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

        // Window Menu
        let windowMenuItem = NSMenuItem()
        let windowMenu = NSMenu(title: "Window")
        windowMenu.addItem(withTitle: "Minimize", action: #selector(NSWindow.performMiniaturize(_:)), keyEquivalent: "m")
        windowMenu.addItem(withTitle: "Zoom", action: #selector(NSWindow.performZoom(_:)), keyEquivalent: "")
        windowMenu.addItem(.separator())
        windowMenu.addItem(withTitle: "Bring All to Front", action: #selector(NSApplication.arrangeInFront(_:)), keyEquivalent: "")
        windowMenuItem.submenu = windowMenu
        mainMenu.addItem(windowMenuItem)

        NSApp.mainMenu = mainMenu
        NSApp.windowsMenu = windowMenu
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
        let toggleItem = NSMenuItem(title: "Toggle Quick Bar", action: #selector(togglePanelAction), keyEquivalent: "")
        toggleItem.target = self
        menu.addItem(toggleItem)

        let workbenchItem = NSMenuItem(title: "Open Workbench", action: #selector(openWorkbenchAction), keyEquivalent: "")
        workbenchItem.target = self
        menu.addItem(workbenchItem)

        let newWorkbenchItem = NSMenuItem(title: "New Workbench Window", action: #selector(newWorkbenchWindowAction), keyEquivalent: "")
        newWorkbenchItem.target = self
        menu.addItem(newWorkbenchItem)

        menu.addItem(.separator())

        let checkUpdatesItem = NSMenuItem(title: "Check for Updates…", action: #selector(checkForUpdatesAction), keyEquivalent: "")
        checkUpdatesItem.target = self
        menu.addItem(checkUpdatesItem)
        self.checkUpdatesMenuItem = checkUpdatesItem

        let aboutItem = NSMenuItem(title: "About Scalar", action: #selector(openAboutAction), keyEquivalent: "")
        aboutItem.target = self
        menu.addItem(aboutItem)

        let welcomeItem = NSMenuItem(title: "Welcome Tour…", action: #selector(showOnboardingAction), keyEquivalent: "")
        welcomeItem.target = self
        menu.addItem(welcomeItem)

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
        openWorkbenchWindow(forceNewWindow: false)
    }

    @objc private func newWorkbenchWindowAction() {
        openWorkbenchWindow(forceNewWindow: true)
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

    @objc private func showOnboardingAction() {
        showOnboarding()
    }

    @objc private func quitAction() {
        NSApp.terminate(nil)
    }

    // MARK: - Multi-Window Workbench Management

    func openWorkbenchWindow(
        fromQuickExpr: String? = nil,
        openPlotTab: ScalarViewModel.PlotTab? = nil,
        forceNewWindow: Bool = false
    ) {
        // Dismiss Quick Mode spotlight bar when transitioning into Workbench.
        if panelController?.isVisible == true {
            panelController?.hide()
        }

        let trimmedExpr = fromQuickExpr?.trimmingCharacters(in: .whitespacesAndNewlines)

        if !forceNewWindow, let existing = frontmostWorkbenchController() {
            updateActivationPolicy()
            if let expr = trimmedExpr, !expr.isEmpty {
                existing.viewModel.acceptFromQuickMode(expr: expr, openPlotTab: openPlotTab)
            } else if let openPlotTab {
                existing.viewModel.acceptFromQuickMode(expr: "", openPlotTab: openPlotTab)
            }
            existing.showAndFocus()
            return
        }

        let workbenchVM = viewModel.makeWorkbenchViewModel()
        let referenceWindow = frontmostWorkbenchController()?.window

        let controller = WorkbenchWindowController(
            viewModel: workbenchVM,
            cascadeFrom: referenceWindow,
            onNewWindow: { [weak self] in
                self?.openWorkbenchWindow(forceNewWindow: true)
            },
            onOpenSettings: { [weak self] in
                self?.openSettingsWindow()
            },
            onClose: { [weak self] closedController in
                self?.handleWorkbenchWindowClosed(closedController)
            }
        )

        workbenchControllers.append(controller)
        updateActivationPolicy()

        if let expr = trimmedExpr, !expr.isEmpty {
            workbenchVM.acceptFromQuickMode(expr: expr, openPlotTab: openPlotTab)
        } else if let openPlotTab {
            workbenchVM.acceptFromQuickMode(expr: "", openPlotTab: openPlotTab)
        } else {
            workbenchVM.evaluateActiveSheet()
        }

        controller.showAndFocus()
    }

    private func frontmostWorkbenchController() -> WorkbenchWindowController? {
        for window in NSApp.orderedWindows where window.isVisible && !window.isMiniaturized {
            if let match = workbenchControllers.first(where: { $0.window === window }) {
                return match
            }
        }
        for window in NSApp.orderedWindows {
            if let match = workbenchControllers.first(where: { $0.window === window }) {
                return match
            }
        }
        return workbenchControllers.last
    }

    private func handleWorkbenchWindowClosed(_ controller: WorkbenchWindowController) {
        workbenchControllers.removeAll { $0 === controller }
        updateActivationPolicy()
    }

    // MARK: - Floating Quick Mode NSPanel (Lazy)

    @discardableResult
    private func ensurePanelController() -> FloatingPanelController {
        if let existing = panelController {
            return existing
        }
        let vm = viewModel
        let rootView = MainPanelView(
            vm: vm,
            onExpand: { [weak self] expr, plotTab in
                self?.openWorkbenchWindow(fromQuickExpr: expr, openPlotTab: plotTab, forceNewWindow: false)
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

    // MARK: - Global Hotkey (Always Toggles Quick Mode Independently)

    private func setupGlobalHotKey() {
        let manager = GlobalHotKeyManager { [weak self] in
            guard let self else { return }
            // While the welcome tour is on screen, the shortcut is part of the tour.
            if let onboarding = self.onboardingController, onboarding.interceptsHotKey {
                onboarding.handleHotKeyPressed()
                return
            }
            self.ensurePanelController().toggle()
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
            if existing.isMiniaturized {
                existing.deminiaturize(nil)
            }
            existing.makeKeyAndOrderFront(nil)
            NSApp.activate(ignoringOtherApps: true)
            return
        }

        let vm = viewModel
        let settingsView = SettingsView(
            vm: vm,
            settings: vm.settings,
            updater: updater,
            onHotKeyChanged: { [weak self] keyCode, mods in
                self?.updateGlobalHotKey(keyCode: keyCode, modifiers: mods)
            },
            onDockIconChanged: { [weak self] _ in
                self?.updateActivationPolicy()
            },
            onThemeChanged: { [weak self] theme in
                self?.applyTheme(theme)
            },
            onRestartEngine: { [weak self] in
                self?.viewModel.restartEngine()
            },
            onShowWelcomeTour: { [weak self] in
                self?.showOnboarding()
            }
        )

        let defaultSize = NSSize(width: 660, height: 490)
        let hosting = NSHostingController(rootView: settingsView)
        hosting.safeAreaRegions = []
        hosting.sizingOptions = []
        hosting.view.wantsLayer = true
        hosting.view.layer?.backgroundColor = NSColor.clear.cgColor
        hosting.view.autoresizingMask = [.width, .height]
        self.settingsHostingController = hosting

        let window = WorkbenchWindow(
            contentRect: NSRect(origin: .zero, size: defaultSize),
            styleMask: [.titled, .closable, .miniaturizable, .resizable, .fullSizeContentView],
            backing: .buffered,
            defer: false
        )
        let toolbar = NSToolbar(identifier: "ScalarSettingsToolbar")
        toolbar.showsBaselineSeparator = false
        window.toolbar = toolbar
        window.toolbarStyle = .unified
        window.titlebarSeparatorStyle = .none
        window.title = "Settings"
        window.titleVisibility = .hidden
        window.titlebarAppearsTransparent = true
        window.minSize = NSSize(width: 620, height: 440)
        window.isMovableByWindowBackground = false
        window.isReleasedWhenClosed = false
        window.tabbingMode = .disallowed

        let backdropView = NSVisualEffectView(frame: NSRect(origin: .zero, size: defaultSize))
        backdropView.material = .underWindowBackground
        backdropView.blendingMode = .behindWindow
        backdropView.state = .followsWindowActiveState
        backdropView.autoresizingMask = [.width, .height]

        hosting.view.frame = backdropView.bounds
        backdropView.addSubview(hosting.view)
        window.contentView = backdropView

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

    // MARK: - First-Run Welcome Tour

    /// Presents the onboarding tour, or brings it forward if it is already open.
    func showOnboarding() {
        if let existing = onboardingController {
            existing.present()
            return
        }

        if panelController?.isVisible == true {
            panelController?.hide()
        }

        let controller = OnboardingWindowController(
            settings: settings,
            onHotKeyChanged: { [weak self] keyCode, modifiers in
                self?.updateGlobalHotKey(keyCode: keyCode, modifiers: modifiers)
            },
            onThemeChanged: { [weak self] theme in
                self?.applyTheme(theme)
            },
            onDockIconChanged: { [weak self] _ in
                self?.updateActivationPolicy()
            },
            isHotKeyRegistered: { [weak self] in
                self?.hotKeyManager?.isRegistered ?? false
            }
        )
        controller.onClosed = { [weak self] closed in
            guard let self, self.onboardingController === closed else { return }
            self.onboardingController = nil
            self.updateActivationPolicy()
        }
        controller.onComplete = { [weak self] openQuickBar in
            guard openQuickBar else { return }
            Task { @MainActor [weak self] in
                // Let the tour finish fading and the activation policy settle first.
                try? await Task.sleep(for: .milliseconds(140))
                self?.ensurePanelController().show()
            }
        }

        onboardingController = controller
        updateActivationPolicy()
        controller.present()
    }

    // MARK: - Appearance & Smart Dock Activation Policy

    /// Automatically promotes Scalar to `.regular` (Dock icon + `⌘Tab` + app menu bar) whenever
    /// at least one Workbench window or the welcome tour is open, or the user opted into
    /// "Always Show Icon in Dock", and returns cleanly to `.accessory` (menu-bar only) afterwards.
    func updateActivationPolicy() {
        let shouldBeRegular = !workbenchControllers.isEmpty || settings.showDockIcon || onboardingController != nil
        let targetPolicy: NSApplication.ActivationPolicy = shouldBeRegular ? .regular : .accessory
        if NSApp.activationPolicy() != targetPolicy {
            NSApp.setActivationPolicy(targetPolicy)
        }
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

// MARK: - Launch at Login

/// Registers or unregisters Scalar as a login item via `SMAppService`.
enum LoginItemService {
    static func setEnabled(_ enabled: Bool) {
        do {
            if enabled {
                try SMAppService.mainApp.register()
            } else {
                try SMAppService.mainApp.unregister()
            }
        } catch {
            // Registration can fail for unsigned/dev builds; the preference still persists.
        }
    }
}
