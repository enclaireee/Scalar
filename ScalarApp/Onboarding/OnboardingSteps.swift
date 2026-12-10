import AppKit
import ScalarCore
import SwiftUI

// MARK: - 1 · Welcome

struct WelcomeStepView: View {
    let model: OnboardingModel

    var body: some View {
        VStack(spacing: 0) {
            OnboardingAppIcon(size: 88)
                .padding(.bottom, 24)

            Text("Scalar")
                .font(.system(size: 38, weight: .semibold))
                .tracking(-0.9)
                .foregroundStyle(.primary)
                .onboardingReveal(3)

            Text("Symbolic math and engineering,\none keystroke away.")
                .font(.system(size: 15))
                .lineSpacing(2)
                .foregroundStyle(.secondary)
                .multilineTextAlignment(.center)
                .padding(.top, 8)
                .onboardingReveal(4)

            WelcomeSpecimen()
                .padding(.top, 34)
                .onboardingReveal(6)

            Button {
                withAnimation(OnboardingView.stepAnimation) {
                    model.performPrimaryAction()
                }
            } label: {
                Text("Get Started")
                    .frame(minWidth: 128)
            }
            .buttonStyle(.borderedProminent)
            .controlSize(.large)
            .keyboardShortcut(.defaultAction)
            .padding(.top, 38)
            .onboardingReveal(7)

            Text("Runs entirely on your Mac. No account, no network.")
                .font(.system(size: 11.5))
                .foregroundStyle(.tertiary)
                .padding(.top, 14)
                .onboardingReveal(8)
        }
    }
}

/// Three typeset results: what Scalar does, shown rather than described.
private struct WelcomeSpecimen: View {
    private let samples = [
        "x = \\frac{3 \\pm \\sqrt{3}}{2}",
        "\\int_0^{\\pi} \\sin x \\, dx = 2",
        "10\\text{k} \\parallel 4.7\\text{k} \\approx 3.2\\text{k}"
    ]

    var body: some View {
        HStack(spacing: 0) {
            ForEach(Array(samples.enumerated()), id: \.offset) { index, latex in
                if index > 0 {
                    Rectangle()
                        .fill(ScalarBrand.border)
                        .frame(width: 0.5, height: 30)
                        .padding(.horizontal, 24)
                }
                MathFormulaView(latex: latex, fontSize: 15, color: Color.primary.opacity(0.62))
                    .fixedSize()
            }
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("Examples: solving a quadratic, a definite integral, and two resistors in parallel")
    }
}

// MARK: - 2 · Summon (global shortcut)

struct SummonStepView: View {
    let model: OnboardingModel

    private var keycaps: [KeycapSpec] {
        KeycapSpec.keycaps(
            keyCode: model.settings.globalHotkeyKeyCode,
            modifiers: model.settings.globalHotkeyModifiers
        )
    }

    private var isDefaultShortcut: Bool {
        model.settings.globalHotkeyKeyCode == ScalarSettings.defaultHotkeyKeyCode
            && model.settings.globalHotkeyModifiers == ScalarSettings.defaultHotkeyModifiers
    }

    var body: some View {
        OnboardingStepLayout(
            title: "Open Scalar from anywhere",
            message: "Press \(model.hotKeyProseString) now. It works on top of any app, even in full screen, and gets out of the way when you're done."
        ) {
            VStack(spacing: 0) {
                keycapStage
                    .onboardingReveal(2)

                statusLine
                    .padding(.top, 30)
                    .onboardingReveal(3)

                shortcutOptions
                    .padding(.top, 12)
                    .onboardingReveal(4)
            }
            .padding(.bottom, 16)
        }
    }

    private func isPressed(_ cap: KeycapSpec) -> Bool {
        if model.isHotKeyFlashing { return true }
        if let flag = cap.carbonModifier {
            return model.heldModifiers & flag != 0
        }
        return model.isMainKeyDown
    }

    private var keycapStage: some View {
        ZStack {
            HStack(spacing: 10) {
                ForEach(Array(keycaps.enumerated()), id: \.element.id) { index, cap in
                    if index > 0 {
                        Text("+")
                            .font(.system(size: 15, weight: .light))
                            .foregroundStyle(.tertiary)
                    }
                    OnboardingKeycap(
                        spec: cap,
                        isPressed: isPressed(cap),
                        isLit: model.hasPressedHotKey || isPressed(cap)
                    )
                }
            }
            .opacity(model.isRecordingShortcut ? 0.12 : 1)
            .animation(.easeOut(duration: 0.2), value: model.isRecordingShortcut)
            .animation(.spring(response: 0.4, dampingFraction: 0.85), value: keycaps)

            if model.isRecordingShortcut {
                VStack(spacing: 6) {
                    Text("Press the new shortcut")
                        .font(.system(size: 15, weight: .semibold))
                        .foregroundStyle(.primary)
                    Text("Use at least one of ⌘ ⌥ ⌃ ⇧. Press Esc to cancel.")
                        .font(.system(size: 12))
                        .foregroundStyle(.secondary)
                }
                .transition(.opacity)
            }
        }
        .frame(height: 84)
    }

