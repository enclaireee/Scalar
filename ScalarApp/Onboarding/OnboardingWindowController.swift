import AppKit
import Carbon.HIToolbox
import QuartzCore
import ScalarCore
import SwiftUI

/// Hosts Scalar's first-run welcome experience in a dedicated dark, borderless-feeling window.
///
/// Responsibilities beyond presentation:
/// - Feeds live keyboard state (held modifiers, the hotkey's main key, shortcut recording) into
///   `OnboardingModel` so the Shortcut step's keycaps react physically.
/// - Receives global-hotkey presses from `AppDelegate` while on screen, so trying ⌥Space during the
///   tour celebrates the press instead of popping the Quick Bar over the welcome window.
/// - Owns a private `ScalarViewModel` whose CAS engine powers the live Quick Bar demo, and shuts
///   that engine down when the tour ends.
@MainActor
final class OnboardingWindowController: NSWindowController, NSWindowDelegate {
    let model: OnboardingModel
    private let demoViewModel: ScalarViewModel
    private let hostingController: NSHostingController<OnboardingView>
    private var keyMonitor: Any?
    private var isFinishing = false
    private var hasClosed = false

    /// Called once the tour is completed or skipped; `true` asks the app to open the Quick Bar.
    var onComplete: ((_ openQuickBar: Bool) -> Void)?
    /// Called after the window has closed (by finishing, skipping, ⌘W or the close button).
    var onClosed: ((OnboardingWindowController) -> Void)?

