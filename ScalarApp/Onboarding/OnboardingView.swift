import ScalarCore
import SwiftUI

/// Root of Scalar's first-run welcome tour: the brand canvas, lit from above,
/// with its engineering-paper grid, the current step, and a navigation footer. Follows the app's
/// light / dark appearance.
struct OnboardingView: View {
    @Bindable var model: OnboardingModel
    let demo: ScalarViewModel

    static let size = CGSize(width: 820, height: 600)
    static let stepAnimation: Animation = .easeInOut(duration: 0.28)

    private var showsFooter: Bool {
        model.step != .welcome
    }

    var body: some View {
        ZStack {
            ScalarBrand.canvas
            ScalarAmbientLight()
            OnboardingPaper()

            VStack(spacing: 0) {
                header
                    .frame(height: 52)

                ZStack {
                    stepContent
                        .id(model.step)
                        .transition(.opacity)
                }
                .padding(.horizontal, 56)
                .frame(maxWidth: .infinity, maxHeight: .infinity)

                footer
                    .frame(height: 68)
            }
        }
        .frame(width: Self.size.width, height: Self.size.height)
        .scalarWindowRoot()
        .ignoresSafeArea()
        .focusEffectDisabled()
        .background(hiddenShortcuts)
    }

    @ViewBuilder
    private var stepContent: some View {
        switch model.step {
        case .welcome:
            WelcomeStepView(model: model)
        case .summon:
            SummonStepView(model: model)
        case .tryIt:
            TryItStepView(model: model, demo: demo)
        case .personalize:
            PersonalizeStepView(model: model)
        case .workbench:
            WorkbenchStepView(model: model)
        case .ready:
            ReadyStepView(model: model)
        }
    }

    // MARK: Header

    private var header: some View {
        HStack {
            Spacer(minLength: 0)
            if !model.isLastStep {
                Button("Skip") {
                    model.onSkip?()
                }
                .buttonStyle(OnboardingGhostButtonStyle())
                .help("Skip the tour. You can replay it from the menu bar.")
                .transition(.opacity)
            }
        }
        .padding(.horizontal, 16)
        .padding(.top, 4)
        .animation(.easeOut(duration: 0.2), value: model.isLastStep)
    }

    // MARK: Footer

    private var footer: some View {
        HStack(spacing: 12) {
            Button {
                withAnimation(Self.stepAnimation) { model.goBack() }
            } label: {
                HStack(spacing: 4) {
                    Image(systemName: "chevron.left")
                        .font(.system(size: 10.5, weight: .semibold))
                    Text("Back")
                }
            }
            .buttonStyle(OnboardingGhostButtonStyle())
            .disabled(!model.canGoBack)
            .opacity(model.canGoBack ? 1 : 0)

            Spacer(minLength: 0)

            // Only present while the footer shows, so Welcome's own button is the sole default.
            if showsFooter {
                Button {
                    withAnimation(Self.stepAnimation) { model.performPrimaryAction() }
                } label: {
                    Text(model.step.primaryActionTitle)
                        .frame(minWidth: 84)
                }
                .buttonStyle(ScalarProminentButtonStyle(size: .large))
                .keyboardShortcut(.defaultAction)
            }
        }
        .overlay {
            OnboardingProgress(steps: model.progressSteps, current: model.step) { target in
                guard target.rawValue < model.step.rawValue else { return }
                withAnimation(Self.stepAnimation) { model.step = target }
            }
        }
        .padding(.horizontal, 24)
        .frame(maxHeight: .infinity)
        .overlay(alignment: .top) {
            HairlineDivider()
        }
        .opacity(showsFooter ? 1 : 0)
        .allowsHitTesting(showsFooter)
        .animation(.easeOut(duration: 0.25), value: showsFooter)
    }

    /// Invisible buttons that carry extra keyboard shortcuts (⌘[ to go back).
    private var hiddenShortcuts: some View {
        Button("") {
            guard model.canGoBack else { return }
            withAnimation(Self.stepAnimation) { model.goBack() }
        }
        .keyboardShortcut("[", modifiers: .command)
        .opacity(0)
        .frame(width: 0, height: 0)
        .accessibilityHidden(true)
    }
}
