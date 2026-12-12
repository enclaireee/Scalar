import Foundation
import Observation

public enum AngleMode: String, Codable, Sendable, CaseIterable, Identifiable {
    case rad
    case deg

    public var id: String { rawValue }
    public var displayName: String {
        switch self {
        case .rad: return "RAD"
        case .deg: return "DEG"
        }
    }
}

public enum ImagUnit: String, Codable, Sendable, CaseIterable, Identifiable {
    case j
    case i

    public var id: String { rawValue }
    public var displayName: String { rawValue }
}

public enum NumberFormatStyle: String, Codable, Sendable, CaseIterable, Identifiable {
    case engineering
    case scientific
    case standard

    public var id: String { rawValue }
    public var displayName: String {
        switch self {
        case .engineering: return "Engineering"
        case .scientific: return "Scientific"
        case .standard: return "Standard"
        }
    }
}

/// Which form leads on a Workbench line whose answer is a single number.
public enum WorkbenchAnswerLead: String, Codable, Sendable, CaseIterable, Identifiable {
    /// `338.63` first, with the exact form `50000/(47π)` beside it.
    case decimal
    /// The exact form first, with `≈ 338.63` beside it.
    case exact

    public var id: String { rawValue }
    public var displayName: String {
        switch self {
        case .decimal: return "Decimal"
        case .exact: return "Exact"
        }
    }
}

public enum AppTheme: String, Codable, Sendable, CaseIterable, Identifiable {
    case system
    case dark
    case light

    public var id: String { rawValue }
    public var displayName: String {
        switch self {
        case .system: return "System"
        case .dark: return "Dark"
        case .light: return "Light"
        }
    }
}

@Observable
@MainActor
public final class ScalarSettings {
    public static let shared = ScalarSettings()

    private let defaults: UserDefaults

    private enum Keys {
        static let globalHotkeyKeyCode = "scalar.globalHotkeyKeyCode"
        static let globalHotkeyModifiers = "scalar.globalHotkeyModifiers"
        static let launchAtLogin = "scalar.launchAtLogin"
        static let showDockIcon = "scalar.showDockIcon"
        static let hideOnBlur = "scalar.hideOnBlur"
        static let angleMode = "scalar.angleMode"
        static let imagUnit = "scalar.imagUnit"
        static let numberFormat = "scalar.numberFormat"
        static let workbenchAnswerLead = "scalar.workbenchAnswerLead"
        static let decimalPrecision = "scalar.decimalPrecision"
        static let enableSIPrefixes = "scalar.enableSIPrefixes"
        static let enableParallelOp = "scalar.enableParallelOp"
        static let allowDoubleSlashParallel = "scalar.allowDoubleSlashParallel"
        static let autoNumericFallback = "scalar.autoNumericFallback"
        static let evalTimeoutSeconds = "scalar.evalTimeoutSeconds"
        static let idleSleepMinutes = "scalar.idleSleepMinutes"
        static let theme = "scalar.theme"
        static let glassIntensity = "scalar.glassIntensity"
        static let mathFontSize = "scalar.mathFontSize"
        static let automaticallyCheckForUpdates = "scalar.automaticallyCheckForUpdates"
        static let updateFeedURL = "scalar.updateFeedURL"
        static let completedOnboardingVersion = "scalar.completedOnboardingVersion"
    }

    public static let defaultHotkeyKeyCode: UInt32 = 49       // kVK_Space
    public static let defaultHotkeyModifiers: UInt32 = 2048   // Carbon optionKey (0x0800) = ⌥Space
    public static let defaultUpdateFeedURL = "https://api.github.com/repos/enclaireee/Scalar/releases/latest"

    /// Revision of the first-run welcome experience. Bump it when the onboarding gains a step that
    /// existing users should see once; anyone who completed an older revision is shown it again.
    public static let currentOnboardingVersion = 1

    public var globalHotkeyKeyCode: UInt32 {
        didSet { defaults.set(Int(globalHotkeyKeyCode), forKey: Keys.globalHotkeyKeyCode) }
    }

    public var globalHotkeyModifiers: UInt32 {
        didSet { defaults.set(Int(globalHotkeyModifiers), forKey: Keys.globalHotkeyModifiers) }
    }

    public var launchAtLogin: Bool {
        didSet { defaults.set(launchAtLogin, forKey: Keys.launchAtLogin) }
    }

    public var showDockIcon: Bool {
        didSet { defaults.set(showDockIcon, forKey: Keys.showDockIcon) }
    }

    public var hideOnBlur: Bool {
        didSet { defaults.set(hideOnBlur, forKey: Keys.hideOnBlur) }
    }

    public var angleMode: AngleMode {
        didSet { defaults.set(angleMode.rawValue, forKey: Keys.angleMode) }
    }

    public var imagUnit: ImagUnit {
        didSet { defaults.set(imagUnit.rawValue, forKey: Keys.imagUnit) }
    }

    public var numberFormat: NumberFormatStyle {
        didSet { defaults.set(numberFormat.rawValue, forKey: Keys.numberFormat) }
    }

