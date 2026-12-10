import AppKit
import ScalarCore
import SwiftUI

// MARK: - 1 · Welcome

struct WelcomeStepView: View {
    let model: OnboardingModel

    var body: some View {
        ZStack {
            FloatingGlyphField()
                .padding(-40)

            VStack(spacing: 0) {
                AnimatedScalarMark(size: 116)
                    .padding(.bottom, 34)

                OnboardingTitle(text: "Welcome to Scalar", size: 40)
                    .onboardingReveal(5)

                OnboardingSubtitle(text: "Instant, local symbolic math and engineering —\none keystroke away from whatever you're doing.")
                    .padding(.top, 12)
                    .onboardingReveal(6)

                HStack(spacing: 8) {
                    OnboardingBadge(symbolName: "bolt.fill", title: "Solves in under 1 ms")
                    OnboardingBadge(symbolName: "lock.shield.fill", title: "100% offline")
                    OnboardingBadge(symbolName: "cpu", title: "Native on Apple silicon")
                }
                .padding(.top, 22)
                .onboardingReveal(7)

                Button("Get Started") {
                    withAnimation(OnboardingView.stepAnimation) {
                        model.performPrimaryAction()
                    }
                }
                .buttonStyle(OnboardingPrimaryButtonStyle(large: true))
                .keyboardShortcut(.defaultAction)
                .padding(.top, 36)
                .onboardingReveal(8)
            }
        }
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
        VStack(spacing: 0) {
            OnboardingEyebrow(text: model.step.eyebrow)
                .onboardingReveal(0)

            OnboardingTitle(text: "Summon Scalar from anywhere")
                .padding(.top, 10)
                .onboardingReveal(1)

            OnboardingSubtitle(text: "Try the shortcut now. It works over any app — even full-screen — and gets out of the way the moment you're done.")
                .padding(.top, 10)
                .onboardingReveal(2)

            keycapStage
                .padding(.top, 42)
                .onboardingReveal(3)

            statusPill
                .padding(.top, 34)
                .onboardingReveal(4)

            shortcutOptions
                .padding(.top, 16)
                .onboardingReveal(5)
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
            Ellipse()
                .fill(OnboardingPalette.electric.opacity(model.hasPressedHotKey ? 0.50 : 0.16))
                .frame(width: 460, height: 80)
                .blur(radius: 44)
                .offset(y: 46)
                .animation(.easeOut(duration: 0.5), value: model.hasPressedHotKey)

            HStack(spacing: 12) {
                ForEach(Array(keycaps.enumerated()), id: \.element.id) { index, cap in
                    if index > 0 {
                        Text("+")
                            .font(.system(size: 18, weight: .light))
                            .foregroundStyle(OnboardingPalette.inkTertiary)
                    }
                    OnboardingKeycap(
                        spec: cap,
                        isPressed: isPressed(cap),
                        isLit: model.hasPressedHotKey || isPressed(cap)
                    )
                }
            }
            .padding(.horizontal, 22)
            .padding(.vertical, 18)
            .background(
                PulseRing(trigger: model.hotKeyPressCount, color: OnboardingPalette.periwinkle, cornerRadius: 28)
            )
            .opacity(model.isRecordingShortcut ? 0.28 : 1)
            .blur(radius: model.isRecordingShortcut ? 3 : 0)
            .animation(.easeOut(duration: 0.2), value: model.isRecordingShortcut)
            .animation(.spring(response: 0.4, dampingFraction: 0.8), value: keycaps)

            if model.isRecordingShortcut {
                VStack(spacing: 8) {
                    Image(systemName: "keyboard")
                        .font(.system(size: 22, weight: .light))
                        .symbolEffect(.pulse, options: .repeating)
                    Text("Press your new shortcut")
                        .font(.system(size: 15, weight: .semibold))
                    Text("Include ⌘, ⌥, ⌃ or ⇧ · Esc to cancel")
                        .font(.system(size: 12))
                        .foregroundStyle(OnboardingPalette.inkSecondary)
                }
                .foregroundStyle(OnboardingPalette.ink)
                .transition(.opacity.combined(with: .scale(scale: 0.96)))
            }
        }
        .frame(height: 120)
    }