    private var statusLine: some View {
        HStack(spacing: 8) {
            if model.hasPressedHotKey {
                Image(systemName: "checkmark.circle.fill")
                    .foregroundStyle(.green)
                    .symbolEffect(.bounce, value: model.hotKeyPressCount)
                Text("That's it. Scalar is one shortcut away.")
                    .foregroundStyle(.primary)
            } else if model.hotKeyConflict && !model.isRecordingShortcut {
                Image(systemName: "exclamationmark.triangle.fill")
                    .foregroundStyle(.orange)
                Text("\(model.hotKeyProseString) is already used by another app. Try a different shortcut.")
                    .foregroundStyle(.primary)
            } else {
                ListeningDot(color: model.isRecordingShortcut ? .red : .accentColor)
                Text(model.isRecordingShortcut ? "Listening…" : "Waiting for \(model.hotKeyProseString)")
                    .foregroundStyle(.secondary)
            }
        }
        .font(.system(size: 13))
        .frame(height: 20)
        .animation(.easeOut(duration: 0.2), value: model.hasPressedHotKey)
        .animation(.easeOut(duration: 0.2), value: model.hotKeyConflict)
        .animation(.easeOut(duration: 0.18), value: model.isRecordingShortcut)
    }

    private var shortcutOptions: some View {
        HStack(spacing: 6) {
            Button(model.isRecordingShortcut ? "Cancel" : "Use a different shortcut") {
                withAnimation(.easeOut(duration: 0.2)) {
                    model.isRecordingShortcut.toggle()
                }
            }
            .buttonStyle(OnboardingLinkButtonStyle())

            if !isDefaultShortcut && !model.isRecordingShortcut {
                Text("·")
                    .foregroundStyle(.tertiary)
                Button("Reset to ⌥ Space") {
                    model.applyRecordedShortcut(
                        keyCode: ScalarSettings.defaultHotkeyKeyCode,
                        modifiers: ScalarSettings.defaultHotkeyModifiers
                    )
                }
                .buttonStyle(OnboardingLinkButtonStyle())
            }
        }
        .font(.system(size: 12.5))
    }
}

/// Softly pulsing status dot ("listening").
private struct ListeningDot: View {
    var color: Color
    @State private var pulsing = false
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        ZStack {
            Circle()
                .fill(color.opacity(0.3))
                .frame(width: 14, height: 14)
                .scaleEffect(pulsing ? 1 : 0.4)
                .opacity(pulsing ? 0 : 1)
            Circle()
                .fill(color)
                .frame(width: 6, height: 6)
        }
        .frame(width: 14, height: 14)
        .onAppear {
            guard !reduceMotion else { return }
            withAnimation(.easeOut(duration: 1.4).repeatForever(autoreverses: false)) {
                pulsing = true
            }
        }
    }
}

// MARK: - 3 · Try it (live Quick Bar demo backed by the real CAS engine)

struct TryItStepView: View {
    let model: OnboardingModel
    @Bindable var demo: ScalarViewModel

    private struct Example: Identifiable {
        let id: String
        let title: String
        let input: String
    }

    /// What the demo card currently shows. Only updated with complete results so that
    /// half-typed expressions never flash errors while the typewriter is running.
    private struct Display: Equatable {
        var latex: String = ""
        var interpreted: String = ""
        var secondary: String? = nil
        var elapsedMs: Double? = nil
        var error: String? = nil

        var isEmpty: Bool { latex.isEmpty && error == nil }
    }

    @FocusState private var inputFocused: Bool
    @State private var display = Display()
    @State private var autoplayTask: Task<Void, Never>?
    @State private var errorTask: Task<Void, Never>?
    @State private var programmaticInput: String = ""
    @State private var activeExampleID: String?
    @State private var isAutoTyping = false

    private var examples: [Example] {
        let unit = model.settings.imagUnit.rawValue
        return [
            Example(id: "solve", title: "Solve", input: "2x^2 - 6x + 3 = 0"),
            Example(id: "parallel", title: "Parallel", input: "10k || 4.7k"),
            Example(id: "derivative", title: "Derivative", input: "d/dx ln(x^2 + 1)"),
            Example(id: "integral", title: "Integral", input: "int_0^pi sin(x) dx"),
            Example(id: "phasor", title: "Phasor", input: "3+4\(unit) to polar"),
            Example(id: "matrix", title: "Matrix", input: "[[1,2],[3,4]]^-1")
        ]
    }

    private var hasInput: Bool {
        !demo.quickInput.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
    }