    public var workbenchAnswerLead: WorkbenchAnswerLead {
        didSet { defaults.set(workbenchAnswerLead.rawValue, forKey: Keys.workbenchAnswerLead) }
    }

    public var decimalPrecision: Int {
        didSet {
            let clamped = min(max(decimalPrecision, 1), 15)
            if clamped != decimalPrecision {
                decimalPrecision = clamped
                return
            }
            defaults.set(decimalPrecision, forKey: Keys.decimalPrecision)
        }
    }

    public var enableSIPrefixes: Bool {
        didSet { defaults.set(enableSIPrefixes, forKey: Keys.enableSIPrefixes) }
    }

    public var enableParallelOp: Bool {
        didSet { defaults.set(enableParallelOp, forKey: Keys.enableParallelOp) }
    }

    public var allowDoubleSlashParallel: Bool {
        didSet { defaults.set(allowDoubleSlashParallel, forKey: Keys.allowDoubleSlashParallel) }
    }

    public var autoNumericFallback: Bool {
        didSet { defaults.set(autoNumericFallback, forKey: Keys.autoNumericFallback) }
    }

    public var evalTimeoutSeconds: Double {
        didSet {
            let sanitized = evalTimeoutSeconds.isFinite ? evalTimeoutSeconds : 3.0
            let clamped = min(max(sanitized, 0.5), 60.0)
            if clamped != evalTimeoutSeconds {
                evalTimeoutSeconds = clamped
                return
            }
            defaults.set(evalTimeoutSeconds, forKey: Keys.evalTimeoutSeconds)
        }
    }

    public var idleSleepMinutes: Int {
        didSet {
            let clamped = min(max(idleSleepMinutes, 1), 120)
            if clamped != idleSleepMinutes {
                idleSleepMinutes = clamped
                return
            }
            defaults.set(idleSleepMinutes, forKey: Keys.idleSleepMinutes)
        }
    }

    public var theme: AppTheme {
        didSet { defaults.set(theme.rawValue, forKey: Keys.theme) }
    }

    public var glassIntensity: Double {
        didSet {
            let sanitized = glassIntensity.isFinite ? glassIntensity : 0.72
            let clamped = min(max(sanitized, 0.0), 1.0)
            if clamped != glassIntensity {
                glassIntensity = clamped
                return
            }
            defaults.set(glassIntensity, forKey: Keys.glassIntensity)
        }
    }

    public var mathFontSize: Double {
        didSet {
            let sanitized = mathFontSize.isFinite ? mathFontSize : 18.0
            let clamped = min(max(sanitized, 10.0), 32.0)
            if clamped != mathFontSize {
                mathFontSize = clamped
                return
            }
            defaults.set(mathFontSize, forKey: Keys.mathFontSize)
        }
    }

    public var automaticallyCheckForUpdates: Bool {
        didSet { defaults.set(automaticallyCheckForUpdates, forKey: Keys.automaticallyCheckForUpdates) }
    }

    public var updateFeedURL: String {
        didSet { defaults.set(updateFeedURL, forKey: Keys.updateFeedURL) }
    }

    /// Onboarding revision the user last finished or dismissed (`0` = never seen).
    /// Deliberately untouched by `resetToDefaults()` so resetting preferences never replays the welcome flow.
    public var completedOnboardingVersion: Int {
        didSet { defaults.set(completedOnboardingVersion, forKey: Keys.completedOnboardingVersion) }
    }

    /// `true` until the current onboarding revision has been completed or dismissed once.
    public var needsOnboarding: Bool {
        completedOnboardingVersion < Self.currentOnboardingVersion
    }

    public func markOnboardingCompleted() {
        if completedOnboardingVersion < Self.currentOnboardingVersion {
            completedOnboardingVersion = Self.currentOnboardingVersion
        }
    }