    private var statusPill: some View {
        HStack(spacing: 9) {
            if model.hasPressedHotKey {
                Image(systemName: "checkmark.circle.fill")
                    .font(.system(size: 14, weight: .semibold))
                    .foregroundStyle(OnboardingPalette.success)
                    .symbolEffect(.bounce, value: model.hotKeyPressCount)
                Text("Perfect — Scalar is always one keystroke away.")
                    .foregroundStyle(OnboardingPalette.ink.opacity(0.92))
            } else if model.hotKeyConflict && !model.isRecordingShortcut {
                Image(systemName: "exclamationmark.triangle.fill")
                    .font(.system(size: 13, weight: .semibold))
                    .foregroundStyle(OnboardingPalette.amber)
                Text("\(model.hotKeyDisplayString) is taken by another app — record a different shortcut.")
                    .foregroundStyle(OnboardingPalette.ink.opacity(0.88))
            } else {
                ListeningDot(color: model.isRecordingShortcut ? .red : OnboardingPalette.periwinkle)
                Text(model.isRecordingShortcut ? "Listening for a new shortcut…" : "Waiting for \(model.hotKeyDisplayString)…")
                    .foregroundStyle(OnboardingPalette.inkSecondary)
            }
        }
        .font(.system(size: 13.5, weight: .medium))
        .padding(.horizontal, 18)
        .frame(height: 36)
        .background(Capsule().fill(statusTint.opacity(statusTint == .white ? 0.05 : 0.12)))
        .overlay(Capsule().strokeBorder(statusTint.opacity(statusTint == .white ? 0.10 : 0.35), lineWidth: 0.75))
        .animation(.spring(response: 0.4, dampingFraction: 0.8), value: model.hasPressedHotKey)
        .animation(.easeOut(duration: 0.2), value: model.hotKeyConflict)
        .animation(.easeOut(duration: 0.18), value: model.isRecordingShortcut)
    }

    private var statusTint: Color {
        if model.hasPressedHotKey { return OnboardingPalette.success }
        if model.hotKeyConflict && !model.isRecordingShortcut { return OnboardingPalette.amber }
        return .white
    }

    private var shortcutOptions: some View {
        HStack(spacing: 6) {
            Text("Prefer something else?")
                .foregroundStyle(OnboardingPalette.inkTertiary)

            Button(model.isRecordingShortcut ? "Cancel" : "Record a new shortcut") {
                withAnimation(.easeOut(duration: 0.2)) {
                    model.isRecordingShortcut.toggle()
                }
            }
            .buttonStyle(.plain)
            .foregroundStyle(OnboardingPalette.periwinkle)

            if !isDefaultShortcut && !model.isRecordingShortcut {
                Text("·").foregroundStyle(OnboardingPalette.inkTertiary)
                Button("Reset to ⌥ Space") {
                    model.applyRecordedShortcut(
                        keyCode: ScalarSettings.defaultHotkeyKeyCode,
                        modifiers: ScalarSettings.defaultHotkeyModifiers
                    )
                }
                .buttonStyle(.plain)
                .foregroundStyle(OnboardingPalette.periwinkle)
            }
        }
        .font(.system(size: 12.5, weight: .medium))
    }
}

/// Softly pulsing status dot ("listening").
private struct ListeningDot: View {
    var color: Color
    @State private var pulsing = false