    init(
        settings: ScalarSettings,
        onHotKeyChanged: @escaping (UInt32, UInt32) -> Void,
        onThemeChanged: @escaping (AppTheme) -> Void,
        onDockIconChanged: @escaping (Bool) -> Void,
        isHotKeyRegistered: @escaping () -> Bool
    ) {
        let model = OnboardingModel(settings: settings)
        let demo = ScalarViewModel(settings: settings)
        self.model = model
        self.demoViewModel = demo

        let hosting = NSHostingController(rootView: OnboardingView(model: model, demo: demo))
        // Lay SwiftUI out from y = 0 under the transparent titlebar, and let the window own sizing.
        hosting.safeAreaRegions = []
        hosting.sizingOptions = []
        hosting.view.wantsLayer = true
        hosting.view.layer?.backgroundColor = NSColor.clear.cgColor
        hosting.view.autoresizingMask = [.width, .height]
        self.hostingController = hosting

        let window = NSWindow(
            contentRect: NSRect(origin: .zero, size: OnboardingView.size),
            styleMask: [.titled, .closable, .fullSizeContentView],
            backing: .buffered,
            defer: false
        )
        window.title = "Welcome to Scalar"
        window.titleVisibility = .hidden
        window.titlebarAppearsTransparent = true
        window.titlebarSeparatorStyle = .none
        window.isMovableByWindowBackground = true
        window.isReleasedWhenClosed = false
        window.tabbingMode = .disallowed
        window.collectionBehavior = [.moveToActiveSpace, .fullScreenNone]
        // The tour is a brand moment: always render it dark, independent of the app theme.
        window.appearance = NSAppearance(named: .darkAqua)
        window.backgroundColor = NSColor(srgbRed: 0.035, green: 0.043, blue: 0.118, alpha: 1)
        window.standardWindowButton(.miniaturizeButton)?.isHidden = true
        window.standardWindowButton(.zoomButton)?.isHidden = true
        hosting.view.frame = NSRect(origin: .zero, size: OnboardingView.size)
        window.contentView = hosting.view
        window.setContentSize(OnboardingView.size)

        super.init(window: window)

        window.delegate = self
        model.onFinish = { [weak self] in
            self?.finish(openQuickBar: true)
        }
        model.onSkip = { [weak self] in
            self?.finish(openQuickBar: false)
        }
        model.onHotKeyChanged = onHotKeyChanged
        model.onThemeChanged = onThemeChanged
        model.onDockIconChanged = onDockIconChanged
        model.isHotKeyRegistered = isHotKeyRegistered
        model.refreshHotKeyAvailability()

        installKeyMonitor()
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    // MARK: - Presentation

    /// Shows (or re-focuses) the tour with a soft fade-in.
    func present() {
        guard let window else { return }

        if window.isVisible {
            bringToFront()
            return
        }

        let reduceMotion = NSWorkspace.shared.accessibilityDisplayShouldReduceMotion
        window.center()
        window.alphaValue = 0
        showWindow(nil)
        bringToFront()

        NSAnimationContext.runAnimationGroup { context in
            context.duration = reduceMotion ? 0.15 : 0.45
            context.timingFunction = CAMediaTimingFunction(controlPoints: 0.22, 1.0, 0.36, 1.0)
            window.animator().alphaValue = 1
        }

        // At first launch macOS can refuse to activate Scalar: e.g. when Gatekeeper's
        // "Open Anyway" launched it while System Settings keeps focus, or right after the switch
        // from a menu-bar-only app to a regular one. Check again once launch has settled so the
        // tour never ends up hidden behind another app.
        Task { @MainActor [weak self] in
            try? await Task.sleep(for: .milliseconds(450))
            guard let self, !self.isFinishing, let window = self.window, window.isVisible, !window.isKeyWindow else {
                return
            }
            self.bringToFront()
        }
    }

    /// Activates Scalar and puts the tour above every other app's windows, even when macOS
    /// declines the activation request.
    private func bringToFront() {
        guard let window else { return }
        NSApp.activate(ignoringOtherApps: true)
        window.makeKeyAndOrderFront(nil)
        window.orderFrontRegardless()
    }

    /// `true` while the tour is on screen and should receive the global shortcut.
    var interceptsHotKey: Bool {
        !isFinishing && (window?.isVisible ?? false)
    }

    /// Routes a global-hotkey press into the tour.
    func handleHotKeyPressed() {
        if model.step == .ready {
            // On the final screen, the shortcut is the natural way out: jump straight into Scalar.
            finish(openQuickBar: true)
            return
        }
        model.registerHotKeyPress()
        if let window, !window.isKeyWindow {
            bringToFront()
        }
    }

    // MARK: - Completion

    func finish(openQuickBar: Bool) {
        guard !isFinishing else { return }
        isFinishing = true
        tearDown()

        guard let window, window.isVisible else {
            if !hasClosed {
                hasClosed = true
                onClosed?(self)
            }
            onComplete?(openQuickBar)
            return
        }

        let reduceMotion = NSWorkspace.shared.accessibilityDisplayShouldReduceMotion
        NSAnimationContext.runAnimationGroup({ context in
            context.duration = reduceMotion ? 0.12 : 0.24
            context.timingFunction = CAMediaTimingFunction(controlPoints: 0.4, 0.0, 1.0, 1.0)
            window.animator().alphaValue = 0
        }, completionHandler: { [weak self] in
            Task { @MainActor [weak self] in
                guard let self else { return }
                self.window?.close()
                self.onComplete?(openQuickBar)
            }
        })
    }

    private func tearDown() {
        model.settings.markOnboardingCompleted()
        model.isRecordingShortcut = false
        removeKeyMonitor()
        demoViewModel.shutdownEngine()
    }

    // MARK: - Keyboard State

    private func installKeyMonitor() {
        guard keyMonitor == nil else { return }
        keyMonitor = NSEvent.addLocalMonitorForEvents(matching: [.flagsChanged, .keyDown, .keyUp]) { [weak self] event in
            guard let self else { return event }
            return self.handleLocalEvent(event)
        }
    }

    private func removeKeyMonitor() {
        if let keyMonitor {
            NSEvent.removeMonitor(keyMonitor)
            self.keyMonitor = nil
        }
        model.heldModifiers = 0
        model.isMainKeyDown = false
    }

    private func handleLocalEvent(_ event: NSEvent) -> NSEvent? {
        guard let window, event.window === window else { return event }

        let hotKeyCode = UInt16(truncatingIfNeeded: model.settings.globalHotkeyKeyCode)

        switch event.type {
        case .flagsChanged:
            model.heldModifiers = HotKeyFormatter.carbonModifiers(from: event.modifierFlags)
            return event

        case .keyDown:
            if model.isRecordingShortcut {
                return recordShortcut(from: event)
            }
            if model.step == .summon, event.keyCode == hotKeyCode {
                model.isMainKeyDown = true
                // Swallow it so a bare Space never "clicks" a focused button on this step.
                return nil
            }
            return event

        case .keyUp:
            if event.keyCode == hotKeyCode, model.isMainKeyDown {
                model.isMainKeyDown = false
                return model.step == .summon ? nil : event
            }
            return event

        default:
            return event
        }
    }

    private func recordShortcut(from event: NSEvent) -> NSEvent? {
        if event.keyCode == UInt16(kVK_Escape) {
            model.isRecordingShortcut = false
            return nil
        }
        let modifiers = HotKeyFormatter.carbonModifiers(from: event.modifierFlags)
        guard modifiers != 0 else {
            NSSound.beep()
            return nil
        }
        model.applyRecordedShortcut(keyCode: UInt32(event.keyCode), modifiers: modifiers)
        return nil
    }

    // MARK: - NSWindowDelegate

    func windowWillClose(_ notification: Notification) {
        guard !hasClosed else { return }
        hasClosed = true
        if !isFinishing {
            // Closed with ⌘W or the close button: treat as dismissed so it never nags again.
            isFinishing = true
            tearDown()
        }
        onClosed?(self)
    }
}
