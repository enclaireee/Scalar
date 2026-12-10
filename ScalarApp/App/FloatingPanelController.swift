import AppKit
import QuartzCore
import SwiftUI

/// Non-activating transparent borderless floating NSPanel that appears instantaneously over
/// full-screen apps and all macOS Spaces.
/// Quick Mode uses authentic Apple Liquid Glass (`NSGlassEffectView` with `.regular` style +
/// adaptive legibility tint and content properly hosted inside `contentView`);
/// Expanded Mode transitions smoothly to a calm, high-legibility native macOS window surface
/// (`NSVisualEffectView`) topped with floating SwiftUI Liquid Glass toolbar islands.
final class ScalarPanel: NSPanel {
    override var canBecomeKey: Bool { true }
    override var canBecomeMain: Bool { true }

    var onCancelOperation: (() -> Void)?

    init(contentRect: NSRect) {
        super.init(
            contentRect: contentRect,
            styleMask: [.nonactivatingPanel, .borderless, .resizable],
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

    override func cancelOperation(_ sender: Any?) {
        if let onCancelOperation {
            onCancelOperation()
        } else {
            orderOut(nil)
        }
    }
}

/// Manages the lifecycle, positioning, dual-surface window chrome (Liquid Glass for Quick Mode,
/// calm solid/translucent native window for Expanded Mode), and butter-smooth Core Animation
/// morphing of `ScalarPanel`.
@MainActor
final class FloatingPanelController: NSObject, NSWindowDelegate {
    let panel: ScalarPanel
    private let hostingController: NSViewController
    private let rootContainer: NSView
    private let quickSurfaceView: NSView
    private let quickContentContainer: NSView
    private let workbenchSurfaceView: NSVisualEffectView

    private(set) var isComprehensiveMode: Bool = false
    private(set) var currentQuickHeight: CGFloat = FloatingPanelController.quickEmptyHeight
    private var currentGlassIntensity: Double = 0.85
    private var isHiding: Bool = false
    private var isModeTransitioning: Bool = false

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
    static let expandedCornerRadius: CGFloat = 18

    static let quickSize = NSSize(width: quickWidth, height: quickEmptyHeight)
    static let comprehensiveSize = NSSize(width: 980, height: 640)
    static let comprehensiveMinSize = NSSize(width: 780, height: 500)

    /// Apple silky deceleration ease-out curve for entrances, resizes, and mode morphs.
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

        // Expanded Mode surface: calm, low-distraction native window backdrop (disabled/hidden in Quick Mode).
        let workbenchEffect = NSVisualEffectView(frame: container.bounds)
        workbenchEffect.material = .underWindowBackground
        workbenchEffect.blendingMode = .behindWindow
        workbenchEffect.state = .active
        workbenchEffect.isEmphasized = false
        workbenchEffect.wantsLayer = true
        workbenchEffect.layer?.cornerRadius = Self.expandedCornerRadius
        workbenchEffect.layer?.cornerCurve = .continuous
        workbenchEffect.layer?.masksToBounds = true
        workbenchEffect.autoresizingMask = [.width, .height]
        workbenchEffect.alphaValue = 0.0
        workbenchEffect.isHidden = true
        self.workbenchSurfaceView = workbenchEffect

        super.init()

        // Stack workbench behind quickSurfaceView so Quick Mode's NSGlassEffectView owns `hosting.view`
        // inside its `contentView`, while Expanded Mode mounts `hosting.view` directly over
        // `workbenchSurfaceView` so SwiftUI's floating Liquid Glass toolbar islands render natively
        // without nested-glass interference.
        container.addSubview(workbenchSurfaceView)
        container.addSubview(quickSurfaceView)
        mountHostingView(forComprehensiveMode: false)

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
        return NSColor(name: nil) { appearance in
            let isDark = appearance.bestMatch(from: [.darkAqua, .aqua]) == .darkAqua
            if isDark {
                return NSColor(calibratedWhite: 0.10, alpha: min(alpha + 0.06, 0.80))
            } else {
                return NSColor(calibratedWhite: 0.96, alpha: alpha)
            }
        }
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

    /// Mounts `hostingController.view` into the proper parent for the current mode:
    /// - Quick Mode: inside `quickContentContainer` (which is `NSGlassEffectView.contentView`)
    /// - Expanded Mode: directly in `rootContainer` above `workbenchSurfaceView`
    private func mountHostingView(forComprehensiveMode expanded: Bool) {
        let targetParent = expanded ? rootContainer : quickContentContainer
        let hostView = hostingController.view
        if hostView.superview !== targetParent {
            hostView.removeFromSuperview()
            hostView.frame = targetParent.bounds
            hostView.autoresizingMask = [.width, .height]
            targetParent.addSubview(hostView)
        } else {
            hostView.frame = targetParent.bounds
        }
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
            let targetSize = isComprehensiveMode
                ? Self.comprehensiveSize
                : NSSize(width: Self.quickWidth, height: currentQuickHeight)
            let targetFrame = centeredActiveScreenFrame(for: targetSize)

            // Ensure only the active mode's surface runs GPU compositing on entry.
            quickSurfaceView.isHidden = isComprehensiveMode
            quickSurfaceView.alphaValue = isComprehensiveMode ? 0.0 : 1.0
            workbenchSurfaceView.isHidden = !isComprehensiveMode
            workbenchSurfaceView.alphaValue = isComprehensiveMode ? 1.0 : 0.0
            mountHostingView(forComprehensiveMode: isComprehensiveMode)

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
        guard !isComprehensiveMode else { return }
        let maxAllowed: CGFloat
        if let screen = panel.screen ?? activeScreen() {
            maxAllowed = min(Self.quickMaxPlotHeight, screen.visibleFrame.height - 80)
        } else {
            maxAllowed = Self.quickMaxPlotHeight
        }
        let clampedHeight = ceil(min(max(Self.quickEmptyHeight, height), maxAllowed))
        guard abs(currentQuickHeight - clampedHeight) > 1.0 else { return }

        pendingHeightTask?.cancel()

        // Never snap the window mid-mode-transition; record desired height and settle on completion.
        if isModeTransitioning {
            currentQuickHeight = clampedHeight
            return
        }

        if animated && isVisible {
            pendingHeightTask = Task { @MainActor [weak self] in
                // Single-frame (16ms) coalesce so fast typing / toggling never thrashes frames.
                try? await Task.sleep(for: .milliseconds(16))
                guard !Task.isCancelled, let self, !self.isComprehensiveMode else { return }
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

    func setComprehensiveMode(_ expanded: Bool, animated: Bool = true) {
        guard isComprehensiveMode != expanded else { return }
        isComprehensiveMode = expanded
        pendingHeightTask?.cancel()

        let targetSize = expanded
            ? Self.comprehensiveSize
            : NSSize(width: Self.quickWidth, height: currentQuickHeight)
        panel.minSize = expanded
            ? Self.comprehensiveMinSize
            : NSSize(width: Self.quickWidth, height: Self.quickEmptyHeight)

        let currentFrame = panel.frame
        let newOriginX = currentFrame.midX - targetSize.width * 0.5
        let newOriginY = currentFrame.maxY - targetSize.height
        var targetFrame = NSRect(origin: NSPoint(x: newOriginX, y: newOriginY), size: targetSize)

        if let screen = panel.screen ?? activeScreen() {
            let visible = screen.visibleFrame
            targetFrame.origin.x = min(max(targetFrame.origin.x, visible.minX + 12), visible.maxX - targetFrame.width - 12)
            targetFrame.origin.y = min(max(targetFrame.origin.y, visible.minY + 12), visible.maxY - targetFrame.height - 12)
        }

        frameAnimationToken &+= 1
        let token = frameAnimationToken

        // Place hosting view inside `glassView.contentView` for Quick Mode, or over `workbenchSurfaceView`
        // for Expanded Mode so SwiftUI Liquid Glass toolbar islands compose cleanly.
        mountHostingView(forComprehensiveMode: expanded)

        if animated && isVisible {
            isModeTransitioning = true
            quickSurfaceView.isHidden = false
            workbenchSurfaceView.isHidden = false

            let reduceMotion = NSWorkspace.shared.accessibilityDisplayShouldReduceMotion
            NSAnimationContext.runAnimationGroup({ ctx in
                ctx.duration = reduceMotion ? 0.16 : 0.25
                ctx.timingFunction = Self.silkyTiming
                ctx.allowsImplicitAnimation = true
                panel.animator().setFrame(targetFrame, display: false)
                quickSurfaceView.animator().alphaValue = expanded ? 0.0 : 1.0
                workbenchSurfaceView.animator().alphaValue = expanded ? 1.0 : 0.0
            }, completionHandler: { [weak self] in
                Task { @MainActor [weak self] in
                    guard let self, self.frameAnimationToken == token else { return }
                    self.isModeTransitioning = false
                    // Hide the inactive surface so WindowServer skips unused glass/vibrancy passes.
                    self.quickSurfaceView.isHidden = self.isComprehensiveMode
                    self.workbenchSurfaceView.isHidden = !self.isComprehensiveMode
                    self.panel.invalidateShadow()
                    if !self.isComprehensiveMode {
                        if abs(self.panel.frame.height - self.currentQuickHeight) > 0.5 {
                            self.applyQuickHeight(self.currentQuickHeight, animated: true)
                        }
                        self.onPanelShown?()
                    }
                }
            })
        } else {
            isModeTransitioning = false
            quickSurfaceView.alphaValue = expanded ? 0.0 : 1.0
            quickSurfaceView.isHidden = expanded
            workbenchSurfaceView.alphaValue = expanded ? 1.0 : 0.0
            workbenchSurfaceView.isHidden = !expanded
            panel.setFrame(targetFrame, display: true)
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
        if shouldHideOnBlur() && !isComprehensiveMode {
            hide()
        }
    }
}
