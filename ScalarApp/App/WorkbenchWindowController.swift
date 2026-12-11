import AppKit
import Observation
import SwiftUI

extension NSWindow {
    /// Performs the user's configured macOS titlebar double-click action (`Maximize` / `Minimize` / `None`).
    func performStandardTitlebarDoubleClick() {
        let action = UserDefaults.standard.string(forKey: "AppleActionOnDoubleClick") ?? "Maximize"
        switch action {
        case "Minimize":
            performMiniaturize(nil)
        case "None":
            break
        default:
            performZoom(nil)
        }
    }
}

/// Reusable transparent drag surface for custom SwiftUI toolbars inside `.fullSizeContentView`
/// windows. Place behind empty toolbar space (e.g. `.background(WindowDragArea())`) so dragging
/// moves the window natively without interfering with foreground buttons, text fields, or scroll views.
struct WindowDragArea: NSViewRepresentable {
    func makeNSView(context: Context) -> WindowDragNSView {
        WindowDragNSView()
    }

    func updateNSView(_ nsView: WindowDragNSView, context: Context) {}
}

final class WindowDragNSView: NSView {
    override var mouseDownCanMoveWindow: Bool { true }

    override func acceptsFirstMouse(for event: NSEvent?) -> Bool {
        true
    }

    override func mouseDown(with event: NSEvent) {
        guard let window else {
            super.mouseDown(with: event)
            return
        }
        if event.clickCount == 2 {
            window.performStandardTitlebarDoubleClick()
        } else {
            window.performDrag(with: event)
        }
    }
}

/// Base class for Scalar's windows. Text fields take the brand's molten caret and orange
/// selection (`NSTextView.applyScalarTextColors`) instead of the System Settings accent.
class ScalarWindow: NSWindow {
    override func fieldEditor(_ createFlag: Bool, for object: Any?) -> NSText? {
        let editor = super.fieldEditor(createFlag, for: object)
        if let textView = editor as? NSTextView {
            textView.applyScalarTextColors()
            // The text field configures its editor after asking for it; colour it again once
            // that's done so the field's own setup can't put the system accent back.
            DispatchQueue.main.async {
                textView.applyScalarTextColors()
            }
        }
        return editor
    }
}

/// Standard macOS `NSWindow` subclass for Scalar Workbench windows.
/// Uses `.fullSizeContentView` + unified transparent titlebar so SwiftUI's Liquid Glass toolbar
/// islands sit seamlessly alongside vertically centered macOS traffic lights.
/// Keeps `isMovableByWindowBackground = false` so text selection, parameter scrubbers, and plot
/// pan/zoom gestures never accidentally drag the window, while unhandled clicks/drags in the top
/// 52pt toolbar strip perform native window dragging and titlebar double-click actions.
final class WorkbenchWindow: ScalarWindow {
    /// Height of the top unified toolbar strip whose empty space acts as a native draggable titlebar.
    private static let toolbarDragHeight: CGFloat = 52

    override func mouseDown(with event: NSEvent) {
        let distanceFromTop = frame.height - event.locationInWindow.y
        if distanceFromTop >= 0 && distanceFromTop <= Self.toolbarDragHeight {
            if event.clickCount == 2 {
                performStandardTitlebarDoubleClick()
                return
            }
            performDrag(with: event)
            return
        }
        super.mouseDown(with: event)
    }
}

/// Manages an independent standard macOS Workbench `NSWindow` backed by its own `WorkbenchViewModel`.
/// Supports full-screen, Mission Control, Spaces, macOS tiling, `⌘Tab`, cascading multi-window
/// placement (`⌘N`), and live `NSWindow.title` synchronization with the active sheet title.
@MainActor
final class WorkbenchWindowController: NSWindowController, NSWindowDelegate {
    let viewModel: WorkbenchViewModel

    private let hostingController: NSHostingController<ComprehensiveModeView>
    private let onClose: (WorkbenchWindowController) -> Void
    private var isClosed: Bool = false

    static let defaultSize = NSSize(width: 1060, height: 680)
    static let minSize = NSSize(width: 780, height: 520)

