import Foundation
import Testing
@testable import ScalarCore

@Suite("Workbench errors, notes and syntax hints")
struct WorkbenchSyntaxTests {

    // MARK: - Error Explainer

    @Test("An extra closing bracket is found exactly")
    func testExtraClosingBracket() {
        let input = "fc = 1/(2*pi*R*C))"
        let explained = ScalarErrorExplainer.explain("Unexpected token ')' in expression", input: input)
        #expect(explained.message == "There's an extra “)”.")
        #expect(explained.position == 17)
        #expect(explained.hint != nil)
    }

    @Test("An unclosed bracket points at its opener")
    func testUnclosedBracket() {
        let explained = ScalarErrorExplainer.explain("Expected ')'", input: "sin(x + 1")
        #expect(explained.message == "This “(” is never closed.")
        #expect(explained.position == 3)
    }

    @Test("Mismatched brackets are named")
    func testMismatchedBracket() {
        let explained = ScalarErrorExplainer.explain("Unexpected token ']'", input: "(1 + 2]")
        #expect(explained.message == "“]” doesn't match the “(” it closes.")
        #expect(explained.position == 6)
    }

    @Test("Unexpected characters and early endings read as sentences")
    func testUnexpectedCharacterAndEnding() {
        let char = ScalarErrorExplainer.explain("Unexpected character: '$'", input: "4 $ 5")
        #expect(char.message == "Scalar can't read “$” here.")
        #expect(char.position == 2)

        let ending = ScalarErrorExplainer.explain("Unexpected token '' in expression", input: "2 *")
        #expect(ending.message == "The expression ends too early.")
        #expect(ending.position == 2)
    }

    @Test("Engine errors become plain sentences with hints")
    func testEngineErrors() {
        #expect(ScalarErrorExplainer.explain("Division by zero", input: "1/0").message == "This divides by zero.")
        #expect(ScalarErrorExplainer.explain("Matrix is singular (not invertible)", input: "inv(A)").message == "This matrix has no inverse.")

        let arity = ScalarErrorExplainer.explain("Function 'f' expects 1 argument(s), got 2", input: "f(1, 2)")
        #expect(arity.message == "“f” takes 1 argument, but got 2.")
        #expect(arity.position == 0)

        let unknown = ScalarErrorExplainer.explain("something odd happened", input: "x")
        #expect(unknown.message == "Something odd happened.")
        #expect(unknown.hint == nil)
    }

    @Test("Balanced input has no bracket problem")
    func testBalancedBrackets() {
        #expect(ScalarErrorExplainer.bracketProblem(in: "[[1, 2], [3, (4)]]") == nil)
        #expect(ScalarErrorExplainer.bracketProblem(in: "L{e^(-t)}") == nil)
    }

    // MARK: - Line Notes

    @Test("A note after # is split off; a heading stays whole")
    func testLineNotes() {
        let parts = ScratchpadLineParts.split("fc = 1/(2*pi*R*C)  # Hz")
        #expect(parts.expression == "fc = 1/(2*pi*R*C)  ")
        #expect(parts.note == "Hz")

        let heading = ScratchpadLineParts.split("# RC Filter")
        #expect(heading.expression == "# RC Filter")
        #expect(heading.note == nil)

        #expect(ScratchpadLineParts.split("R = 4.7k").note == nil)
        #expect(ScratchpadLineParts.split("R = 4.7k #").note == nil)
        #expect(ScratchpadLineParts.split("R = 4.7k #").expression == "R = 4.7k ")
    }

    // MARK: - Syntax Guide

    @Test("Commands are recognised at the start of a line")
    func testSyntaxGuideMatching() {
        #expect(ScalarSyntaxGuide.entry(forInput: "partfrac(1/(s*(s+1)))")?.keyword == "partfrac")
        #expect(ScalarSyntaxGuide.entry(forInput: "integrate(x^2, x)")?.keyword == "integrate")
        #expect(ScalarSyntaxGuide.entry(forInput: "int_0^pi sin(x) dx")?.keyword == "int")
        #expect(ScalarSyntaxGuide.entry(forInput: "lim x->0 sin(x)/x")?.keyword == "lim")
        #expect(ScalarSyntaxGuide.entry(forInput: "d/dx x^3")?.keyword == "d/dx")
        #expect(ScalarSyntaxGuide.entry(forInput: "partf")?.keyword == "partfrac")

        #expect(ScalarSyntaxGuide.entry(forInput: "interest = 5") == nil)
        #expect(ScalarSyntaxGuide.entry(forInput: "trace = 5") == nil)
        #expect(ScalarSyntaxGuide.entry(forInput: "R = 4.7k") == nil)
        #expect(ScalarSyntaxGuide.entry(forInput: "in") == nil)
    }

    @Test("Tab completes a command's name while it's being typed")
    func testSyntaxGuideCompletion() {
        #expect(ScalarSyntaxGuide.completion(forInput: "partf") == "partfrac(")
        #expect(ScalarSyntaxGuide.completion(forInput: "lap") == "laplace ")
        #expect(ScalarSyntaxGuide.completion(forInput: "factor(x)") == nil)
        #expect(ScalarSyntaxGuide.completion(forInput: "R = 4") == nil)
    }

    // MARK: - Settings

    @Test("Workbench answers lead with the decimal by default and persist")
    @MainActor
    func testAnswerLeadSetting() {
        let suiteName = "com.scalar.tests.\(UUID().uuidString)"
        let defaults = UserDefaults(suiteName: suiteName)!
        defer { defaults.removePersistentDomain(forName: suiteName) }

        let settings = ScalarSettings(userDefaults: defaults)
        #expect(settings.workbenchAnswerLead == .decimal)
        settings.workbenchAnswerLead = .exact
        #expect(ScalarSettings(userDefaults: defaults).workbenchAnswerLead == .exact)
        settings.resetToDefaults()
        #expect(settings.workbenchAnswerLead == .decimal)
    }
}