    var body: some View {
        OnboardingStepLayout(
            title: "Type math the way you'd write it",
            message: "Results update as you type. No Enter key, no special syntax."
        ) {
            VStack(spacing: 18) {
                demoCard
                    .onboardingReveal(2)

                exampleChips
                    .onboardingReveal(3)
            }
        }
        .onAppear {
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.35) {
                inputFocused = true
            }
            startAutoplay()
        }
        .onDisappear {
            stopAutoplay()
            errorTask?.cancel()
        }
        .onChange(of: model.demoFocusTrigger) { _, _ in
            inputFocused = true
        }
        .onChange(of: demo.quickResult) { _, _ in
            refreshDisplay()
        }
    }

    // MARK: Demo card (mirrors the real Quick Bar, at its real width)

    private var demoCard: some View {
        VStack(spacing: 0) {
            HStack(spacing: 12) {
                ScalarMark(size: 19, weight: 1.1)
                    .foregroundStyle(hasInput ? Color.accentColor : Color.secondary)
                    .animation(.easeOut(duration: 0.16), value: hasInput)

                TextField(
                    "",
                    text: $demo.quickInput,
                    prompt: Text("Calculate, solve, or plot…").foregroundStyle(Color.primary.opacity(0.4))
                )
                .textFieldStyle(.plain)
                .font(.system(size: 20))
                .foregroundStyle(Color.primary)
                .monospacedDigit()
                .focused($inputFocused)
                .onChange(of: demo.quickInput) { _, newValue in
                    demo.onQuickInputChanged()
                    if newValue != programmaticInput {
                        // The user took over the keyboard: stop the guided tour.
                        stopAutoplay()
                        activeExampleID = nil
                    }
                    refreshDisplay()
                }

                if let ms = display.elapsedMs, display.error == nil, !display.latex.isEmpty {
                    Text(Self.formatMilliseconds(ms))
                        .font(.system(size: 11, weight: .medium, design: .monospaced))
                        .foregroundStyle(.tertiary)
                        .help("Time the math engine spent on this result")
                        .transition(.opacity)
                }
            }
            .padding(.horizontal, 20)
            .frame(height: 58)

            HairlineDivider(inset: 20)

            resultArea
                .frame(height: 122)

            actionStrip
                .padding(.horizontal, 18)
                .padding(.bottom, 14)
        }
        .frame(width: 600)
        .onboardingCard(cornerRadius: 20)
    }

    private var resultArea: some View {
        ZStack(alignment: .leading) {
            if display.isEmpty {
                Text("Results appear here as you type")
                    .font(.system(size: 13))
                    .foregroundStyle(.tertiary)
                    .transition(.opacity)
            } else if let error = display.error {
                HStack(alignment: .top, spacing: 8) {
                    Image(systemName: "exclamationmark.circle.fill")
                        .foregroundStyle(.orange)
                    Text(error)
                        .foregroundStyle(.secondary)
                        .lineLimit(2)
                }
                .font(.system(size: 13.5))
                .transition(.opacity)
            } else {
                ViewThatFits(in: .vertical) {
                    resultStack(showInterpreted: true, fontSize: 28)
                    resultStack(showInterpreted: false, fontSize: 28)
                    resultStack(showInterpreted: false, fontSize: 20)
                }
                .id(display.latex)
                .transition(.opacity)
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .leading)
        .padding(.horizontal, 22)
        .padding(.vertical, 12)
        .clipped()
        .animation(.easeOut(duration: 0.18), value: display)
    }

    private func resultStack(showInterpreted: Bool, fontSize: CGFloat) -> some View {
        VStack(alignment: .leading, spacing: 7) {
            if showInterpreted, !display.interpreted.isEmpty {
                MathFormulaView(latex: display.interpreted, fontSize: 13, color: Color.primary.opacity(0.5))
            }
            ScrollView(.horizontal, showsIndicators: false) {
                MathFormulaView(latex: display.latex, fontSize: fontSize, color: .primary)
                    .padding(.vertical, 2)
            }
            if let secondary = display.secondary {
                Text(secondary)
                    .font(.system(size: 13.5))
                    .monospacedDigit()
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
            }
        }
    }

    /// Mirrors the real Quick Bar's bottom strip: suggested actions on the left, modes on the right.
    private var actionStrip: some View {
        HStack(spacing: 6) {
            let actions = Array(demo.quickActions.prefix(3))
            if actions.isEmpty {
                Text("Suggested actions appear here")
                    .font(.system(size: 11.5))
                    .foregroundStyle(.tertiary)
                    .frame(height: 26)
            } else {
                ForEach(Array(actions.enumerated()), id: \.element.id) { index, action in
                    HStack(spacing: 5) {
                        Image(systemName: action.systemImage)
                            .font(.system(size: 10.5))
                            .foregroundStyle(.secondary)
                        Text(action.title)
                            .font(.system(size: 11.5, weight: .medium))
                            .foregroundStyle(.primary)
                        Text("⌘\(index + 1)")
                            .font(.system(size: 10, weight: .medium, design: .rounded))
                            .foregroundStyle(.tertiary)
                    }
                    .padding(.horizontal, 10)
                    .frame(height: 26)
                    .background(Capsule().fill(Color.primary.opacity(0.06)))
                    .transition(.opacity)
                }
            }

            Spacer(minLength: 8)

            HStack(spacing: 0) {
                Text(model.settings.angleMode.displayName)
                    .padding(.horizontal, 9)
                Rectangle()
                    .fill(Color.primary.opacity(0.14))
                    .frame(width: 0.5, height: 11)
                Text(model.settings.imagUnit.displayName)
                    .padding(.horizontal, 9)
            }
            .font(.system(size: 10.5, weight: .semibold, design: .monospaced))
            .foregroundStyle(.secondary)
            .frame(height: 26)
            .background(Capsule().fill(Color.primary.opacity(0.06)))
        }
        .animation(.easeOut(duration: 0.2), value: demo.quickActions.map(\.id))
    }

    // MARK: Example chips

    private var exampleChips: some View {
        VStack(spacing: 10) {
            HStack(spacing: 6) {
                ForEach(examples) { example in
                    ExampleChip(
                        title: example.title,
                        isActive: activeExampleID == example.id
                    ) {
                        play(example)
                    }
                    .help(example.input)
                }
            }
            Text("Pick an example, or click the bar and type your own.")
                .font(.system(size: 12))
                .foregroundStyle(.tertiary)
        }
    }

    // MARK: Typewriter

    private func startAutoplay() {
        stopAutoplay()
        let script = examples
        autoplayTask = Task { @MainActor in
            try? await Task.sleep(for: .milliseconds(700))
            var index = 0
            while !Task.isCancelled {
                let example = script[index % script.count]
                activeExampleID = example.id
                guard await typeOut(example.input) else { return }
                try? await Task.sleep(for: .milliseconds(2600))
                index += 1
            }
        }
    }

    private func stopAutoplay() {
        autoplayTask?.cancel()
        autoplayTask = nil
        isAutoTyping = false
    }

    private func play(_ example: Example) {
        stopAutoplay()
        activeExampleID = example.id
        inputFocused = true
        autoplayTask = Task { @MainActor in
            _ = await typeOut(example.input)
        }
    }

    /// Types `text` into the demo bar character by character. Returns `false` if cancelled.
    private func typeOut(_ text: String) async -> Bool {
        isAutoTyping = true
        defer { if !Task.isCancelled { isAutoTyping = false } }

        programmaticInput = ""
        demo.quickInput = ""
        try? await Task.sleep(for: .milliseconds(220))
        if Task.isCancelled { return false }

        for character in text {
            let next = demo.quickInput + String(character)
            programmaticInput = next
            demo.quickInput = next
            try? await Task.sleep(for: .milliseconds(Int.random(in: 34...68)))
            if Task.isCancelled { return false }
        }
        // Let the final keystroke's evaluation land before the guided tour pauses.
        try? await Task.sleep(for: .milliseconds(120))
        return !Task.isCancelled
    }

    // MARK: Result mapping

    private func refreshDisplay() {
        let trimmed = demo.quickInput.trimmingCharacters(in: .whitespacesAndNewlines)
        if trimmed.isEmpty {
            errorTask?.cancel()
            display = Display()
            return
        }

        let result = demo.quickResult
        if result.isLoading { return }

        if let error = result.errorMessage, !error.isEmpty {
            // Half-typed input while the typewriter runs: keep the last good result.
            guard !isAutoTyping else { return }
            // While the user types, only surface errors once they pause.
            errorTask?.cancel()
            let snapshot = demo.quickInput
            errorTask = Task { @MainActor in
                try? await Task.sleep(for: .milliseconds(650))
                guard !Task.isCancelled, demo.quickInput == snapshot, demo.quickResult.errorMessage != nil else { return }
                display = Display(error: Self.friendlyError(error))
            }
            return
        }

        let latex = result.latex.isEmpty ? result.exact : result.latex
        guard !latex.isEmpty else { return }
        errorTask?.cancel()
        display = Display(
            latex: latex,
            interpreted: demo.parsedQuery?.interpretedLatex ?? "",
            secondary: Self.secondaryReadout(for: result),
            elapsedMs: result.elapsedMs,
            error: nil
        )
    }

    private static func secondaryReadout(for result: EvalDisplayState) -> String? {
        if let polar = result.polarDisplay, !polar.isEmpty {
            if let db = result.dbDisplay, !db.isEmpty {
                return "\(polar)   ·   \(db)"
            }
            return polar
        }
        if let bases = result.bases {
            return "HEX \(bases.hex)   ·   BIN \(bases.bin)"
        }
        if let numeric = result.formattedNumeric, !numeric.isEmpty, numeric != result.exact {
            return "≈ \(numeric)"
        }
        return nil
    }

    private static func friendlyError(_ message: String) -> String {
        let lowered = message.lowercased()
        if lowered.contains("executable not found") || lowered.contains("engine process failed") {
            return "The math engine couldn't start in this build. Check that scalar-engine is bundled with Scalar.app."
        }
        return message
    }

    static func formatMilliseconds(_ ms: Double) -> String {
        if ms < 0.01 { return "< 0.01 ms" }
        if ms < 10 { return String(format: "%.2f ms", ms) }
        return String(format: "%.0f ms", ms)
    }
}

