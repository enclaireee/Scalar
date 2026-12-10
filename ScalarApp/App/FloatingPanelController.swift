import AppKit
import QuartzCore
import SwiftUI

/// Non-activating transparent borderless floating NSPanel that appears instantaneously over
/// full-screen apps and all macOS Spaces for Scalar's Quick Mode Spotlight bar.
/// Uses authentic Apple Liquid Glass (`NSGlassEffectView` with `.regular` style +
/// adaptive legibility tint and content properly hosted inside `contentView`).
final class ScalarPanel: NSPanel {
    override var canBecomeKey: Bool { true }
    override var canBecomeMain: Bool { true }

    var onCancelOperation: (() -> Void)?

    init(contentRect: NSRect) {
        super.init(
            contentRect: contentRect,
            styleMask: [.nonactivatingPanel, .borderless],
            backing: .buffered,
            defer: true
        )

        isFloatingPanel = true
        level = .floating
        collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .transient]
        isMovableByWindowBackground = true
        isReleasedWhenClosed = false
        backgroundColor = .clear
        isOpaque = false
        hasShadow = true
        hidesOnDeactivate = false
        // Disable AppKit's default utility pop so Core Animation drives smooth ProMotion entrances/exits.
        animationBehavior = .none
    }

    /// The Quick Bar's input takes the molten caret and orange selection, like every Scalar window
    /// (see `ScalarWindow`).
    override func fieldEditor(_ createFlag: Bool, for object: Any?) -> NSText? {
        let editor = super.fieldEditor(createFlag, for: object)
        if let textView = editor as? NSTextView {
            textView.applyScalarTextColors()
            DispatchQueue.main.async {
                textView.applyScalarTextColors()
            }
        }
        return editor
    }

    override func cancelOperation(_ sender: Any?) {
        if let onCancelOperation {
            onCancelOperation()
        } else {
            orderOut(nil)
        }
    }
}

/// Manages the lifecycle, positioning, Liquid Glass surface, and smooth Core Animation
/// height morphing of the dedicated Quick Mode `ScalarPanel`.
/// Pressing the global hotkey (`⌥Space`) always toggles Quick Mode independently, even while
/// Workbench windows are open.
@MainActor
final class FloatingPanelController: NSObject, NSWindowDelegate {
    let panel: ScalarPanel
    private let hostingController: NSViewController
    private let rootContainer: NSView
    private let quickSurfaceView: NSView
    private let quickContentContainer: NSView

    private(set) var currentQuickHeight: CGFloat = FloatingPanelController.quickEmptyHeight
    private var currentGlassIntensity: Double = 0.85
    private var isHiding: Bool = false

    // Generation tokens prevent stale completion handlers from firing mid-animation or ordering out
    // a freshly-shown panel on rapid ⌥Space toggling.
    private var visibilityAnimationToken: UInt64 = 0
    private var frameAnimationToken: UInt64 = 0
    private var pendingHeightTask: Task<Void, Never>?

    var shouldHideOnBlur: () -> Bool = { true }
    var onPanelShown: (() -> Void)?
    var onPanelHidden: (() -> Void)?

    static let quickWidth: CGFloat = 600
    static let quickEmptyHeight: CGFloat = 62
    static let quickMinResultHeight: CGFloat = 172
    static let quickResultHeight: CGFloat = 180
    static let quickMaxResultHeight: CGFloat = 380
    static let quickPlotHeight: CGFloat = 380
    static let quickMaxPlotHeight: CGFloat = 520
    static let panelCornerRadius: CGFloat = 24

    static let quickSize = NSSize(width: quickWidth, height: quickEmptyHeight)

    /// Apple silky deceleration ease-out curve for entrances and height resizes.
    private static let silkyTiming = CAMediaTimingFunction(controlPoints: 0.22, 1.0, 0.36, 1.0)
    /// Crisp acceleration-exit curve for quick dismisses.
    private static let exitTiming = CAMediaTimingFunction(controlPoints: 0.4, 0.0, 1.0, 1.0)

