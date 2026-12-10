import SwiftUI
import ScalarCore

/// Root container hosted inside `ScalarPanel`.
/// Smoothly crossfades between the pure Liquid Glass `QuickModeView` and the calm,
/// high-legibility native workbench `ComprehensiveModeView`, synchronized with AppKit's
/// Core Animation frame and surface morph.
struct MainPanelView: View {
    @Bindable var vm: ScalarViewModel
    var onSetComprehensiveMode: (Bool) -> Void
    var onUpdateQuickHeight: (CGFloat) -> Void
    var onGlassIntensityChanged: (Double) -> Void
    var onOpenSettings: () -> Void
    var onDismiss: () -> Void

    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    private var modeAnimation: Animation {
        reduceMotion ? .easeOut(duration: 0.14) : .smooth(duration: 0.24)
    }

    var body: some View {
        ZStack {
            if vm.isComprehensiveMode {
                ComprehensiveModeView(
                    vm: vm,
                    onCollapse: {
                        onSetComprehensiveMode(false)
                        withAnimation(modeAnimation) {
                            vm.isComprehensiveMode = false
                        }
                    },
                    onOpenSettings: onOpenSettings
                )
                .transition(.opacity)
            } else {
                QuickModeView(
                    vm: vm,
                    onExpand: {
                        onSetComprehensiveMode(true)
                        withAnimation(modeAnimation) {
                            vm.isComprehensiveMode = true
                        }
                        vm.evaluateActiveSheet()
                    },
                    onUpdateHeight: onUpdateQuickHeight,
                    onOpenSettings: onOpenSettings,
                    onDismiss: onDismiss
                )
                .transition(.opacity)
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .onChange(of: vm.isComprehensiveMode) { _, expanded in
            onSetComprehensiveMode(expanded)
        }
        .onChange(of: vm.settings.glassIntensity) { _, newVal in
            onGlassIntensityChanged(newVal)
        }
    }
}