private struct ExampleChip: View {
    let title: String
    let isActive: Bool
    let action: () -> Void
    @State private var hovered = false

    var body: some View {
        Button(action: action) {
            Text(title)
                .font(.system(size: 12, weight: .medium))
                .foregroundStyle(isActive ? Color.accentColor : (hovered ? Color.primary : Color.secondary))
                .padding(.horizontal, 12)
                .frame(height: 28)
                .background(
                    Capsule().fill(isActive ? Color.accentColor.opacity(0.12) : Color.primary.opacity(hovered ? 0.07 : 0.04))
                )
                .overlay(
                    Capsule().strokeBorder(isActive ? Color.accentColor.opacity(0.35) : ScalarBrand.border, lineWidth: 0.5)
                )
                .contentShape(Capsule())
        }
        .buttonStyle(.plain)
        .onHover { hovered = $0 }
        .animation(.easeOut(duration: 0.15), value: isActive)
        .animation(.easeOut(duration: 0.12), value: hovered)
    }
}

// MARK: - 4 · Personalize

struct PersonalizeStepView: View {
    let model: OnboardingModel

    var body: some View {
        OnboardingStepLayout(
            title: "Choose your conventions",
            message: "This sets how complex numbers and results are written. You can fine-tune everything later in Settings."
        ) {
            VStack(spacing: 28) {
                HStack(spacing: 12) {
                    ForEach(Array(OnboardingModel.Discipline.allCases.enumerated()), id: \.element.id) { index, discipline in
                        DisciplineCard(
                            discipline: discipline,
                            isSelected: model.selectedDiscipline == discipline
                        ) {
                            withAnimation(.easeOut(duration: 0.2)) {
                                model.applyDiscipline(discipline)
                            }
                        }
                        .onboardingReveal(2 + index)
                    }
                }

                HStack(spacing: 28) {
                    HStack(spacing: 10) {
                        Text("Angles")
                            .font(.system(size: 12.5))
                            .foregroundStyle(.secondary)
                        Picker("Angles", selection: Binding(
                            get: { model.settings.angleMode },
                            set: { model.settings.angleMode = $0 }
                        )) {
                            Text("Radians").tag(AngleMode.rad)
                            Text("Degrees").tag(AngleMode.deg)
                        }
                        .pickerStyle(.segmented)
                        .labelsHidden()
                        .fixedSize()
                    }

                    HStack(spacing: 10) {
                        Text("Appearance")
                            .font(.system(size: 12.5))
                            .foregroundStyle(.secondary)
                        Picker("Appearance", selection: Binding(
                            get: { model.settings.theme },
                            set: { model.applyTheme($0) }
                        )) {
                            ForEach([AppTheme.system, .light, .dark]) { theme in
                                Text(theme.displayName).tag(theme)
                            }
                        }
                        .pickerStyle(.segmented)
                        .labelsHidden()
                        .fixedSize()
                    }
                }
                .onboardingReveal(5)
            }
        }
    }
}