    init<Content: View>(rootView: Content) {
        let initialFrame = NSRect(origin: .zero, size: Self.quickSize)
        self.panel = ScalarPanel(contentRect: initialFrame)

        let hosting = NSHostingController(rootView: rootView)
        // Let FloatingPanelController own window sizing directly so SwiftUI constraints never fight
        // Core Animation frame interpolation.
        hosting.sizingOptions = []
        hosting.view.wantsLayer = true
        hosting.view.layer?.backgroundColor = NSColor.clear.cgColor
        hosting.view.autoresizingMask = [.width, .height]
        self.hostingController = hosting

        let container = NSView(frame: NSRect(origin: .zero, size: Self.quickSize))
        container.wantsLayer = true
        container.layer?.backgroundColor = NSColor.clear.cgColor
        container.autoresizingMask = [.width, .height]
        self.rootContainer = container

        let quickContent = NSView(frame: container.bounds)
        quickContent.wantsLayer = true
        quickContent.layer?.backgroundColor = NSColor.clear.cgColor
        quickContent.autoresizingMask = [.width, .height]
        hosting.view.frame = quickContent.bounds
        quickContent.addSubview(hosting.view)
        self.quickContentContainer = quickContent

        // Quick Mode surface: authentic macOS 26+ Liquid Glass (`NSGlassEffectView`) using `.regular`
        // style + adaptive window-background tint so text/icons stay razor-sharp over BOTH pure white
        // plots/PDFs and dark wallpapers.
        // IMPORTANT: `hosting.view` MUST be mounted inside `glassView.contentView` (never as a sibling!)
        // because `NSGlassEffectView` elevates its glass lens above sibling views and only guarantees
        // correct z-order & vibrant foreground legibility for `contentView`.
        #if compiler(>=6.2)
        if #available(macOS 26.0, *) {
            let glassView = NSGlassEffectView(frame: container.bounds)
            glassView.style = .regular
            glassView.cornerRadius = Self.panelCornerRadius
            glassView.tintColor = Self.adaptiveGlassTint(intensity: 0.85)
            glassView.autoresizingMask = [.width, .height]
            glassView.contentView = quickContent
            self.quickSurfaceView = glassView
        } else {
            self.quickSurfaceView = Self.makeLegacyQuickSurfaceView(frame: container.bounds, content: quickContent)
        }
        #else
        self.quickSurfaceView = Self.makeLegacyQuickSurfaceView(frame: container.bounds, content: quickContent)
        #endif

        super.init()

