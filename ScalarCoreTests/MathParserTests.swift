import Foundation
import Testing
@testable import ScalarCore

@Suite("MathParser — Implicit Mult, Bare Functions & Messy Human Math")
struct MathParserTests {
    let parser = MathParser()

    // MARK: - Implicit Multiplication

    @Test("Implicit multiplication: 2x, 3(x+1), (x+1)(x-1)")
    func testBasicImplicitMultiplication() {
        #expect(parser.parse("2x").canonicalExpr == "2*x")
        #expect(parser.parse("3(x+1)").canonicalExpr == "3*(x + 1)")
        #expect(parser.parse("(x+1)(x-1)").canonicalExpr == "(x + 1)*(x - 1)")
        #expect(parser.parse("2x^2 + 3x - 5").canonicalExpr == "2*x^2 + 3*x - 5")
    }

    @Test("Implicit multiplication: 2pi f, jwC, 1/(jwC), x sin(x)")
    func testEEAndTrigImplicitMultiplication() {
        #expect(parser.parse("2pi f").canonicalExpr == "2*pi*f")
        #expect(parser.parse("jwC").canonicalExpr == "j*w*C")
        #expect(parser.parse("1/(jwC)").canonicalExpr == "1/(j*w*C)")
        #expect(parser.parse("x sin(x)").canonicalExpr == "x*sin(x)")
        #expect(parser.parse("1/(2pi R C)").canonicalExpr == "1/(2*pi*R*C)")
        #expect(parser.parse("2xy").canonicalExpr == "2*x*y")
    }

    // MARK: - Bare Function Args & Trig Powers

    @Test("Bare function args: sin x, cos 2x, ln x^2, sqrt 2, e^-2t")
    func testBareFunctionArgsAndExponents() {
        #expect(parser.parse("sin x").canonicalExpr == "sin(x)")
        #expect(parser.parse("cos 2x").canonicalExpr == "cos(2*x)")
        #expect(parser.parse("ln x^2").canonicalExpr == "ln(x^2)")
        #expect(parser.parse("sqrt 2").canonicalExpr == "sqrt(2)")
        #expect(parser.parse("e^-2t").canonicalExpr == "e^(-2*t)")
        #expect(parser.parse("sin 2x + cos x").canonicalExpr == "sin(2*x) + cos(x)")
    }

    @Test("Trig powers and inverse trig: sin^2(x), sin^-1(x), cos^-1(x), tan^2 x")
    func testTrigPowersAndInverse() {
        #expect(parser.parse("sin^2(x)").canonicalExpr == "sin(x)^2")
        #expect(parser.parse("sin^2(x)").interpretedLatex == "\\sin^{2}(x)")
        #expect(parser.parse("sin^-1(x)").canonicalExpr == "asin(x)")
        #expect(parser.parse("cos^-1(0.5)").canonicalExpr == "acos(0.5)")
        #expect(parser.parse("tan^-1(1)").canonicalExpr == "atan(1)")
        #expect(parser.parse("sin^2 x + cos^2 x").canonicalExpr == "sin(x)^2 + cos(x)^2")
    }

    // MARK: - Mid-typing Resilience

    @Test("Auto-balancing unclosed parens, brackets, and braces")
    func testAutoBalance() {
        let q1 = parser.parse("sin(2x + 1")
        #expect(q1.wasAutoBalanced == true)
        #expect(q1.canonicalExpr == "sin(2*x + 1)")

        let q2 = parser.parse("((1 + 2) * (3 + 4")
        #expect(q2.wasAutoBalanced == true)
        #expect(q2.canonicalExpr == "(1 + 2)*(3 + 4)")

        let q3 = parser.parse("[[1, 2], [3, 4")
        #expect(q3.wasAutoBalanced == true)
        #expect(q3.canonicalExpr == "[[1, 2], [3, 4]]")
    }

    // MARK: - Unicode & LaTeX Paste Normalization