private struct DisciplineCard: View {
    let discipline: OnboardingModel.Discipline
    let isSelected: Bool
    let action: () -> Void
    @State private var hovered = false

    var body: some View {
        Button(action: action) {
            VStack(alignment: .leading, spacing: 0) {
                VStack(alignment: .leading, spacing: 6) {
                    ForEach(discipline.previewLines, id: \.self) { latex in
                        MathFormulaView(latex: latex, fontSize: 15, color: .primary)
                            .fixedSize()
                    }
                }
                .padding(.horizontal, 12)
                .frame(maxWidth: .infinity, minHeight: 66, alignment: .leading)
                .background(
                    RoundedRectangle(cornerRadius: 8, style: .continuous)
                        .fill(ScalarBrand.well)
                )

                HStack(alignment: .center, spacing: 6) {
                    Text(discipline.title)
                        .font(.system(size: 13.5, weight: .semibold))
                        .foregroundStyle(.primary)
                    Spacer(minLength: 4)
                    Image(systemName: isSelected ? "checkmark.circle.fill" : "circle")
                        .font(.system(size: 14))
                        .foregroundStyle(isSelected ? Color.accentColor : Color.primary.opacity(0.22))
                }
                .padding(.top, 12)

                Text(discipline.summary)
                    .font(.system(size: 11.5))
                    .foregroundStyle(.secondary)
                    .padding(.top, 3)
            }
            .padding(12)
            .frame(width: 206, alignment: .topLeading)
            .onboardingCard(cornerRadius: 14, isSelected: isSelected)
            .overlay(
                RoundedRectangle(cornerRadius: 14, style: .continuous)
                    .strokeBorder(Color.primary.opacity(hovered && !isSelected ? 0.14 : 0), lineWidth: 1)
            )
            .contentShape(RoundedRectangle(cornerRadius: 14, style: .continuous))
        }
        .buttonStyle(.plain)
        .onHover { hovered = $0 }
        .animation(.easeOut(duration: 0.12), value: hovered)
        .animation(.easeOut(duration: 0.2), value: isSelected)
        .accessibilityAddTraits(isSelected ? .isSelected : [])
    }
}

// MARK: - 5 · Workbench

struct WorkbenchStepView: View {
    let model: OnboardingModel

