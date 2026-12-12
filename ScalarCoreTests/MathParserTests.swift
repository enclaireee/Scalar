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

    @Test("Logarithms: ln, log, log10, log2, subscripted log_b(x), bare args, case-insensitivity, and log equations")
    func testLogarithmsAndSubscriptedBases() {
        #expect(parser.parse("ln(10)").canonicalExpr == "ln(10)")
        #expect(parser.parse("ln x").canonicalExpr == "ln(x)")
        #expect(parser.parse("LN(10)").canonicalExpr == "ln(10)")
        #expect(parser.parse("LOG(100)").canonicalExpr == "log(100)")
        #expect(parser.parse("log 100").canonicalExpr == "log(100)")
        #expect(parser.parse("log10(100)").canonicalExpr == "log10(100)")
        #expect(parser.parse("log2(8)").canonicalExpr == "log2(8)")
        #expect(parser.parse("log(8, 2)").canonicalExpr == "log(8, 2)")
        #expect(parser.parse("log(8, 2)").interpretedLatex == #"\log_{2}\left(8\right)"#)

        let log2Sub = parser.parse("log_2(8)")
        #expect(log2Sub.canonicalExpr == "log2(8)")
        #expect(log2Sub.interpretedLatex == #"\log_{2}\left(8\right)"#)

        #expect(parser.parse("log_2 8").canonicalExpr == "log2(8)")
        #expect(parser.parse("log_10(100)").canonicalExpr == "log10(100)")
        #expect(parser.parse("log_10 100").canonicalExpr == "log10(100)")

        let log3Sub = parser.parse("log_3(27)")
        #expect(log3Sub.canonicalExpr == "log(27, 3)")
        #expect(log3Sub.interpretedLatex == #"\log_{3}\left(27\right)"#)

        let logBSub = parser.parse("log_b(x)")
        #expect(logBSub.canonicalExpr == "log(x, b)")
        #expect(logBSub.interpretedLatex == #"\log_{b}\left(x\right)"#)
        #expect(parser.parse("log_b x").canonicalExpr == "log(x, b)")

        // LaTeX subscripted log paste
        #expect(parser.parse(#"\log_{2}(8)"#).canonicalExpr == "log2(8)")
        #expect(parser.parse(#"\log_{3}(27)"#).canonicalExpr == "log(27, 3)")

        // Scratchpad mode MUST solve log/ln equations rather than treating them as function definitions
        let spOpts = ParserOptions(scratchpadMode: true)
        let logEq = parser.parse("log(x) = 3", options: spOpts)
        #expect(logEq.intent == .solve)
        #expect(logEq.canonicalExpr == "solve(log(x) = 3, x)")

        let lnEq = parser.parse("ln(x) = 2", options: spOpts)
        #expect(lnEq.intent == .solve)
        #expect(lnEq.canonicalExpr == "solve(ln(x) = 2, x)")

        let log2Eq = parser.parse("log_2(x) = 5", options: spOpts)
        #expect(log2Eq.intent == .solve)
        #expect(log2Eq.canonicalExpr == "solve(log2(x) = 5, x)")
    }

    @Test("Bare function+number without space or parens: ln30, ln3.5, log100, log10(100), log2(8), sin30, cos45, sqrt16")
    func testBareFunctionNumberNoSpace() {
        #expect(parser.parse("ln30").canonicalExpr == "ln(30)")
        #expect(parser.parse("ln3.5").canonicalExpr == "ln(3.5)")
        #expect(parser.parse("log100").canonicalExpr == "log(100)")
        #expect(parser.parse("log10(100)").canonicalExpr == "log10(100)")
        #expect(parser.parse("log10 100").canonicalExpr == "log10(100)")
        #expect(parser.parse("log10 + 1").canonicalExpr == "log(10) + 1")
        #expect(parser.parse("log2(8)").canonicalExpr == "log2(8)")
        #expect(parser.parse("log2 8").canonicalExpr == "log2(8)")
        #expect(parser.parse("log2").canonicalExpr == "log(2)")
        #expect(parser.parse("log2.5").canonicalExpr == "log(2.5)")
        #expect(parser.parse("sin30").canonicalExpr == "sin(30)")
        #expect(parser.parse("sin30°").canonicalExpr == "sin((30*pi/180))")
        #expect(parser.parse("cos45").canonicalExpr == "cos(45)")
        #expect(parser.parse("sqrt16").canonicalExpr == "sqrt(16)")
        #expect(parser.parse("exp2").canonicalExpr == "exp(2)")
        #expect(parser.parse("abs5").canonicalExpr == "abs(5)")
        #expect(parser.parse("2ln30").canonicalExpr == "2*ln(30)")

        // Rational 1-var expressions in x and w include Bode & Pole-Zero quick actions
        let ratX = parser.parse("(x + 5)/(x^2 + 75x + 7)")
        #expect(ratX.suggestedActions.contains(where: { $0.kind == .bode }))
        #expect(ratX.suggestedActions.contains(where: { $0.kind == .poleZero }))

        let tfW = parser.parse("1/(1 + j*w*0.001)")
        #expect(tfW.suggestedActions.contains(where: { $0.kind == .bode }))
        #expect(tfW.suggestedActions.contains(where: { $0.kind == .poleZero }))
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

    @Test("Unit conversion case sensitivity, inches-to-cm, F-to-K, modulo, 64-bit hex, and nesting regressions")
    func testHardeningRegressions() {
        // Case-sensitive MW vs mW, MPa vs mPa, MHz vs mHz
        let mwToKw = parser.parse("10 MW to kW")
        #expect(mwToKw.intent == .convert)
        #expect(mwToKw.canonicalExpr == "(10)*1000")

        let milliToKw = parser.parse("10 mW to kW")
        #expect(milliToKw.intent == .convert)
        #expect(milliToKw.canonicalExpr == "(10)*1e-06")

        let mwToDbm = parser.parse("1 MW to dBm")
        #expect(mwToDbm.intent == .convert)
        #expect(mwToDbm.canonicalExpr == "10*log10(1) + 90")

        let mPaToPa = parser.parse("1 mPa to Pa")
        #expect(mPaToPa.intent == .convert)
        #expect(mPaToPa.canonicalExpr == "(1)*0.001")

        let mHzToHz = parser.parse("1 mHz to Hz")
        #expect(mHzToHz.intent == .convert)
        #expect(mHzToHz.canonicalExpr == "(1)*0.001")

        // "10 in to cm" must split on " to ", not " in "
        let inToCm = parser.parse("10 in to cm")
        #expect(inToCm.intent == .convert)
        #expect(inToCm.conversionTarget == "cm")
        #expect(inToCm.canonicalExpr == "(10)*2.54")

        // F <-> K temperature conversion
        let fToK = parser.parse("32 F to K")
        #expect(fToK.intent == .convert)
        #expect(fToK.canonicalExpr == "((32) - 32)*5/9 + 273.15")

        // Modulo operator % preserved instead of dropped
        #expect(parser.parse("10 % 3").canonicalExpr == "10 % 3")

        // 64-bit unsigned hex literal does not trap
        #expect(parser.parse("0xFFFFFFFFFFFFFFFF").canonicalExpr == "0xFFFFFFFFFFFFFFFF")

        // Left-nested powers keep parentheses
        #expect(parser.parse("(a^b)^c").canonicalExpr == "(a^b)^c")

        // Function-call commands inside larger expressions aren't swallowed
        #expect(parser.parse("factor(x^2 - 1) + 1").canonicalExpr == "factor(x^2 - 1) + 1")

        // Nested braces in Laplace L{e^{-2t}}
        #expect(parser.parse("L{e^{-2t}}").canonicalExpr == "laplace(e^(-2*t), t, s)")

        // Spaced micro prefix "10 µF"
        let microCap = parser.parse("10 µF")
        #expect(microCap.canonicalExpr == "1e-05")

        // Known variable shadows attached SI prefix, and y(y+1) is implicit multiplication
        let optsWithK = ParserOptions(knownVariables: ["k", "R1"])
        #expect(parser.parse("2k", options: optsWithK).canonicalExpr == "2*k")
        #expect(parser.parse("R1(R2 + R3)", options: optsWithK).canonicalExpr == "R1*(R2 + R3)")
        #expect(parser.parse("y(y + 1)").canonicalExpr == "y*(y + 1)")
    }
}
