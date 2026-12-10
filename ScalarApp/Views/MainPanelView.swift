import SwiftUI
import ScalarCore

/// Root container hosted inside `ScalarPanel` for the Liquid Glass Quick Mode Spotlight bar.
struct MainPanelView: View {
    @Bindable var vm: ScalarViewModel
    var onExpand: (String, ScalarViewModel.PlotTab?) -> Void
    var onUpdateQuickHeight: (CGFloat) -> Void
    var onGlassIntensityChanged: (Double) -> Void
    var onOpenSettings: () -> Void
    var onDismiss: () -> Void

    var body: some View {
        QuickModeView(
            vm: vm,
            onExpand: onExpand,
            onUpdateHeight: onUpdateQuickHeight,
            onOpenSettings: onOpenSettings,
            onDismiss: onDismiss
        )
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        // Molten orange for system controls, whatever accent is set in System Settings. The glass
        // keeps the system's vibrant text styles, so no brand inks here.
        .tint(ScalarBrand.accent)
        .onChange(of: vm.settings.glassIntensity) { _, newVal in
            onGlassIntensityChanged(newVal)
        }
    }
}