    var body: some View {
        ZStack {
            Circle()
                .fill(color.opacity(0.35))
                .frame(width: 16, height: 16)
                .scaleEffect(pulsing ? 1 : 0.4)
                .opacity(pulsing ? 0 : 1)
            Circle()
                .fill(color)
                .frame(width: 7, height: 7)
        }
        .frame(width: 16, height: 16)
        .onAppear {
            withAnimation(.easeOut(duration: 1.3).repeatForever(autoreverses: false)) {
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
        let symbolName: String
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
            Example(id: "solve", title: "Solve", symbolName: "equal.square", input: "2x^2 - 6x + 3 = 0"),
            Example(id: "parallel", title: "Parallel", symbolName: "pause", input: "10k || 4.7k"),
            Example(id: "derivative", title: "Derivative", symbolName: "function", input: "d/dx ln(x^2 + 1)"),
            Example(id: "integral", title: "Integral", symbolName: "sum", input: "int_0^pi sin(x) dx"),
            Example(id: "phasor", title: "Phasor", symbolName: "angle", input: "3+4\(unit) to polar"),
            Example(id: "matrix", title: "Matrix", symbolName: "square.grid.2x2", input: "[[1,2],[3,4]]^-1")
        ]
    }

    var body: some View {
        VStack(spacing: 0) {
            OnboardingEyebrow(text: model.step.eyebrow)
                .onboardingReveal(0)

            OnboardingTitle(text: "Write math like a human")
                .padding(.top, 10)
                .onboardingReveal(1)

            OnboardingSubtitle(text: "Type it the way you'd write it on paper. Scalar solves, simplifies and converts as you type — no Enter key needed.")
                .padding(.top, 10)
                .onboardingReveal(2)

            demoCard
                .padding(.top, 26)
                .onboardingReveal(3)

            exampleChips
                .padding(.top, 18)
                .onboardingReveal(4)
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

    // MARK: Demo card

    private var demoCard: some View {
        VStack(spacing: 0) {
            HStack(spacing: 12) {
                Image(systemName: "function")
                    .font(.system(size: 18, weight: .medium))
                    .foregroundStyle(OnboardingPalette.accentGradient)
                    .frame(width: 24)

                TextField(
                    "",
                    text: $demo.quickInput,
                    prompt: Text("Calculate, solve, or plot…").foregroundStyle(Color.white.opacity(0.32))
                )
                .textFieldStyle(.plain)
                .font(.system(size: 20))
                .foregroundStyle(OnboardingPalette.ink)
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
                    speedBadge(ms)
                        .transition(.opacity.combined(with: .scale(scale: 0.9)))
                }
            }
            .padding(.horizontal, 20)
            .frame(height: 58)

            Rectangle()
                .fill(OnboardingPalette.hairline)
                .frame(height: 0.5)
                .padding(.horizontal, 20)

            resultArea
                .frame(height: 124)

            actionStrip
                .padding(.horizontal, 18)
                .padding(.bottom, 14)
        }
        .frame(width: 584)
        .onboardingGlassCard(cornerRadius: 22, highlighted: inputFocused)
        .animation(.easeOut(duration: 0.2), value: inputFocused)
    }

    private var resultArea: some View {
        ZStack(alignment: .leading) {
            if display.isEmpty {
                HStack(spacing: 8) {
                    Image(systemName: "sparkles")
                        .symbolEffect(.pulse, options: .repeating)
                    Text("Results appear instantly as you type")
                }
                .font(.system(size: 13.5, weight: .medium))
                .foregroundStyle(OnboardingPalette.inkTertiary)
                .transition(.opacity)
            } else if let error = display.error {
                HStack(alignment: .top, spacing: 8) {
                    Image(systemName: "exclamationmark.circle.fill")
                        .foregroundStyle(OnboardingPalette.amber)
                    Text(error)
                        .foregroundStyle(OnboardingPalette.inkSecondary)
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
                .transition(.asymmetric(
                    insertion: .opacity.combined(with: .offset(y: 6)),
                    removal: .opacity
                ))
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .leading)
        .padding(.horizontal, 22)
        .padding(.vertical, 12)
        .clipped()
        .animation(.snappy(duration: 0.22), value: display)
    }

    private func resultStack(showInterpreted: Bool, fontSize: CGFloat) -> some View {
        VStack(alignment: .leading, spacing: 7) {
            if showInterpreted, !display.interpreted.isEmpty {
                MathFormulaView(latex: display.interpreted, fontSize: 13, color: Color.white.opacity(0.48))
            }
            ScrollView(.horizontal, showsIndicators: false) {
                MathFormulaView(latex: display.latex, fontSize: fontSize, color: .white)
                    .padding(.vertical, 2)
            }
            if let secondary = display.secondary {
                Text(secondary)
                    .font(.system(size: 13.5))
                    .monospacedDigit()
                    .foregroundStyle(Color.white.opacity(0.62))
                    .lineLimit(1)
            }
        }
    }

    private func speedBadge(_ ms: Double) -> some View {
        HStack(spacing: 4) {
            Image(systemName: "bolt.fill")
                .font(.system(size: 9.5, weight: .bold))
            Text(Self.formatMilliseconds(ms))
                .font(.system(size: 11, weight: .semibold))
                .monospacedDigit()
                .contentTransition(.numericText())
        }
        .foregroundStyle(OnboardingPalette.success)
        .padding(.horizontal, 9)
        .frame(height: 22)
        .background(Capsule().fill(OnboardingPalette.success.opacity(0.12)))
        .overlay(Capsule().strokeBorder(OnboardingPalette.success.opacity(0.28), lineWidth: 0.5))
        .help("Time the native CAS engine spent on this result")
    }

    /// Mirrors the real Quick Bar's bottom strip: context-aware actions on the left, modes on the right.
    private var actionStrip: some View {
        HStack(spacing: 7) {
            let actions = Array(demo.quickActions.prefix(3))
            if actions.isEmpty {
                Text("Context-aware actions appear here")
                    .font(.system(size: 11.5))
                    .foregroundStyle(OnboardingPalette.inkTertiary)
                    .frame(height: 26)
            } else {
                ForEach(Array(actions.enumerated()), id: \.element.id) { index, action in
                    HStack(spacing: 5) {
                        Image(systemName: action.systemImage)
                            .font(.system(size: 10.5))
                            .foregroundStyle(OnboardingPalette.inkSecondary)
                        Text(action.title)
                            .font(.system(size: 11.5, weight: .medium))
                            .foregroundStyle(OnboardingPalette.ink.opacity(0.88))
                        Text("⌘\(index + 1)")
                            .font(.system(size: 10, weight: .medium, design: .rounded))
                            .foregroundStyle(OnboardingPalette.inkTertiary)
                    }
                    .padding(.horizontal, 11)
                    .frame(height: 26)
                    .background(Capsule().fill(Color.white.opacity(0.07)))
                    .overlay(Capsule().strokeBorder(Color.white.opacity(0.10), lineWidth: 0.5))
                    .transition(.opacity.combined(with: .scale(scale: 0.92)))
                }
            }

            Spacer(minLength: 8)

            HStack(spacing: 0) {
                Text(model.settings.angleMode.displayName)
                    .padding(.horizontal, 9)
                Rectangle().fill(Color.white.opacity(0.14)).frame(width: 0.5, height: 11)
                Text(model.settings.imagUnit.displayName)
                    .padding(.horizontal, 9)
            }
            .font(.system(size: 10.5, weight: .semibold, design: .monospaced))
            .foregroundStyle(OnboardingPalette.ink.opacity(0.78))
            .frame(height: 26)
            .background(Capsule().fill(Color.white.opacity(0.07)))
        }
        .animation(.spring(response: 0.35, dampingFraction: 0.85), value: demo.quickActions.map(\.id))
    }

    // MARK: Example chips

    private var exampleChips: some View {
        VStack(spacing: 10) {
            HStack(spacing: 8) {
                ForEach(examples) { example in
                    ExampleChip(
                        title: example.title,
                        symbolName: example.symbolName,
                        isActive: activeExampleID == example.id
                    ) {
                        play(example)
                    }
                    .help(example.input)
                }
            }
            Text("Tap an example — or click the bar and type your own.")
                .font(.system(size: 12))
                .foregroundStyle(OnboardingPalette.inkTertiary)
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
    let symbolName: String
    let isActive: Bool
    let action: () -> Void
    @State private var hovered = false

    var body: some View {
        Button(action: action) {
            HStack(spacing: 6) {
                Image(systemName: symbolName)
                    .font(.system(size: 10.5, weight: .semibold))
                Text(title)
                    .font(.system(size: 12, weight: .medium))
            }
            .foregroundStyle(isActive ? Color.white : OnboardingPalette.ink.opacity(hovered ? 0.9 : 0.68))
            .padding(.horizontal, 12)
            .frame(height: 28)
            .background(
                Capsule().fill(isActive ? AnyShapeStyle(OnboardingPalette.accentGradientSoft) : AnyShapeStyle(Color.white.opacity(hovered ? 0.10 : 0.05)))
            )
            .overlay(
                Capsule().strokeBorder(isActive ? OnboardingPalette.periwinkle.opacity(0.8) : Color.white.opacity(0.10), lineWidth: 0.75)
            )
            .shadow(color: OnboardingPalette.electric.opacity(isActive ? 0.45 : 0), radius: 10)
            .contentShape(Capsule())
        }
        .buttonStyle(.plain)
        .onHover { hovered = $0 }
        .animation(.easeOut(duration: 0.18), value: isActive)
        .animation(.easeOut(duration: 0.12), value: hovered)
    }
}

// MARK: - 4 · Personalize

struct PersonalizeStepView: View {
    let model: OnboardingModel

    var body: some View {
        VStack(spacing: 0) {
            OnboardingEyebrow(text: model.step.eyebrow)
                .onboardingReveal(0)

            OnboardingTitle(text: "Make it yours")
                .padding(.top, 10)
                .onboardingReveal(1)

            OnboardingSubtitle(text: "Pick the conventions you think in. Everything can be fine-tuned later in Settings.")
                .padding(.top, 10)
                .onboardingReveal(2)

            HStack(spacing: 14) {
                ForEach(Array(OnboardingModel.Discipline.allCases.enumerated()), id: \.element.id) { index, discipline in
                    DisciplineCard(
                        discipline: discipline,
                        isSelected: model.selectedDiscipline == discipline
                    ) {
                        withAnimation(.spring(response: 0.35, dampingFraction: 0.8)) {
                            model.applyDiscipline(discipline)
                        }
                    }
                    .onboardingReveal(3 + index)
                }
            }
            .padding(.top, 30)

            HStack(spacing: 30) {
                OnboardingSegmentedControl(
                    title: "Angles",
                    options: [(AngleMode.rad, "RAD"), (AngleMode.deg, "DEG")],
                    selection: model.settings.angleMode
                ) { model.settings.angleMode = $0 }

                OnboardingSegmentedControl(
                    title: "Appearance",
                    options: AppTheme.allCases.map { ($0, $0.displayName) },
                    selection: model.settings.theme
                ) { model.applyTheme($0) }
            }
            .padding(.top, 28)
            .onboardingReveal(6)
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
                HStack(alignment: .top) {
                    Image(systemName: discipline.symbolName)
                        .font(.system(size: 15, weight: .semibold))
                        .foregroundStyle(.white)
                        .frame(width: 34, height: 34)
                        .background(
                            RoundedRectangle(cornerRadius: 9, style: .continuous)
                                .fill(isSelected ? AnyShapeStyle(OnboardingPalette.accentGradient) : AnyShapeStyle(Color.white.opacity(0.09)))
                        )
                        .shadow(color: OnboardingPalette.electric.opacity(isSelected ? 0.6 : 0), radius: 10)

                    Spacer(minLength: 0)

                    ZStack {
                        Circle()
                            .strokeBorder(Color.white.opacity(isSelected ? 0 : 0.22), lineWidth: 1)
                        if isSelected {
                            Image(systemName: "checkmark.circle.fill")
                                .font(.system(size: 18))
                                .foregroundStyle(.white, OnboardingPalette.electric)
                                .transition(.scale.combined(with: .opacity))
                        }
                    }
                    .frame(width: 18, height: 18)
                }

                MathFormulaView(latex: discipline.previewLatex, fontSize: 17, color: .white.opacity(0.92))
                    .frame(maxWidth: .infinity, minHeight: 46, alignment: .leading)
                    .padding(.horizontal, 12)
                    .background(
                        RoundedRectangle(cornerRadius: 9, style: .continuous)
                            .fill(Color.black.opacity(0.22))
                    )
                    .padding(.top, 16)

                Text(discipline.title)
                    .font(.system(size: 14, weight: .semibold))
                    .foregroundStyle(OnboardingPalette.ink)
                    .padding(.top, 14)

                Text(discipline.summary)
                    .font(.system(size: 11.5))
                    .foregroundStyle(OnboardingPalette.inkSecondary)
                    .padding(.top, 3)
            }
            .padding(16)
            .frame(width: 214, alignment: .topLeading)
            .onboardingGlassCard(cornerRadius: 18, highlighted: isSelected || hovered)
            .overlay(
                RoundedRectangle(cornerRadius: 18, style: .continuous)
                    .strokeBorder(OnboardingPalette.accentGradient, lineWidth: 1.5)
                    .opacity(isSelected ? 1 : 0)
            )
            .shadow(color: OnboardingPalette.electric.opacity(isSelected ? 0.35 : 0), radius: 22)
            .scaleEffect(hovered && !isSelected ? 1.02 : 1)
            .contentShape(RoundedRectangle(cornerRadius: 18, style: .continuous))
        }
        .buttonStyle(.plain)
        .onHover { hovered = $0 }
        .animation(.spring(response: 0.3, dampingFraction: 0.75), value: hovered)
        .animation(.spring(response: 0.35, dampingFraction: 0.8), value: isSelected)
        .accessibilityAddTraits(isSelected ? .isSelected : [])
    }
}

/// Pill segmented control with a sliding white thumb.
private struct OnboardingSegmentedControl<Value: Hashable>: View {
    let title: String
    let options: [(Value, String)]
    let selection: Value
    let onSelect: (Value) -> Void
    @Namespace private var thumbNamespace

    var body: some View {
        HStack(spacing: 10) {
            Text(title)
                .font(.system(size: 12.5, weight: .medium))
                .foregroundStyle(OnboardingPalette.inkSecondary)

            HStack(spacing: 2) {
                ForEach(Array(options.enumerated()), id: \.offset) { _, option in
                    let isSelected = option.0 == selection
                    Button {
                        withAnimation(.spring(response: 0.32, dampingFraction: 0.8)) {
                            onSelect(option.0)
                        }
                    } label: {
                        Text(option.1)
                            .font(.system(size: 12, weight: .semibold))
                            .foregroundStyle(isSelected ? Color(red: 0.06, green: 0.07, blue: 0.16) : OnboardingPalette.ink.opacity(0.7))
                            .padding(.horizontal, 13)
                            .frame(height: 26)
                            .background {
                                if isSelected {
                                    Capsule()
                                        .fill(Color.white)
                                        .shadow(color: .black.opacity(0.25), radius: 3, y: 1)
                                        .matchedGeometryEffect(id: "thumb", in: thumbNamespace)
                                }
                            }
                            .contentShape(Capsule())
                    }
                    .buttonStyle(.plain)
                }
            }
            .padding(3)
            .background(Capsule().fill(Color.white.opacity(0.06)))
            .overlay(Capsule().strokeBorder(Color.white.opacity(0.10), lineWidth: 0.75))
        }
    }
}

// MARK: - 5 · Workbench

struct WorkbenchStepView: View {
    let model: OnboardingModel

    var body: some View {
        VStack(spacing: 0) {
            OnboardingEyebrow(text: model.step.eyebrow)
                .onboardingReveal(0)

            OnboardingTitle(text: "When one line isn't enough")
                .padding(.top, 10)
                .onboardingReveal(1)

            OnboardingSubtitle(text: "Expand the Quick Bar into the Workbench — a live engineering scratchpad with plots, an inspector and history.")
                .padding(.top, 10)
                .onboardingReveal(2)

            HStack(alignment: .center, spacing: 34) {
                VStack(alignment: .leading, spacing: 18) {
                    FeatureRow(
                        symbolName: "list.bullet.rectangle.portrait",
                        title: "Live scratchpad",
                        detail: "Variables cascade — change R and every dependent line updates."
                    )
                    .onboardingReveal(3)
                    FeatureRow(
                        symbolName: "waveform.path.ecg",
                        title: "Bode, pole-zero & 2D plots",
                        detail: "Cutoff markers and stability margins at 120 fps."
                    )
                    .onboardingReveal(4)
                    FeatureRow(
                        symbolName: "clock.arrow.circlepath",
                        title: "Searchable history",
                        detail: "Pin, filter and reuse any past result."
                    )
                    .onboardingReveal(5)

                    HStack(spacing: 5) {
                        MiniKeycap(text: "⌘")
                        MiniKeycap(text: "↩")
                        Text("expands from the Quick Bar")
                            .font(.system(size: 12))
                            .foregroundStyle(OnboardingPalette.inkTertiary)
                            .padding(.leading, 4)
                    }
                    .padding(.top, 2)
                    .onboardingReveal(6)
                }
                .frame(width: 262, alignment: .leading)

                WorkbenchMockCard()
                    .onboardingReveal(4)
            }
            .padding(.top, 30)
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
                .font(.system(size: 13.5, weight: .semibold))
                .foregroundStyle(OnboardingPalette.periwinkle)
                .frame(width: 32, height: 32)
                .background(
                    RoundedRectangle(cornerRadius: 9, style: .continuous)
                        .fill(Color.white.opacity(0.07))
                )
                .overlay(
                    RoundedRectangle(cornerRadius: 9, style: .continuous)
                        .strokeBorder(Color.white.opacity(0.10), lineWidth: 0.5)
                )

            VStack(alignment: .leading, spacing: 3) {
                Text(title)
                    .font(.system(size: 13.5, weight: .semibold))
                    .foregroundStyle(OnboardingPalette.ink)
                Text(detail)
                    .font(.system(size: 12))
                    .foregroundStyle(OnboardingPalette.inkSecondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
    }
}

/// Illustrated miniature of the Workbench: an RC filter scratchpad and a self-drawing Bode plot.
private struct WorkbenchMockCard: View {
    private struct Line: Identifiable {
        let id: Int
        let input: String
        let resultLatex: String?
        let isComment: Bool
        let isHighlighted: Bool
    }

    private let lines: [Line] = [
        Line(id: 1, input: "# RC Low-Pass Filter", resultLatex: nil, isComment: true, isHighlighted: false),
        Line(id: 2, input: "R = 4.7k", resultLatex: "4.7\\,\\text{k}", isComment: false, isHighlighted: false),
        Line(id: 3, input: "C = 100n", resultLatex: "100\\,\\text{n}", isComment: false, isHighlighted: false),
        Line(id: 4, input: "fc = 1/(2*pi*R*C)", resultLatex: "\\approx 338.6\\,\\text{Hz}", isComment: false, isHighlighted: true)
    ]

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack(spacing: 6) {
                Text("RC Filter")
                    .font(.system(size: 11, weight: .semibold))
                    .foregroundStyle(OnboardingPalette.ink)
                    .padding(.horizontal, 10)
                    .frame(height: 22)
                    .background(Capsule().fill(OnboardingPalette.electric.opacity(0.35)))
                Text("Bode Lab")
                    .font(.system(size: 11, weight: .medium))
                    .foregroundStyle(OnboardingPalette.inkTertiary)
                    .padding(.horizontal, 8)
                Image(systemName: "plus")
                    .font(.system(size: 10, weight: .semibold))
                    .foregroundStyle(OnboardingPalette.inkTertiary)
                Spacer(minLength: 0)
                Image(systemName: "sidebar.right")
                    .font(.system(size: 11))
                    .foregroundStyle(OnboardingPalette.inkTertiary)
            }
            .padding(.horizontal, 12)
            .frame(height: 38)

            Rectangle().fill(OnboardingPalette.hairline).frame(height: 0.5)

            VStack(spacing: 2) {
                ForEach(lines) { line in
                    lineRow(line)
                        .onboardingReveal(5 + line.id)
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
        .onboardingGlassCard(cornerRadius: 16)
    }

    private func lineRow(_ line: Line) -> some View {
        HStack(spacing: 10) {
            Text("\(line.id)")
                .font(.system(size: 10.5, design: .monospaced))
                .foregroundStyle(line.isHighlighted ? OnboardingPalette.periwinkle : OnboardingPalette.inkTertiary)
                .frame(width: 12, alignment: .trailing)

            if line.isComment {
                Text(line.input)
                    .font(.system(size: 12, design: .monospaced).italic())
                    .foregroundStyle(OnboardingPalette.inkSecondary)
            } else {
                Text(line.input)
                    .font(.system(size: 12, weight: .medium, design: .monospaced))
                    .foregroundStyle(OnboardingPalette.ink)
            }

            Spacer(minLength: 6)

            if let latex = line.resultLatex {
                MathFormulaView(latex: latex, fontSize: 13, color: Color.white.opacity(line.isHighlighted ? 0.95 : 0.7))
                    .fixedSize()
            }
        }
        .padding(.horizontal, 8)
        .frame(height: 26)
        .background(
            RoundedRectangle(cornerRadius: 7, style: .continuous)
                .fill(line.isHighlighted ? OnboardingPalette.electric.opacity(0.20) : Color.clear)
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
                .stroke(Color.white.opacity(0.07), lineWidth: 0.5)

                MagnitudeCurve(closed: true)
                    .fill(
                        LinearGradient(
                            colors: [OnboardingPalette.electric.opacity(0.30), OnboardingPalette.electric.opacity(0)],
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
                    .stroke(
                        LinearGradient(
                            colors: [OnboardingPalette.periwinkle, OnboardingPalette.electric],
                            startPoint: .leading,
                            endPoint: .trailing
                        ),
                        style: StrokeStyle(lineWidth: 2, lineCap: .round, lineJoin: .round)
                    )
                    .shadow(color: OnboardingPalette.electric.opacity(0.6), radius: 6)

                // −3 dB cutoff marker
                Group {
                    Path { path in
                        path.move(to: CGPoint(x: cutoff.x, y: 0))
                        path.addLine(to: CGPoint(x: cutoff.x, y: size.height))
                    }
                    .stroke(OnboardingPalette.amber.opacity(0.7), style: StrokeStyle(lineWidth: 1, dash: [3, 3]))

                    Circle()
                        .fill(OnboardingPalette.amber)
                        .frame(width: 7, height: 7)
                        .shadow(color: OnboardingPalette.amber, radius: 5)
                        .position(cutoff)

                    Text("−3 dB · 339 Hz")
                        .font(.system(size: 10, weight: .semibold))
                        .foregroundStyle(OnboardingPalette.amber)
                        .padding(.horizontal, 7)
                        .frame(height: 18)
                        .background(Capsule().fill(Color.black.opacity(0.55)))
                        .overlay(Capsule().strokeBorder(OnboardingPalette.amber.opacity(0.45), lineWidth: 0.5))
                        .position(x: cutoff.x + 52, y: cutoff.y + 24)
                }
                .opacity(markerShown ? 1 : 0)
                .scaleEffect(markerShown ? 1 : 0.9, anchor: .center)
            }
        }
        .onAppear {
            guard !reduceMotion else {
                progress = 1
                markerShown = true
                return
            }
            withAnimation(.timingCurve(0.45, 0, 0.25, 1, duration: 1.3).delay(0.75)) {
                progress = 1
            }
            withAnimation(.spring(response: 0.45, dampingFraction: 0.7).delay(1.55)) {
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
        VStack(spacing: 0) {
            MenuBarMock()
                .onboardingReveal(0)

            OnboardingEyebrow(text: model.step.eyebrow)
                .padding(.top, 52)
                .onboardingReveal(1)

            OnboardingTitle(text: "You're all set")
                .padding(.top, 10)
                .onboardingReveal(2)

            OnboardingSubtitle(text: "Scalar lives quietly in your menu bar. Press \(model.hotKeyDisplayString) whenever math gets in the way.")
                .padding(.top, 10)
                .onboardingReveal(3)

            VStack(spacing: 0) {
                PreferenceToggleRow(
                    symbolName: "power",
                    title: "Launch at login",
                    detail: "Be ready the moment you sign in.",
                    isOn: Binding(
                        get: { model.settings.launchAtLogin },
                        set: { model.setLaunchAtLogin($0) }
                    )
                )
                Rectangle().fill(OnboardingPalette.hairline).frame(height: 0.5).padding(.leading, 58)
                PreferenceToggleRow(
                    symbolName: "dock.rectangle",
                    title: "Show in Dock",
                    detail: "Off keeps Scalar menu-bar only.",
                    isOn: Binding(
                        get: { model.settings.showDockIcon },
                        set: { model.setShowDockIcon($0) }
                    )
                )
            }
            .frame(width: 440)
            .onboardingGlassCard(cornerRadius: 16)
            .padding(.top, 24)
            .onboardingReveal(4)

            HStack(spacing: 22) {
                shortcutLegend(keys: shortcutKeys, label: "Quick Bar")
                shortcutLegend(keys: ["⌘", "↩"], label: "Workbench")
                shortcutLegend(keys: ["⌘", ","], label: "Settings")
            }
            .padding(.top, 22)
            .onboardingReveal(5)
        }
    }

    private func shortcutLegend(keys: [String], label: String) -> some View {
        HStack(spacing: 4) {
            ForEach(Array(keys.enumerated()), id: \.offset) { _, key in
                MiniKeycap(text: key)
            }
            Text(label)
                .font(.system(size: 12, weight: .medium))
                .foregroundStyle(OnboardingPalette.inkSecondary)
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
                .font(.system(size: 13, weight: .semibold))
                .foregroundStyle(OnboardingPalette.periwinkle)
                .frame(width: 30, height: 30)
                .background(
                    RoundedRectangle(cornerRadius: 8, style: .continuous)
                        .fill(Color.white.opacity(0.07))
                )

            VStack(alignment: .leading, spacing: 2) {
                Text(title)
                    .font(.system(size: 13.5, weight: .semibold))
                    .foregroundStyle(OnboardingPalette.ink)
                Text(detail)
                    .font(.system(size: 11.5))
                    .foregroundStyle(OnboardingPalette.inkSecondary)
            }

            Spacer(minLength: 8)

            Toggle("", isOn: $isOn)
                .labelsHidden()
                .toggleStyle(.switch)
                .controlSize(.small)
                .tint(OnboardingPalette.electric)
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 12)
    }
}

/// Stylised macOS menu bar pointing out where Scalar lives.
private struct MenuBarMock: View {
    @State private var pulse = false
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        HStack(spacing: 15) {
            Image(systemName: "applelogo")
                .font(.system(size: 13))
            Text("Finder")
                .font(.system(size: 12.5, weight: .bold))
            ForEach(["File", "Edit", "View", "Go"], id: \.self) { item in
                Text(item)
                    .font(.system(size: 12.5))
                    .foregroundStyle(OnboardingPalette.ink.opacity(0.72))
            }

            Spacer(minLength: 0)

            scalarItem

            Image(systemName: "wifi")
                .font(.system(size: 12.5))
            Image(systemName: "battery.75")
                .font(.system(size: 13))
            Image(systemName: "magnifyingglass")
                .font(.system(size: 12))
            Text("Thu 9:41")
                .font(.system(size: 12.5, weight: .medium))
                .monospacedDigit()
        }
        .foregroundStyle(OnboardingPalette.ink.opacity(0.9))
        .padding(.horizontal, 14)
        .frame(width: 540, height: 30)
        .background(
            RoundedRectangle(cornerRadius: 10, style: .continuous)
                .fill(Color.white.opacity(0.08))
                .background(RoundedRectangle(cornerRadius: 10, style: .continuous).fill(.ultraThinMaterial).opacity(0.5))
        )
        .overlay(
            RoundedRectangle(cornerRadius: 10, style: .continuous)
                .strokeBorder(Color.white.opacity(0.12), lineWidth: 0.75)
        )
        .shadow(color: .black.opacity(0.35), radius: 18, y: 10)
        .accessibilityElement()
        .accessibilityLabel("Scalar's ƒ icon sits in the macOS menu bar")
    }

    private var scalarItem: some View {
        ZStack {
            RoundedRectangle(cornerRadius: 5, style: .continuous)
                .fill(OnboardingPalette.electric.opacity(0.55))
                .frame(width: 28, height: 22)
                .shadow(color: OnboardingPalette.electric.opacity(0.8), radius: pulse ? 12 : 4)

            RoundedRectangle(cornerRadius: 7, style: .continuous)
                .strokeBorder(OnboardingPalette.periwinkle, lineWidth: 1.5)
                .frame(width: 28, height: 22)
                .scaleEffect(pulse ? 1.45 : 1)
                .opacity(pulse ? 0 : 0.8)

            Image(systemName: "function")
                .font(.system(size: 13, weight: .semibold))
                .foregroundStyle(.white)
        }
        .overlay(alignment: .bottom) {
            VStack(spacing: 0) {
                Triangle()
                    .fill(Color.white)
                    .frame(width: 10, height: 5)
                Text("Scalar lives here")
                    .font(.system(size: 11, weight: .semibold))
                    .foregroundStyle(Color(red: 0.06, green: 0.07, blue: 0.16))
                    .padding(.horizontal, 9)
                    .frame(height: 22)
                    .background(Capsule().fill(Color.white))
                    .fixedSize()
            }
            .shadow(color: .black.opacity(0.35), radius: 8, y: 4)
            .offset(y: 34)
        }
        .onAppear {
            guard !reduceMotion else { return }
            withAnimation(.easeOut(duration: 1.6).repeatForever(autoreverses: false).delay(0.8)) {
                pulse = true
            }
        }
    }
}

private struct Triangle: Shape {
    func path(in rect: CGRect) -> Path {
        var path = Path()
        path.move(to: CGPoint(x: rect.midX, y: rect.minY))
        path.addLine(to: CGPoint(x: rect.maxX, y: rect.maxY))
        path.addLine(to: CGPoint(x: rect.minX, y: rect.maxY))
        path.closeSubpath()
        return path
    }
}