    var body: some View {
        OnboardingStepLayout(
            title: "When one line isn't enough",
            message: "The Workbench is a scratchpad for longer problems, with variables, plots and history that stay live."
        ) {
            HStack(alignment: .center, spacing: 32) {
                VStack(alignment: .leading, spacing: 16) {
                    FeatureRow(
                        symbolName: "list.bullet.rectangle.portrait",
                        title: "Live scratchpad",
                        detail: "Change R and every line that uses it updates."
                    )
                    .onboardingReveal(2)
                    FeatureRow(
                        symbolName: "waveform.path.ecg",
                        title: "Bode, pole-zero and 2D plots",
                        detail: "With cutoff markers and stability margins."
                    )
                    .onboardingReveal(3)
                    FeatureRow(
                        symbolName: "clock.arrow.circlepath",
                        title: "Searchable history",
                        detail: "Pin, filter and reuse any past result."
                    )
                    .onboardingReveal(4)

                    HStack(spacing: 4) {
                        MiniKeycap(text: "⌘")
                        MiniKeycap(text: "↩")
                        Text("opens it from the Quick Bar")
                            .font(.system(size: 12))
                            .foregroundStyle(.secondary)
                            .padding(.leading, 4)
                    }
                    .padding(.top, 2)
                    .onboardingReveal(5)
                }
                .frame(width: 252, alignment: .leading)

                WorkbenchMockCard()
                    .onboardingReveal(3)
            }
            .padding(.bottom, 8)
        }
    }
}

private struct FeatureRow: View {
    let symbolName: String
    let title: String
    let detail: String

    var body: some View {
        HStack(alignment: .top, spacing: 12) {
            Image(systemName: symbolName)
                .font(.system(size: 12.5, weight: .medium))
                .foregroundStyle(Color.accentColor)
                .frame(width: 28, height: 28)
                .background(
                    RoundedRectangle(cornerRadius: 7, style: .continuous)
                        .fill(Color.accentColor.opacity(0.10))
                )

            VStack(alignment: .leading, spacing: 2) {
                Text(title)
                    .font(.system(size: 13.5, weight: .semibold))
                    .foregroundStyle(.primary)
                Text(detail)
                    .font(.system(size: 12))
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
    }
}

/// Miniature of the Workbench, styled like the real window: an RC filter scratchpad and a
/// Bode plot that draws itself in.
private struct WorkbenchMockCard: View {
    private struct Line: Identifiable {
        let id: Int
        let input: String
        let resultLatex: String?
        let isComment: Bool
        let isHighlighted: Bool
    }

    private let lines: [Line] = [
        Line(id: 1, input: "# RC low-pass filter", resultLatex: nil, isComment: true, isHighlighted: false),
        Line(id: 2, input: "R = 4.7k", resultLatex: "4.7\\,\\text{k}", isComment: false, isHighlighted: false),
        Line(id: 3, input: "C = 100n", resultLatex: "100\\,\\text{n}", isComment: false, isHighlighted: false),
        Line(id: 4, input: "fc = 1/(2*pi*R*C)", resultLatex: "\\approx 338.6\\,\\text{Hz}", isComment: false, isHighlighted: true)
    ]

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack(spacing: 6) {
                Text("RC Filter")
                    .font(.system(size: 11, weight: .semibold))
                    .foregroundStyle(.primary)
                    .padding(.horizontal, 10)
                    .frame(height: 22)
                    .background(Capsule().fill(Color.accentColor.opacity(0.16)))
                Text("Bode Lab")
                    .font(.system(size: 11, weight: .medium))
                    .foregroundStyle(.tertiary)
                    .padding(.horizontal, 8)
                Image(systemName: "plus")
                    .font(.system(size: 10, weight: .semibold))
                    .foregroundStyle(.tertiary)
                Spacer(minLength: 0)
                Image(systemName: "sidebar.right")
                    .font(.system(size: 11))
                    .foregroundStyle(.tertiary)
            }
            .padding(.horizontal, 12)
            .frame(height: 38)

            HairlineDivider()

            VStack(spacing: 2) {
                ForEach(lines) { line in
                    lineRow(line)
                        .onboardingReveal(4 + line.id)
                }
            }
            .padding(.horizontal, 8)
            .padding(.vertical, 8)

            BodeSketch()
                .frame(height: 92)
                .padding(.horizontal, 12)
                .padding(.bottom, 12)
        }
        .frame(width: 368)
        .onboardingCard(cornerRadius: 14)
    }

    private func lineRow(_ line: Line) -> some View {
        HStack(spacing: 10) {
            Text("\(line.id)")
                .font(.system(size: 10.5, design: .monospaced))
                .foregroundStyle(line.isHighlighted ? Color.accentColor : Color.primary.opacity(0.35))
                .frame(width: 12, alignment: .trailing)

            if line.isComment {
                Text(line.input)
                    .font(.system(size: 12, design: .monospaced).italic())
                    .foregroundStyle(.secondary)
            } else {
                Text(line.input)
                    .font(.system(size: 12, weight: .medium, design: .monospaced))
                    .foregroundStyle(.primary)
            }

            Spacer(minLength: 6)

            if let latex = line.resultLatex {
                MathFormulaView(latex: latex, fontSize: 13, color: Color.primary.opacity(line.isHighlighted ? 0.95 : 0.6))
                    .fixedSize()
            }
        }
        .padding(.horizontal, 8)
        .frame(height: 26)
        .background(
            RoundedRectangle(cornerRadius: 7, style: .continuous)
                .fill(line.isHighlighted ? Color.accentColor.opacity(0.10) : Color.clear)
        )
    }
}