    init(
        viewModel: WorkbenchViewModel,
        cascadeFrom referenceWindow: NSWindow? = nil,
        onNewWindow: @escaping () -> Void,
        onOpenSettings: @escaping () -> Void,
        onClose: @escaping (WorkbenchWindowController) -> Void
    ) {
        self.viewModel = viewModel
        self.onClose = onClose

        let rootView = ComprehensiveModeView(
            vm: viewModel,
            onNewWindow: onNewWindow,
            onOpenSettings: onOpenSettings
        )
        let hosting = NSHostingController(rootView: rootView)
        // Start SwiftUI at true y = 0 so the custom 52pt toolbar aligns flush with macOS traffic lights,
        // and let NSWindow own resizing so SwiftUI never fights live window drag/tiling.
        hosting.safeAreaRegions = []
        hosting.sizingOptions = []
        hosting.view.wantsLayer = true
        hosting.view.layer?.backgroundColor = NSColor.clear.cgColor
        hosting.view.autoresizingMask = [.width, .height]
        self.hostingController = hosting

        let initialRect = NSRect(origin: .zero, size: Self.defaultSize)
        let window = WorkbenchWindow(
            contentRect: initialRect,
            styleMask: [.titled, .closable, .miniaturizable, .resizable, .fullSizeContentView],
            backing: .buffered,
            defer: false
        )

        // Empty unified toolbar vertically centers traffic lights inside the 52pt header strip
        // with zero visible chrome or separator line.
        let toolbar = NSToolbar(identifier: "ScalarWorkbenchToolbar")
        toolbar.showsBaselineSeparator = false
        window.toolbar = toolbar
        window.toolbarStyle = .unified
        window.titlebarSeparatorStyle = .none
        window.titleVisibility = .hidden
        window.titlebarAppearsTransparent = true
        window.level = .normal
        window.collectionBehavior = [.fullScreenPrimary]
        window.minSize = Self.minSize
        window.isMovableByWindowBackground = false
        window.isReleasedWhenClosed = false
        window.tabbingMode = .disallowed

        // Subtle native macOS under-window backdrop behind the SwiftUI canvas so Liquid Glass
        // toolbar islands compose with crisp optical contrast.
        let backdropView = NSVisualEffectView(frame: NSRect(origin: .zero, size: Self.defaultSize))
        backdropView.material = .underWindowBackground
        backdropView.blendingMode = .behindWindow
        backdropView.state = .followsWindowActiveState
        backdropView.autoresizingMask = [.width, .height]

        hosting.view.frame = backdropView.bounds
        backdropView.addSubview(hosting.view)
        window.contentView = backdropView

        super.init(window: window)

        window.delegate = self
        // Line, sheet and History deletions register on the window's own undo manager, the same
        // one the text fields use, so ⌘Z undoes typing and deletions in the order they happened.
        viewModel.undoManager = window.undoManager
        positionWindow(window, cascadingFrom: referenceWindow)
        syncWindowTitle()
        startObservingWindowTitle()
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    func showAndFocus() {
        guard let window else { return }
        if window.isMiniaturized {
            window.deminiaturize(nil)
        }
        showWindow(nil)
        window.makeKeyAndOrderFront(nil)
        NSApp.activate(ignoringOtherApps: true)
    }

    // MARK: - Window Positioning & Cascading

    private func positionWindow(_ window: NSWindow, cascadingFrom referenceWindow: NSWindow?) {
        if let referenceWindow,
           !referenceWindow.isMiniaturized,
           !referenceWindow.styleMask.contains(.fullScreen) {
            // `cascadeTopLeft(from: .zero)` leaves `referenceWindow` untouched and returns the
            // standard macOS shifted top-left point for the next cascaded window.
            let nextTopLeft = referenceWindow.cascadeTopLeft(from: .zero)
            _ = window.cascadeTopLeft(from: nextTopLeft)
            return
        }

        let mouseLoc = NSEvent.mouseLocation
        let screen = NSScreen.screens.first(where: { NSMouseInRect(mouseLoc, $0.frame, false) }) ?? NSScreen.main
        if let visible = screen?.visibleFrame {
            let width = min(Self.defaultSize.width, visible.width - 48)
            let height = min(Self.defaultSize.height, visible.height - 48)
            let originX = visible.midX - width * 0.5
            let originY = visible.midY - height * 0.5
            window.setFrame(NSRect(x: originX, y: originY, width: width, height: height), display: false)
        } else {
            window.center()
        }
    }

    // MARK: - Window Title Synchronization

    private func syncWindowTitle() {
        let trimmed = viewModel.windowTitle.trimmingCharacters(in: .whitespacesAndNewlines)
        let resolvedTitle = trimmed.isEmpty ? "Scalar" : trimmed
        if window?.title != resolvedTitle {
            window?.title = resolvedTitle
        }
    }

    private func startObservingWindowTitle() {
        guard !isClosed else { return }
        withObservationTracking {
            _ = viewModel.windowTitle
        } onChange: { [weak self] in
            Task { @MainActor [weak self] in
                guard let self, !self.isClosed else { return }
                self.syncWindowTitle()
                self.startObservingWindowTitle()
            }
        }
    }

    // MARK: - NSWindowDelegate

    func windowWillClose(_ notification: Notification) {
        guard !isClosed else { return }
        isClosed = true
        onClose(self)
    }
}