        container.addSubview(quickSurfaceView)
        panel.contentView = container
        panel.delegate = self
        panel.minSize = NSSize(width: Self.quickWidth, height: Self.quickEmptyHeight)
        panel.onCancelOperation = { [weak self] in
            self?.hide()
        }
    }

    var isVisible: Bool {
        panel.isVisible && !isHiding
    }

    /// Computes a balanced adaptive tint color for `NSGlassEffectView` that preserves authentic
    /// Liquid Glass specular optics while guaranteeing crisp foreground contrast over pure white
    /// and pure black backgrounds alike.
    /// - Parameter intensity: User slider in `0.3...1.0` (higher = airier glass, lower = more frost).
    static func adaptiveGlassTint(intensity: Double) -> NSColor {
        let clamped = min(max(intensity, 0.3), 1.0)
        // Default 0.85 -> alpha ~0.44; 1.0 (Airy) -> ~0.36; 0.3 (Frosted) -> ~0.72
        let alpha = CGFloat(0.87 - clamped * 0.51)
        // Neutral glass, as on the website: the warmth comes from the light the ƒ throws inside it.
        return ScalarBrand.quickGlassTint(alpha: alpha)
    }

    private static func makeLegacyQuickSurfaceView(frame: NSRect, content: NSView) -> NSVisualEffectView {
        let visualEffect = NSVisualEffectView(frame: frame)
        visualEffect.material = .hudWindow
        visualEffect.blendingMode = .behindWindow
        visualEffect.state = .active
        visualEffect.isEmphasized = true
        visualEffect.wantsLayer = true
        visualEffect.layer?.cornerRadius = Self.panelCornerRadius
        visualEffect.layer?.cornerCurve = .continuous
        visualEffect.layer?.masksToBounds = true
        visualEffect.autoresizingMask = [.width, .height]
        content.frame = visualEffect.bounds
        visualEffect.addSubview(content)
        return visualEffect
    }

    func updateGlassStyle(intensity: Double) {
        currentGlassIntensity = intensity
        #if compiler(>=6.2)
        if #available(macOS 26.0, *), let glassView = quickSurfaceView as? NSGlassEffectView {
            // Always use `.regular` (NEVER `.clear`) so Apple's frosted blur + specular glass
            // optics keep Quick Mode text effortlessly legible over any bright or busy surface.
            glassView.style = .regular
            glassView.tintColor = Self.adaptiveGlassTint(intensity: intensity)
        }
        #endif
    }

    func refreshAppearance() {
        updateGlassStyle(intensity: currentGlassIntensity)
    }

    func toggle() {
        if isVisible {
            hide()
        } else {
            show()
        }
    }

    func show() {
        visibilityAnimationToken &+= 1
        let wasVisible = panel.isVisible
        let wasHiding = isHiding
        isHiding = false

        let reduceMotion = NSWorkspace.shared.accessibilityDisplayShouldReduceMotion

        if !wasVisible {
            let targetSize = NSSize(width: Self.quickWidth, height: currentQuickHeight)
            let targetFrame = centeredActiveScreenFrame(for: targetSize)

            let startFrame = reduceMotion
                ? targetFrame
                : targetFrame.offsetBy(dx: 0, dy: -6)
            panel.setFrame(startFrame, display: true)
            panel.alphaValue = 0.0
            panel.makeKeyAndOrderFront(nil)
            NSApp.activate(ignoringOtherApps: true)

            let token = visibilityAnimationToken
            NSAnimationContext.runAnimationGroup({ ctx in
                ctx.duration = reduceMotion ? 0.12 : 0.16
                ctx.timingFunction = Self.silkyTiming
                ctx.allowsImplicitAnimation = true
                panel.animator().alphaValue = 1.0
                if !reduceMotion {
                    panel.animator().setFrame(targetFrame, display: false)
                }
            }, completionHandler: { [weak self] in
                Task { @MainActor [weak self] in
                    guard let self, self.visibilityAnimationToken == token else { return }
                    self.panel.invalidateShadow()
                }
            })
        } else if wasHiding {
            // Reversing an in-flight dismiss: smoothly recover opacity from its current value.
            panel.makeKeyAndOrderFront(nil)
            NSApp.activate(ignoringOtherApps: true)
            let token = visibilityAnimationToken
            NSAnimationContext.runAnimationGroup({ ctx in
                ctx.duration = 0.12
                ctx.timingFunction = Self.silkyTiming
                ctx.allowsImplicitAnimation = true
                panel.animator().alphaValue = 1.0
            }, completionHandler: { [weak self] in
                Task { @MainActor [weak self] in
                    guard let self, self.visibilityAnimationToken == token else { return }
                    self.panel.invalidateShadow()
                }
            })
        } else {
            panel.makeKeyAndOrderFront(nil)
            NSApp.activate(ignoringOtherApps: true)
        }

        onPanelShown?()
    }

    func hide() {
        guard panel.isVisible && !isHiding else { return }
        isHiding = true
        pendingHeightTask?.cancel()
        visibilityAnimationToken &+= 1
        let token = visibilityAnimationToken

        NSAnimationContext.runAnimationGroup({ ctx in
            ctx.duration = 0.11
            ctx.timingFunction = Self.exitTiming
            ctx.allowsImplicitAnimation = true
            panel.animator().alphaValue = 0.0
        }, completionHandler: { [weak self] in
            Task { @MainActor [weak self] in
                guard let self, self.visibilityAnimationToken == token else { return }
                self.isHiding = false
                self.panel.orderOut(nil)
                self.panel.alphaValue = 1.0
                self.onPanelHidden?()
            }
        })
    }

    /// Smoothly morphs the Quick Mode panel height while keeping the top Spotlight input bar anchored.
    /// Rapid height requests while visible are coalesced over a single frame to prevent jitter.
    func setQuickHeight(_ height: CGFloat, animated: Bool = true) {
        let maxAllowed: CGFloat
        if let screen = panel.screen ?? activeScreen() {
            maxAllowed = min(Self.quickMaxPlotHeight, screen.visibleFrame.height - 80)
        } else {
            maxAllowed = Self.quickMaxPlotHeight
        }
        let clampedHeight = ceil(min(max(Self.quickEmptyHeight, height), maxAllowed))
        guard abs(currentQuickHeight - clampedHeight) > 1.0 else { return }

        pendingHeightTask?.cancel()

        if animated && isVisible {
            pendingHeightTask = Task { @MainActor [weak self] in
                // Single-frame (16ms) coalesce so fast typing / toggling never thrashes frames.
                try? await Task.sleep(for: .milliseconds(16))
                guard !Task.isCancelled, let self else { return }
                self.applyQuickHeight(clampedHeight, animated: true)
            }
        } else {
            applyQuickHeight(clampedHeight, animated: false)
        }
    }

    private func applyQuickHeight(_ clampedHeight: CGFloat, animated: Bool) {
        currentQuickHeight = clampedHeight

        let currentFrame = panel.frame
        let targetSize = NSSize(width: Self.quickWidth, height: clampedHeight)
        let newOriginY = currentFrame.maxY - targetSize.height
        var targetFrame = NSRect(origin: NSPoint(x: currentFrame.origin.x, y: newOriginY), size: targetSize)

        if let screen = panel.screen ?? activeScreen() {
            let visible = screen.visibleFrame
            targetFrame.origin.y = max(targetFrame.origin.y, visible.minY + 16)
        }

        frameAnimationToken &+= 1
        let token = frameAnimationToken

        if animated && isVisible {
            let reduceMotion = NSWorkspace.shared.accessibilityDisplayShouldReduceMotion
            NSAnimationContext.runAnimationGroup({ ctx in
                ctx.duration = reduceMotion ? 0.12 : 0.18
                ctx.timingFunction = Self.silkyTiming
                ctx.allowsImplicitAnimation = true
                panel.animator().setFrame(targetFrame, display: false)
            }, completionHandler: { [weak self] in
                Task { @MainActor [weak self] in
                    guard let self, self.frameAnimationToken == token else { return }
                    self.panel.invalidateShadow()
                }
            })
        } else {
            panel.setFrame(targetFrame, display: false)
            panel.invalidateShadow()
        }
    }

    private func activeScreen() -> NSScreen? {
        let mouseLoc = NSEvent.mouseLocation
        return NSScreen.screens.first(where: { NSMouseInRect(mouseLoc, $0.frame, false) }) ?? NSScreen.main
    }

    private func centeredActiveScreenFrame(for size: NSSize) -> NSRect {
        guard let screen = activeScreen() else {
            return NSRect(origin: panel.frame.origin, size: size)
        }
        let visible = screen.visibleFrame
        let x = visible.midX - size.width * 0.5
        // Anchor top of Spotlight bar at ~72% screen height so expanding downward feels effortless
        let topY = visible.minY + visible.height * 0.72
        let y = topY - size.height
        let clampedY = min(max(y, visible.minY + 24), visible.maxY - size.height - 24)
        return NSRect(origin: NSPoint(x: x, y: clampedY), size: size)
    }

    // MARK: - NSWindowDelegate

    func windowDidResignKey(_ notification: Notification) {
        if shouldHideOnBlur() {
            hide()
        }
    }
}