/// First-order low-pass magnitude response (10 Hz – 100 kHz) that draws itself in,
/// then marks the −3 dB cutoff — the same plot the Workbench renders for `1/(1 + sRC)`.
private struct BodeSketch: View {
    @State private var progress: CGFloat = 0
    @State private var markerShown = false
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    private static let cutoffHz = 338.6
    private static let decades: ClosedRange<Double> = 1...5     // log10(10 Hz)...log10(100 kHz)
    private static let dbRange: ClosedRange<Double> = -52...6

    private static func point(atLogFrequency logF: Double, in size: CGSize) -> CGPoint {
        let f = pow(10, logF)
        let db = -10 * log10(1 + pow(f / cutoffHz, 2))
        let x = CGFloat((logF - decades.lowerBound) / (decades.upperBound - decades.lowerBound))
        let y = CGFloat((dbRange.upperBound - db) / (dbRange.upperBound - dbRange.lowerBound))
        return CGPoint(x: x * size.width, y: y * size.height)
    }

    private struct MagnitudeCurve: Shape {
        var closed: Bool = false

        func path(in rect: CGRect) -> Path {
            var path = Path()
            let steps = 120
            for i in 0...steps {
                let logF = BodeSketch.decades.lowerBound
                    + (BodeSketch.decades.upperBound - BodeSketch.decades.lowerBound) * Double(i) / Double(steps)
                let p = BodeSketch.point(atLogFrequency: logF, in: rect.size)
                if i == 0 { path.move(to: p) } else { path.addLine(to: p) }
            }
            if closed {
                path.addLine(to: CGPoint(x: rect.maxX, y: rect.maxY))
                path.addLine(to: CGPoint(x: rect.minX, y: rect.maxY))
                path.closeSubpath()
            }
            return path
        }
    }

    var body: some View {
        GeometryReader { proxy in
            let size = proxy.size
            let cutoff = Self.point(atLogFrequency: log10(Self.cutoffHz), in: size)

            ZStack(alignment: .topLeading) {
                // Grid: decades and 20 dB steps
                Path { path in
                    for decade in 0...4 {
                        let x = size.width * CGFloat(decade) / 4
                        path.move(to: CGPoint(x: x, y: 0))
                        path.addLine(to: CGPoint(x: x, y: size.height))
                    }
                    for db in stride(from: 0.0, through: -40.0, by: -20.0) {
                        let y = CGFloat((Self.dbRange.upperBound - db) / (Self.dbRange.upperBound - Self.dbRange.lowerBound)) * size.height
                        path.move(to: CGPoint(x: 0, y: y))
                        path.addLine(to: CGPoint(x: size.width, y: y))
                    }
                }
                .stroke(Color.primary.opacity(0.08), lineWidth: 0.5)

                MagnitudeCurve(closed: true)
                    .fill(
                        LinearGradient(
                            colors: [Color.accentColor.opacity(0.16), Color.accentColor.opacity(0)],
                            startPoint: .top,
                            endPoint: .bottom
                        )
                    )
                    .mask(
                        Rectangle()
                            .frame(width: size.width * progress)
                            .frame(maxWidth: .infinity, alignment: .leading)
                    )

                MagnitudeCurve()
                    .trim(from: 0, to: progress)
                    .stroke(Color.accentColor, style: StrokeStyle(lineWidth: 1.75, lineCap: .round, lineJoin: .round))

                // −3 dB cutoff marker
                Group {
                    Path { path in
                        path.move(to: CGPoint(x: cutoff.x, y: 0))
                        path.addLine(to: CGPoint(x: cutoff.x, y: size.height))
                    }
                    .stroke(Color.orange.opacity(0.7), style: StrokeStyle(lineWidth: 1, dash: [3, 3]))

                    Circle()
                        .fill(Color.orange)
                        .frame(width: 6, height: 6)
                        .position(cutoff)

                    Text("−3 dB · 339 Hz")
                        .font(.system(size: 10, weight: .semibold))
                        .foregroundStyle(.orange)
                        .padding(.horizontal, 7)
                        .frame(height: 18)
                        .background(Capsule().fill(ScalarBrand.surface))
                        .overlay(Capsule().strokeBorder(Color.orange.opacity(0.4), lineWidth: 0.5))
                        .position(x: cutoff.x + 52, y: cutoff.y + 24)
                }
                .opacity(markerShown ? 1 : 0)
            }
        }
        .onAppear {
            guard !reduceMotion else {
                progress = 1
                markerShown = true
                return
            }
            withAnimation(.timingCurve(0.45, 0, 0.25, 1, duration: 1.2).delay(0.6)) {
                progress = 1
            }
            withAnimation(.easeOut(duration: 0.3).delay(1.6)) {
                markerShown = true
            }
        }
        .accessibilityElement()
        .accessibilityLabel("Bode magnitude plot with a −3 dB cutoff at 339 hertz")
    }
}

// MARK: - 6 · Ready

struct ReadyStepView: View {
    let model: OnboardingModel

    private var shortcutKeys: [String] {
        KeycapSpec.keycaps(
            keyCode: model.settings.globalHotkeyKeyCode,
            modifiers: model.settings.globalHotkeyModifiers
        ).map { cap in
            if cap.carbonModifier != nil { return cap.symbol }
            return cap.word.map { $0.capitalized } ?? cap.symbol
        }
    }

