import AppKit
import Observation
import ScalarCore
import SwiftUI

/// Shared state for Scalar's first-run welcome experience.
///
/// Owned by `OnboardingWindowController`, which feeds it raw keyboard state (held modifiers,
/// global-hotkey presses, shortcut recording) so the SwiftUI step views stay purely declarative.
@Observable
@MainActor
final class OnboardingModel {
    enum Step: Int, CaseIterable, Identifiable {
        case welcome
        case summon
        case tryIt
        case personalize
        case workbench
        case ready

        var id: Int { rawValue }

        /// Short name used for the progress indicator's tooltips and accessibility labels.
        var shortTitle: String {
            switch self {
            case .welcome: return "Welcome"
            case .summon: return "Shortcut"
            case .tryIt: return "Quick Bar"
            case .personalize: return "Conventions"
            case .workbench: return "Workbench"
            case .ready: return "Done"
            }
        }

        var primaryActionTitle: String {
            switch self {
            case .welcome: return "Get Started"
            case .ready: return "Open Scalar"
            default: return "Continue"
            }
        }
    }

    /// Engineering conventions presets offered on the Preferences step.
    enum Discipline: String, CaseIterable, Identifiable {
        case engineering
        case mathematics
        case science

        var id: String { rawValue }

        var title: String {
            switch self {
            case .engineering: return "Electrical Engineering"
            case .mathematics: return "Mathematics"
            case .science: return "Science & Physics"
            }
        }

        var summary: String {
            switch self {
            case .engineering: return "j notation, SI prefixes, ∥ operator"
            case .mathematics: return "i notation, plain decimals"
            case .science: return "i notation, scientific notation"
            }
        }

        /// The same two quantities written in this convention: a complex number and a resistance.
        var previewLines: [String] {
            switch self {
            case .engineering: return ["Z = 3 + 4j", "R = 4.7\\,\\text{k}"]
            case .mathematics: return ["z = 3 + 4i", "R = 4700"]
            case .science: return ["z = 3 + 4i", "R = 4.7 \\times 10^{3}"]
            }
        }

        var imagUnit: ImagUnit {
            self == .engineering ? .j : .i
        }

        var numberFormat: NumberFormatStyle {
            switch self {
            case .engineering: return .engineering
            case .mathematics: return .standard
            case .science: return .scientific
            }
        }
    }

    let settings: ScalarSettings

    var step: Step = .welcome

    // MARK: Keyboard state (fed by OnboardingWindowController)

    /// Carbon modifier mask currently held while the onboarding window is key.
    var heldModifiers: UInt32 = 0
    /// `true` while the shortcut's main key (e.g. Space) is physically held.
    var isMainKeyDown: Bool = false
    /// Number of times the global shortcut fired during onboarding.
    var hotKeyPressCount: Int = 0
    /// Short-lived flag that pushes every keycap down when the global shortcut fires.
    var isHotKeyFlashing: Bool = false
    /// `true` while the Shortcut step is listening for a replacement shortcut.
    var isRecordingShortcut: Bool = false
    /// Bumped to ask the Quick Bar demo to focus its input field.
    var demoFocusTrigger: Int = 0
    /// `true` when the current shortcut could not be registered (another app already owns it).
    var hotKeyConflict: Bool = false

    // MARK: Callbacks wired by the window controller

    @ObservationIgnored var onFinish: (() -> Void)?
    @ObservationIgnored var onSkip: (() -> Void)?
    @ObservationIgnored var onHotKeyChanged: ((UInt32, UInt32) -> Void)?
    @ObservationIgnored var onThemeChanged: ((AppTheme) -> Void)?
    @ObservationIgnored var onDockIconChanged: ((Bool) -> Void)?
    /// Reports whether the global shortcut is currently registered with the system.
    @ObservationIgnored var isHotKeyRegistered: (() -> Bool)?

    @ObservationIgnored private var flashTask: Task<Void, Never>?

    init(settings: ScalarSettings) {
        self.settings = settings
    }

    // MARK: Navigation

    var canGoBack: Bool { step != .welcome }
    var isLastStep: Bool { step == .ready }
    /// Steps shown in the footer's progress indicator (Welcome has no footer).
    var progressSteps: [Step] { Step.allCases.filter { $0 != .welcome } }

    func advance() {
        isRecordingShortcut = false
        if let next = Step(rawValue: step.rawValue + 1) {
            step = next
        } else {
            onFinish?()
        }
    }

    func goBack() {
        isRecordingShortcut = false
        if let previous = Step(rawValue: step.rawValue - 1) {
            step = previous
        }
    }

    func performPrimaryAction() {
        if isLastStep {
            onFinish?()
        } else {
            advance()
        }
    }

    // MARK: Global shortcut

    var hotKeyDisplayString: String {
        HotKeyFormatter.displayString(
            keyCode: settings.globalHotkeyKeyCode,
            carbonModifiers: settings.globalHotkeyModifiers
        )
    }

    /// The shortcut with a space before the key name, for running text ("⌥ Space").
    var hotKeyProseString: String {
        let key = HotKeyFormatter.keyName(for: settings.globalHotkeyKeyCode)
        let full = hotKeyDisplayString
        guard full.hasSuffix(key) else { return full }
        let modifiers = String(full.dropLast(key.count))
        return modifiers.isEmpty ? key : "\(modifiers) \(key)"
    }

    var hasPressedHotKey: Bool { hotKeyPressCount > 0 }

    /// Called when the real global shortcut fires while onboarding is on screen.
    func registerHotKeyPress() {
        isRecordingShortcut = false
        hotKeyConflict = false
        hotKeyPressCount += 1
        isHotKeyFlashing = true
        NSHapticFeedbackManager.defaultPerformer.perform(.levelChange, performanceTime: .now)

        flashTask?.cancel()
        flashTask = Task { @MainActor [weak self] in
            try? await Task.sleep(for: .milliseconds(220))
            guard !Task.isCancelled else { return }
            self?.isHotKeyFlashing = false
        }

        if step == .tryIt {
            demoFocusTrigger &+= 1
        }
    }

    func applyRecordedShortcut(keyCode: UInt32, modifiers: UInt32) {
        settings.globalHotkeyKeyCode = keyCode
        settings.globalHotkeyModifiers = modifiers
        isRecordingShortcut = false
        // A freshly chosen shortcut has not been tried yet.
        hotKeyPressCount = 0
        onHotKeyChanged?(keyCode, modifiers)
        refreshHotKeyAvailability()
    }

    func refreshHotKeyAvailability() {
        hotKeyConflict = !(isHotKeyRegistered?() ?? true)
    }

    // MARK: Preferences

    var selectedDiscipline: Discipline? {
        Discipline.allCases.first {
            $0.imagUnit == settings.imagUnit && $0.numberFormat == settings.numberFormat
        }
    }

    func applyDiscipline(_ discipline: Discipline) {
        settings.imagUnit = discipline.imagUnit
        settings.numberFormat = discipline.numberFormat
        if discipline == .engineering {
            settings.enableSIPrefixes = true
            settings.enableParallelOp = true
        }
    }

    func applyTheme(_ theme: AppTheme) {
        settings.theme = theme
        onThemeChanged?(theme)
    }

    func setLaunchAtLogin(_ enabled: Bool) {
        settings.launchAtLogin = enabled
        LoginItemService.setEnabled(enabled)
    }

    func setShowDockIcon(_ enabled: Bool) {
        settings.showDockIcon = enabled
        onDockIconChanged?(enabled)
    }
}