    @Test("Unicode operators and symbols")
    func testUnicodeNormalization() {
        #expect(parser.parse("3 × 4 ÷ 2 − 1").canonicalExpr == "3*4/2 - 1")
        #expect(parser.parse("x² + y³").canonicalExpr == "x^2 + y^3")
        #expect(parser.parse("2·π").canonicalExpr == "2*pi")
        #expect(parser.parse("√2").canonicalExpr == "sqrt(2)")
        #expect(parser.parse("sin⁻¹(x)").canonicalExpr == "asin(x)")
        #expect(parser.parse("5∠30°").interpretedLatex.contains("\\angle"))
    }

    @Test("LaTeX paste normalization")
    func testLatexPasteNormalization() {
        #expect(parser.parse(#"\frac{a+1}{b-2}"#).canonicalExpr == "(a + 1)/(b - 2)")
        #expect(parser.parse(#"\sqrt{x^2 + 1}"#).canonicalExpr == "sqrt(x^2 + 1)")
        #expect(parser.parse(#"\left(x + 1\right) \cdot \left(x - 1\right)"#).canonicalExpr == "(x + 1)*(x - 1)")

        let intQuery = parser.parse(#"\int_0^\pi \sin(x)\,dx"#)
        #expect(intQuery.intent == .integrate)
        #expect(intQuery.canonicalExpr == "integrate(sin(x), x, 0, pi)")

        let matQuery = parser.parse(#"\begin{bmatrix} 1 & 2 \\ 3 & 4 \end{bmatrix}"#)
        #expect(matQuery.canonicalExpr == "[[1, 2], [3, 4]]")
    }

    // MARK: - EE Shorthands (SI Prefixes, Parallel, Complex, Polar, dB)

    @Test("SI prefixes attached to numbers while standalone k, m, n stay variables")
    func testSIPrefixes() {
        #expect(parser.parse("4.7k").canonicalExpr == "4700")
        #expect(parser.parse("4.7k").interpretedLatex == "4.7\\,\\text{k}")
        #expect(parser.parse("100n").canonicalExpr == "1e-07")
        #expect(parser.parse("22p").canonicalExpr == "2.2e-11")
        #expect(parser.parse("10u").canonicalExpr == "1e-05")
        #expect(parser.parse("2.4G").canonicalExpr == "2400000000")
        #expect(parser.parse("50m").canonicalExpr == "0.05")

        // Standalone k, m, n stay variables
        let varsQuery = parser.parse("k + m + n")
        #expect(varsQuery.canonicalExpr == "k + m + n")
        #expect(varsQuery.detectedVariables == ["k", "m", "n"])

        // When SI prefixes are disabled
        let noSI = ParserOptions(enableSIPrefixes: false)
        #expect(parser.parse("4k", options: noSI).canonicalExpr == "4*k")
    }

    @Test("Parallel operator || and optional //")
    func testParallelOperator() {
        let q1 = parser.parse("10k || 10k")
        #expect(q1.canonicalExpr == "(10000 || 10000)")
        #expect(q1.interpretedLatex.contains("\\parallel"))

        let withDoubleSlash = ParserOptions(allowDoubleSlashParallel: true)
        let q2 = parser.parse("10k // 10k", options: withDoubleSlash)
        #expect(q2.canonicalExpr == "(10000 || 10000)")
    }

    @Test("Complex, polar, dB, and EE unit expressions")
    func testComplexPolarDBAndUnits() {
        #expect(parser.parse("3+4j").canonicalExpr == "3 + 4*j")

        let polar1 = parser.parse("5@30deg")
        #expect(polar1.canonicalExpr == "(5*(cos((30*pi/180)) + j*sin((30*pi/180))))")
        #expect(polar1.interpretedLatex == "5 \\angle 30^{\\circ}")

        let polar2 = parser.parse("5∠30°")
        #expect(polar2.canonicalExpr == "(5*(cos((30*pi/180)) + j*sin((30*pi/180))))")

        #expect(parser.parse("db(10)").canonicalExpr == "db(10)")
        #expect(parser.parse("db10(100)").canonicalExpr == "db10(100)")

        // EE units inline
        #expect(parser.parse("12 V / 4.7 kOhm").canonicalExpr == "12/4700")
    }

    // MARK: - Natural Commands (Equations, Calculus, EE/Algebra, Conversions)

    @Test("Bare equations auto-route to solve, scratchpad mode routes to assignment")
    func testEquationsAndAssignments() {
        let eq1 = parser.parse("2x^2 + 3x = 5")
        #expect(eq1.intent == .solve)
        #expect(eq1.canonicalExpr == "solve(2*x^2 + 3*x = 5, x)")
        #expect(eq1.isAssignment == nil)

        let sys = parser.parse("x+y=5, x-y=1")
        #expect(sys.intent == .solve)
        #expect(sys.canonicalExpr == "solve([x + y = 5, x - y = 1], [x, y])")

        let scratchOpts = ParserOptions(scratchpadMode: true)
        let assign1 = parser.parse("R = 4.7k", options: scratchOpts)
        #expect(assign1.intent == .assignment)
        #expect(assign1.isAssignment?.name == "R")
        #expect(assign1.isAssignment?.rhs == "4700")

        let fnAssign = parser.parse("f(x) = x^2 + 2x", options: scratchOpts)
        #expect(fnAssign.intent == .assignment)
        #expect(fnAssign.functionAssignment?.name == "f")
        #expect(fnAssign.functionAssignment?.params == ["x"])
        #expect(fnAssign.functionAssignment?.rhs == "x^2 + 2*x")
    }

    @Test("Calculus commands: d/dx, d2/dx2, diff, int, lim, sum")
    func testCalculusCommands() {
        let d1 = parser.parse("d/dx x^3 + 2x")
        #expect(d1.intent == .differentiate)
        #expect(d1.canonicalExpr == "diff(x^3 + 2*x, x)")

        let d2 = parser.parse("d2/dx2 sin(x)")
        #expect(d2.intent == .differentiate)
        #expect(d2.canonicalExpr == "diff(sin(x), x, 2)")

        let d3 = parser.parse("diff cos(2x)")
        #expect(d3.intent == .differentiate)
        #expect(d3.canonicalExpr == "diff(cos(2*x), x)")

        let i1 = parser.parse("int x^2 dx")
        #expect(i1.intent == .integrate)
        #expect(i1.canonicalExpr == "integrate(x^2, x)")

        let i2 = parser.parse("int_0^pi sin(x) dx")
        #expect(i2.intent == .integrate)
        #expect(i2.canonicalExpr == "integrate(sin(x), x, 0, pi)")

        let i3 = parser.parse("int from 0 to inf e^-x dx")
        #expect(i3.intent == .integrate)
        #expect(i3.canonicalExpr == "integrate(e^(-x), x, 0, inf)")

        let lim = parser.parse("lim x->0 sin(x)/x")
        #expect(lim.intent == .limit)
        #expect(lim.canonicalExpr == "limit(sin(x)/x, x, 0)")

        let sumQ = parser.parse("sum i=1 to 10 i^2")
        #expect(sumQ.intent == .sum)
        #expect(sumQ.canonicalExpr == "sum(i^2, i, 1, 10)")
    }

    @Test("EE / Algebra / Matrix commands")
    func testEEAlgebraMatrixCommands() {
        #expect(parser.parse("laplace e^-2t").canonicalExpr == "laplace(e^(-2*t), t, s)")
        #expect(parser.parse("L{sin(2t)}").canonicalExpr == "laplace(sin(2*t), t, s)")
        #expect(parser.parse("ilaplace 1/(s+1)").canonicalExpr == "ilaplace(1/(s + 1), s, t)")
        #expect(parser.parse("L^-1{1/(s+1)}").canonicalExpr == "ilaplace(1/(s + 1), s, t)")

        #expect(parser.parse("factor x^2 - 1").canonicalExpr == "factor(x^2 - 1)")
        #expect(parser.parse("expand (x+1)^3").canonicalExpr == "expand((x + 1)^3)")
        #expect(parser.parse("simplify (x^2-1)/(x-1)").canonicalExpr == "simplify((x^2 - 1)/(x - 1))")
        #expect(parser.parse("partfrac 1/(s*(s+1))").canonicalExpr == "partfrac(1/(s*(s + 1)))")

        #expect(parser.parse("det [[1,2],[3,4]]").canonicalExpr == "det([[1, 2], [3, 4]])")
        #expect(parser.parse("rref [[1,2,3],[4,5,6]]").canonicalExpr == "rref([[1, 2, 3], [4, 5, 6]])")
        #expect(parser.parse("eigen [[1,2],[2,1]]").canonicalExpr == "eigen([[1, 2], [2, 1]])")
        #expect(parser.parse("inv [[1,2],[3,4]]").canonicalExpr == "inv([[1, 2], [3, 4]])")
    }

    @Test("Conversions: units, polar, hex, rad/s to Hz, db")
    func testConversions() {
        let speed = parser.parse("50 km/h to m/s")
        #expect(speed.intent == .convert)
        #expect(speed.conversionTarget == "m/s")
        #expect(speed.canonicalExpr.hasPrefix("(50)*"))

        let polar = parser.parse("3+4j to polar")
        #expect(polar.intent == .convert)
        #expect(polar.conversionTarget == "polar")
        #expect(polar.canonicalExpr == "3 + 4*j")

        let hex = parser.parse("255 to hex")
        #expect(hex.intent == .convert)
        #expect(hex.conversionTarget == "hex")
        #expect(hex.canonicalExpr == "255")

        let freq = parser.parse("100 rad/s to Hz")
        #expect(freq.intent == .convert)
        #expect(freq.canonicalExpr == "(100)/(2*pi)")

        let db = parser.parse("2 to db")
        #expect(db.intent == .convert)
        #expect(db.canonicalExpr == "db(2)")
    }

    @Test("Context-aware suggested actions for x-expressions and s-domain transfer functions")
    func testSuggestedActions() {
        let tf = parser.parse("1/(s + 1000)")
        #expect(tf.suggestedActions.contains(where: { $0.kind == .bode }))
        #expect(tf.suggestedActions.contains(where: { $0.kind == .poleZero }))
        #expect(tf.suggestedActions.contains(where: { $0.kind == .inverseLaplace }))

        let poly = parser.parse("x^2 - 4")
        #expect(poly.suggestedActions.contains(where: { $0.kind == .factor }))
        #expect(poly.suggestedActions.contains(where: { $0.kind == .plot2d }))
        #expect(poly.suggestedActions.contains(where: { $0.kind == .differentiate }))
    }

    @Test("Parser performance stays well under 0.2 ms per parse")
    func testParserPerformance() {
        let inputs = [
            "1/(2pi * 4.7k * 100n)",
            "sin^2(2x) + cos^2(2x) - 1",
            "int_0^pi e^-2t sin(t) dt",
            #"\frac{1}{s^2 + 2s + 100}"#,
            "10k || 4.7k + 5@30deg"
        ]
        // Warmup
        for s in inputs { _ = parser.parse(s) }

        let iterations = 500
        let start = ContinuousClock.now
        for _ in 0..<iterations {
            for s in inputs {
                _ = parser.parse(s)
            }
        }
        let elapsed = start.duration(to: .now)
        let totalMs = Double(elapsed.components.seconds) * 1000.0
            + Double(elapsed.components.attoseconds) / 1e15
        let avgMs = totalMs / Double(iterations * inputs.count)
        #expect(avgMs < 0.2, "Average parse time \(avgMs) ms exceeded 0.2 ms budget")
    }
}