    var body: some View {
        OnboardingStepLayout(
            title: "Scalar is ready",
            message: "It lives in your menu bar. Press \(model.hotKeyProseString) whenever you need it."
        ) {
            VStack(spacing: 0) {
                MenuBarMock()
                    .onboardingReveal(2)

                VStack(spacing: 0) {
                    PreferenceToggleRow(
                        symbolName: "power",
                        title: "Launch at login",
                        detail: "Ready the moment you sign in.",
                        isOn: Binding(
                            get: { model.settings.launchAtLogin },
                            set: { model.setLaunchAtLogin($0) }
                        )
                    )
                    HairlineDivider()
                        .padding(.leading, 56)
                    PreferenceToggleRow(
                        symbolName: "dock.rectangle",
                        title: "Show in Dock",
                        detail: "Off keeps Scalar in the menu bar only.",
                        isOn: Binding(
                            get: { model.settings.showDockIcon },
                            set: { model.setShowDockIcon($0) }
                        )
                    )
                }
                .frame(width: 420)
                .onboardingCard(cornerRadius: 12)
                .padding(.top, 50)
                .onboardingReveal(3)

                HStack(spacing: 22) {
                    shortcutLegend(keys: shortcutKeys, label: "Quick Bar")
                    shortcutLegend(keys: ["⌘", "↩"], label: "Workbench")
                    shortcutLegend(keys: ["⌘", ","], label: "Settings")
                }
                .padding(.top, 22)
                .onboardingReveal(4)
            }
        }
    }

    private func shortcutLegend(keys: [String], label: String) -> some View {
        HStack(spacing: 4) {
            ForEach(Array(keys.enumerated()), id: \.offset) { _, key in
                MiniKeycap(text: key)
            }
            Text(label)
                .font(.system(size: 12))
                .foregroundStyle(.secondary)
                .padding(.leading, 4)
        }
    }
}

private struct PreferenceToggleRow: View {
    let symbolName: String
    let title: String
    let detail: String
    @Binding var isOn: Bool

    var body: some View {
        HStack(spacing: 12) {
            Image(systemName: symbolName)
                .font(.system(size: 12.5, weight: .medium))
                .foregroundStyle(.secondary)
                .frame(width: 28, height: 28)
                .background(
                    RoundedRectangle(cornerRadius: 7, style: .continuous)
                        .fill(ScalarBrand.well)
                )

            VStack(alignment: .leading, spacing: 1) {
                Text(title)
                    .font(.system(size: 13, weight: .medium))
                    .foregroundStyle(.primary)
                Text(detail)
                    .font(.system(size: 11.5))
                    .foregroundStyle(.secondary)
            }

            Spacer(minLength: 8)

            Toggle("", isOn: $isOn)
                .labelsHidden()
                .toggleStyle(.switch)
                .controlSize(.small)
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 11)
    }
}

/// A plain macOS menu bar showing where Scalar's ƒ sits once the tour is over.
private struct MenuBarMock: View {
    var body: some View {
        let shape = RoundedRectangle(cornerRadius: 8, style: .continuous)

        HStack(spacing: 14) {
            Image(systemName: "applelogo")
                .font(.system(size: 13))
            Text("Finder")
                .font(.system(size: 12.5, weight: .semibold))
            ForEach(["File", "Edit", "View", "Go"], id: \.self) { item in
                Text(item)
                    .font(.system(size: 12.5))
                    .foregroundStyle(.secondary)
            }

            Spacer(minLength: 0)

            scalarItem

            Image(systemName: "wifi")
                .font(.system(size: 12.5))
            Image(systemName: "battery.75")
                .font(.system(size: 13))
            Text("Thu 9:41")
                .font(.system(size: 12.5, weight: .medium))
                .monospacedDigit()
        }
        .foregroundStyle(.primary)
        .padding(.horizontal, 14)
        .frame(width: 520, height: 28)
        // No clipping here: the callout hangs below the bar.
        .background(shape.fill(ScalarBrand.surface))
        .overlay(shape.strokeBorder(ScalarBrand.border, lineWidth: 0.5))
        .shadow(color: .black.opacity(0.06), radius: 10, y: 4)
        .accessibilityElement()
        .accessibilityLabel("Scalar's ƒ icon sits in the macOS menu bar")
    }

    private var scalarItem: some View {
        ScalarMark(size: 14.5, weight: 1.15)
            .foregroundStyle(Color.white)
            .frame(width: 30, height: 21)
            .background(
                RoundedRectangle(cornerRadius: 5, style: .continuous)
                    .fill(Color.accentColor)
            )
            .overlay(alignment: .bottom) {
                Text("Scalar lives here")
                    .font(.system(size: 11, weight: .medium))
                    .foregroundStyle(.primary)
                    .padding(.horizontal, 9)
                    .frame(height: 22)
                    .background(Capsule().fill(ScalarBrand.surface))
                    .overlay(Capsule().strokeBorder(ScalarBrand.border, lineWidth: 0.5))
                    .shadow(color: .black.opacity(0.10), radius: 6, y: 3)
                    .fixedSize()
                    .offset(y: 32)
            }
    }
}
