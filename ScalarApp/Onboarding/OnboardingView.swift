import ScalarCore
import SwiftUI

/// Root of Scalar's first-run welcome experience: an animated aurora stage, the current step
/// (cross-faded with a depth-of-field blur), and a persistent navigation footer.
struct OnboardingView: View {
    @Bindable var model: OnboardingModel
    let demo: ScalarViewModel

    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    static let size = CGSize(width: 820, height: 600)
    static let stepAnimation: Animation = .spring(response: 0.55, dampingFraction: 0.9)

    private var showsFooterControls: Bool {
        model.step != .welcome
    }

    var body: some View {
        ZStack {
            OnboardingBackdrop()

            VStack(spacing: 0) {
                header
                    .frame(height: 52)

                ZStack {
                    stepContent
                        .id(model.step)
                        .transition(.onboardingStep(reduceMotion: reduceMotion))
                }
                .padding(.horizontal, 56)
                .frame(maxWidth: .infinity, maxHeight: .infinity)

                footer
                    .frame(height: 84)
            }
        }
        .frame(width: Self.size.width, height: Self.size.height)
        .ignoresSafeArea()
        .environment(\.colorScheme, .dark)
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
                .help("Skip the tour — you can replay it from the menu bar")
                .transition(.opacity)
            }
        }
        .padding(.horizontal, 18)
        .padding(.top, 4)
        .animation(.easeOut(duration: 0.2), value: model.isLastStep)
    }

    // MARK: Footer

    private var footer: some View {
        ZStack {
            HStack(spacing: 12) {
                if model.canGoBack {
                    Button {
                        withAnimation(Self.stepAnimation) { model.goBack() }
                    } label: {
                        HStack(spacing: 5) {
                            Image(systemName: "chevron.left")
                                .font(.system(size: 11, weight: .semibold))
                            Text("Back")
                        }
                    }
                    .buttonStyle(OnboardingGhostButtonStyle())
                    .transition(.opacity)
                }

                Spacer(minLength: 0)

                if showsFooterControls {
                    Button(model.step.primaryActionTitle) {
                        withAnimation(Self.stepAnimation) { model.performPrimaryAction() }
                    }
                    .buttonStyle(OnboardingPrimaryButtonStyle())
                    .keyboardShortcut(.defaultAction)
                    .transition(.opacity.combined(with: .scale(scale: 0.95)))
                }
            }

            OnboardingProgressDots(steps: model.progressSteps, current: model.step) { target in
                guard target.rawValue < model.step.rawValue else { return }
                withAnimation(Self.stepAnimation) { model.step = target }
            }
            .opacity(showsFooterControls ? 1 : 0)
        }
        .padding(.horizontal, 28)
        .padding(.bottom, 6)
        .overlay(alignment: .top) {
            Rectangle()
                .fill(
                    LinearGradient(
                        colors: [.clear, Color.white.opacity(0.09), .clear],
                        startPoint: .leading,
                        endPoint: .trailing
                    )
                )
                .frame(height: 0.5)
                .opacity(showsFooterControls ? 1 : 0)
        }
        .animation(.easeOut(duration: 0.25), value: showsFooterControls)
        .animation(.easeOut(duration: 0.2), value: model.canGoBack)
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