    public init(userDefaults: UserDefaults = .standard) {
        self.defaults = userDefaults

        if userDefaults.object(forKey: Keys.globalHotkeyKeyCode) != nil {
            let raw = userDefaults.integer(forKey: Keys.globalHotkeyKeyCode)
            self.globalHotkeyKeyCode = UInt32(min(max(0, raw), Int(UInt32.max)))
        } else {
            self.globalHotkeyKeyCode = Self.defaultHotkeyKeyCode
        }

        if userDefaults.object(forKey: Keys.globalHotkeyModifiers) != nil {
            let raw = userDefaults.integer(forKey: Keys.globalHotkeyModifiers)
            self.globalHotkeyModifiers = UInt32(min(max(0, raw), Int(UInt32.max)))
        } else {
            self.globalHotkeyModifiers = Self.defaultHotkeyModifiers
        }

        self.launchAtLogin = userDefaults.object(forKey: Keys.launchAtLogin) as? Bool ?? false
        self.showDockIcon = userDefaults.object(forKey: Keys.showDockIcon) as? Bool ?? false
        self.hideOnBlur = userDefaults.object(forKey: Keys.hideOnBlur) as? Bool ?? true

        if let raw = userDefaults.string(forKey: Keys.angleMode), let val = AngleMode(rawValue: raw) {
            self.angleMode = val
        } else {
            self.angleMode = .rad
        }

        if let raw = userDefaults.string(forKey: Keys.imagUnit), let val = ImagUnit(rawValue: raw) {
            self.imagUnit = val
        } else {
            self.imagUnit = .j
        }

        if let raw = userDefaults.string(forKey: Keys.numberFormat), let val = NumberFormatStyle(rawValue: raw) {
            self.numberFormat = val
        } else {
            self.numberFormat = .engineering
        }

        if let raw = userDefaults.string(forKey: Keys.workbenchAnswerLead), let val = WorkbenchAnswerLead(rawValue: raw) {
            self.workbenchAnswerLead = val
        } else {
            self.workbenchAnswerLead = .decimal
        }

        if userDefaults.object(forKey: Keys.decimalPrecision) != nil {
            self.decimalPrecision = min(max(userDefaults.integer(forKey: Keys.decimalPrecision), 1), 15)
        } else {
            self.decimalPrecision = 6
        }

        self.enableSIPrefixes = userDefaults.object(forKey: Keys.enableSIPrefixes) as? Bool ?? true
        self.enableParallelOp = userDefaults.object(forKey: Keys.enableParallelOp) as? Bool ?? true
        self.allowDoubleSlashParallel = userDefaults.object(forKey: Keys.allowDoubleSlashParallel) as? Bool ?? false
        self.autoNumericFallback = userDefaults.object(forKey: Keys.autoNumericFallback) as? Bool ?? true

        if userDefaults.object(forKey: Keys.evalTimeoutSeconds) != nil {
            self.evalTimeoutSeconds = min(max(userDefaults.double(forKey: Keys.evalTimeoutSeconds), 0.5), 60.0)
        } else {
            self.evalTimeoutSeconds = 3.0
        }

        if userDefaults.object(forKey: Keys.idleSleepMinutes) != nil {
            self.idleSleepMinutes = min(max(userDefaults.integer(forKey: Keys.idleSleepMinutes), 1), 120)
        } else {
            self.idleSleepMinutes = 5
        }

        if let raw = userDefaults.string(forKey: Keys.theme), let val = AppTheme(rawValue: raw) {
            self.theme = val
        } else {
            self.theme = .system
        }

        if userDefaults.object(forKey: Keys.glassIntensity) != nil {
            self.glassIntensity = min(max(userDefaults.double(forKey: Keys.glassIntensity), 0.0), 1.0)
        } else {
            self.glassIntensity = 0.85
        }

        if userDefaults.object(forKey: Keys.mathFontSize) != nil {
            self.mathFontSize = min(max(userDefaults.double(forKey: Keys.mathFontSize), 10.0), 32.0)
        } else {
            self.mathFontSize = 16.0
        }

        self.automaticallyCheckForUpdates = userDefaults.object(forKey: Keys.automaticallyCheckForUpdates) as? Bool ?? true
        self.updateFeedURL = userDefaults.string(forKey: Keys.updateFeedURL) ?? Self.defaultUpdateFeedURL
        self.completedOnboardingVersion = max(0, userDefaults.integer(forKey: Keys.completedOnboardingVersion))
    }

    public var parserOptions: ParserOptions {
        ParserOptions(
            enableSIPrefixes: enableSIPrefixes,
            enableParallelOp: enableParallelOp,
            allowDoubleSlashParallel: allowDoubleSlashParallel,
            angleMode: angleMode,
            imagUnit: imagUnit,
            scratchpadMode: false
        )
    }

    public func parserOptions(
        scratchpadMode: Bool,
        knownVariables: Set<String> = [],
        knownFunctions: Set<String> = []
    ) -> ParserOptions {
        ParserOptions(
            enableSIPrefixes: enableSIPrefixes,
            enableParallelOp: enableParallelOp,
            allowDoubleSlashParallel: allowDoubleSlashParallel,
            angleMode: angleMode,
            imagUnit: imagUnit,
            scratchpadMode: scratchpadMode,
            knownVariables: knownVariables,
            knownFunctions: knownFunctions
        )
    }

    public func resetToDefaults() {
        globalHotkeyKeyCode = Self.defaultHotkeyKeyCode
        globalHotkeyModifiers = Self.defaultHotkeyModifiers
        launchAtLogin = false
        showDockIcon = false
        hideOnBlur = true
        angleMode = .rad
        imagUnit = .j
        numberFormat = .engineering
        workbenchAnswerLead = .decimal
        decimalPrecision = 6
        enableSIPrefixes = true
        enableParallelOp = true
        allowDoubleSlashParallel = false
        autoNumericFallback = true
        evalTimeoutSeconds = 3.0
        idleSleepMinutes = 5
        theme = .system
        glassIntensity = 0.85
        mathFontSize = 16.0
        automaticallyCheckForUpdates = true
        updateFeedURL = Self.defaultUpdateFeedURL
    }
}
