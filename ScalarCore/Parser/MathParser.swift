import Foundation

public struct MathParser: Sendable {
    public init() {}

    /// Parses `input`, memoized: parsing is a pure function of (input, options), and the Workbench
    /// re-parses every sheet line on each keystroke, then again while collecting the environment,
    /// resolving plot targets and recording history, almost always with unchanged input.
    public static func parse(_ input: String, options: ParserOptions = ParserOptions()) -> ParsedQuery {
        let key = ParseCache.Key(input: input, options: options)
        if let hit = ParseCache.shared.value(for: key) {
            return hit
        }
        let parsed = MathParser().parse(input, options: options)
        ParseCache.shared.store(parsed, for: key)
        return parsed
    }

    public func parse(_ rawInput: String, options: ParserOptions = ParserOptions()) -> ParsedQuery {
        let trimmed = rawInput.trimmingCharacters(in: .whitespacesAndNewlines)
        if trimmed.isEmpty {
            return ParsedQuery(originalInput: rawInput, canonicalExpr: "", interpretedLatex: "", intent: .empty)
        }
        if trimmed.hasPrefix("#") || trimmed.hasPrefix("//") && !options.allowDoubleSlashParallel {
            return ParsedQuery(originalInput: rawInput, canonicalExpr: "", interpretedLatex: "", intent: .comment)
        }

        let norm = InputNormalizer.normalize(trimmed)
        let s = norm.text

        // 1. Check scratchpad variable / function assignment: `R = 4.7k` or `f(x) = x^2 + 1`
        if options.scratchpadMode, let assignment = tryParseAssignment(s, rawInput: rawInput, options: options, wasAutoBalanced: norm.wasAutoBalanced) {
            return assignment
        }

        // 2. Check conversions: `... to ...` or `... in ...`
        if let converted = tryParseConversion(s, rawInput: rawInput, options: options, wasAutoBalanced: norm.wasAutoBalanced) {
            return converted
        }

        // 3. Check calculus commands: d/dx, d2/dx2, diff, int, lim, sum
        if let calc = tryParseCalculus(s, rawInput: rawInput, options: options, wasAutoBalanced: norm.wasAutoBalanced) {
            return calc
        }

        // 4. Check EE / Algebra / Matrix natural commands: laplace, ilaplace, L{...}, factor, expand, simplify, partfrac, det, rref, eigen, inv, solve
        if let cmd = tryParseNamedCommand(s, rawInput: rawInput, options: options, wasAutoBalanced: norm.wasAutoBalanced) {
            return cmd
        }

        // 5. General expression or bare equation(s)
        let tokens = Lexer.tokenize(s, options: options)
        var parser = RecursiveDescentParser(tokens: tokens, options: options)
        let exprs = parser.parseExpressionList()

        guard !exprs.isEmpty else {
            return ParsedQuery(originalInput: rawInput, canonicalExpr: s, interpretedLatex: s, intent: .evaluate, wasAutoBalanced: norm.wasAutoBalanced)
        }

        // Check if system of equations: `x+y=5, x-y=1`
        let allEquations = exprs.allSatisfy { isEquation($0) }
        if exprs.count > 1 && allEquations {
            var allVars: [String] = []
            var seen: Set<String> = []
            for e in exprs {
                for v in e.collectVariables(imagUnit: options.imagUnit) where !seen.contains(v) {
                    seen.insert(v)
                    allVars.append(v)
                }
            }
            let eqCanonical = "[" + exprs.map { CanonicalEmitter.emit($0, options: options) }.joined(separator: ", ") + "]"
            let varList = "[" + allVars.joined(separator: ", ") + "]"
            let canonical = "solve(\(eqCanonical), \(varList))"
            let latex = "\\text{solve}\\left(\(exprs.map { LatexEmitter.emit($0) }.joined(separator: ",\\; "))\\right)"
            return ParsedQuery(
                originalInput: rawInput,
                canonicalExpr: canonical,
                interpretedLatex: latex,
                intent: .solve,
                suggestedActions: [],
                detectedVariables: allVars,
                wasAutoBalanced: norm.wasAutoBalanced
            )
        }

        let mainExpr = exprs[0]
        let vars = mainExpr.collectVariables(imagUnit: options.imagUnit)

        // Single bare equation: `2x^2 + 3x = 5` -> `solve(2*x^2 + 3*x = 5, x)`
        if isEquation(mainExpr) {
            let eqStr = CanonicalEmitter.emit(mainExpr, options: options)
            let solveVar = pickPrimaryVariable(from: vars) ?? "x"
            let canonical = "solve(\(eqStr), \(solveVar))"
            let latex = LatexEmitter.emit(mainExpr)
            let actions = buildQuickActions(expr: mainExpr, canonical: eqStr, vars: vars, intent: .solve)
            return ParsedQuery(
                originalInput: rawInput,
                canonicalExpr: canonical,
                interpretedLatex: latex,
                intent: .solve,
                suggestedActions: actions,
                detectedVariables: vars,
                wasAutoBalanced: norm.wasAutoBalanced
            )
        }

        // Plain expression
        let canonical = CanonicalEmitter.emit(mainExpr, options: options)
        let latex = LatexEmitter.emit(mainExpr)
        let intent = inferExpressionIntent(expr: mainExpr, vars: vars)
        let actions = buildQuickActions(expr: mainExpr, canonical: canonical, vars: vars, intent: intent)

        return ParsedQuery(
            originalInput: rawInput,
            canonicalExpr: canonical,
            interpretedLatex: latex,
            intent: intent,
            suggestedActions: actions,
            detectedVariables: vars,
            wasAutoBalanced: norm.wasAutoBalanced
        )
    }

    // MARK: - Scratchpad Assignment

    private func tryParseAssignment(
        _ s: String,
        rawInput: String,
        options: ParserOptions,
        wasAutoBalanced: Bool
    ) -> ParsedQuery? {
        guard let eqIdx = findTopLevelChar("=", in: s) else { return nil }
        let lhs = String(s[..<eqIdx]).trimmingCharacters(in: .whitespaces)
        let rhsRaw = String(s[s.index(after: eqIdx)...]).trimmingCharacters(in: .whitespaces)
        guard !lhs.isEmpty, !rhsRaw.isEmpty else { return nil }

        // Reject `==` or another `=` on RHS
        if rhsRaw.hasPrefix("=") { return nil }

        // Simple variable assignment: `R = 4.7k`, `C_1 = 100n`
        if isValidIdentifier(lhs) && !Lexer.knownFunctions.contains(lhs.lowercased()) {
            let rhsExpr = parseExpr(rhsRaw, options: options)
            let rhsCanonical = CanonicalEmitter.emit(rhsExpr, options: options)
            let lhsLatex = LatexEmitter.emit(.variable(lhs))
            let rhsLatex = LatexEmitter.emit(rhsExpr)
            return ParsedQuery(
                originalInput: rawInput,
                canonicalExpr: rhsCanonical,
                interpretedLatex: "\(lhsLatex) = \(rhsLatex)",
                intent: .assignment,
                isAssignment: (name: lhs, rhs: rhsCanonical),
                functionAssignment: AssignmentInfo(name: lhs, params: nil, rhs: rhsCanonical),
                detectedVariables: rhsExpr.collectVariables(imagUnit: options.imagUnit),
                wasAutoBalanced: wasAutoBalanced
            )
        }

        // Function definition: `f(x) = x^2 + 1` or `H(s) = 1/(s+1000)`
        if let openParen = lhs.firstIndex(of: "("), lhs.hasSuffix(")") {
            let fnName = String(lhs[..<openParen]).trimmingCharacters(in: .whitespaces)
            let paramStr = String(lhs[lhs.index(after: openParen)..<lhs.index(before: lhs.endIndex)])
            let params = paramStr.split(separator: ",").map { $0.trimmingCharacters(in: .whitespaces) }
            if isValidIdentifier(fnName),
               !Lexer.knownFunctions.contains(fnName.lowercased()),
               !(fnName.lowercased().hasPrefix("log_") && fnName.count > 4),
               !params.isEmpty,
               params.allSatisfy({ isValidIdentifier($0) }) {
                let rhsExpr = parseExpr(rhsRaw, options: options)
                let rhsCanonical = CanonicalEmitter.emit(rhsExpr, options: options)
                let rhsLatex = LatexEmitter.emit(rhsExpr)
                let signature = "\(fnName)(\(params.joined(separator: ", ")))"
                return ParsedQuery(
                    originalInput: rawInput,
                    canonicalExpr: rhsCanonical,
                    interpretedLatex: "\(signature) = \(rhsLatex)",
                    intent: .assignment,
                    isAssignment: (name: signature, rhs: rhsCanonical),
                    functionAssignment: AssignmentInfo(name: fnName, params: params, rhs: rhsCanonical),
                    detectedVariables: rhsExpr.collectVariables(imagUnit: options.imagUnit),
                    wasAutoBalanced: wasAutoBalanced
                )
            }
        }

        return nil
    }

    // MARK: - Conversions (`to` / `in`)

    private func tryParseConversion(
        _ s: String,
        rawInput: String,
        options: ParserOptions,
        wasAutoBalanced: Bool
    ) -> ParsedQuery? {
        // Prefer " to " across the entire expression before " in ", so "10 in to cm" doesn't split on " in " (inches).
        let splitResult = splitTopLevelKeyword(in: s, keywords: [" to "])
            ?? splitTopLevelKeyword(in: s, keywords: [" in "])
        guard let (lhsRaw, targetRaw) = splitResult else {
            return nil
        }
        let target = targetRaw.trimmingCharacters(in: .whitespaces)
        let targetLower = target.lowercased()
        guard !lhsRaw.isEmpty, !target.isEmpty else { return nil }

        // Representation conversions: polar, rect, hex, bin, oct, dec, db, db10
        switch targetLower {
        case "polar", "phasor":
            let expr = parseExpr(lhsRaw, options: options)
            let canonical = CanonicalEmitter.emit(expr, options: options)
            return ParsedQuery(
                originalInput: rawInput,
                canonicalExpr: canonical,
                interpretedLatex: "\(LatexEmitter.emit(expr)) \\to \\text{polar}",
                intent: .convert,
                conversionTarget: "polar",
                detectedVariables: expr.collectVariables(imagUnit: options.imagUnit),
                wasAutoBalanced: wasAutoBalanced
            )
        case "hex", "bin", "oct", "dec":
            let expr = parseExpr(lhsRaw, options: options)
            let canonical = CanonicalEmitter.emit(expr, options: options)
            return ParsedQuery(
                originalInput: rawInput,
                canonicalExpr: canonical,
                interpretedLatex: "\(LatexEmitter.emit(expr)) \\to \\text{\(targetLower)}",
                intent: .convert,
                conversionTarget: targetLower,
                detectedVariables: expr.collectVariables(imagUnit: options.imagUnit),
                wasAutoBalanced: wasAutoBalanced
            )
        case "db", "db20":
            let expr = parseExpr(lhsRaw, options: options)
            let inner = CanonicalEmitter.emit(expr, options: options)
            return ParsedQuery(
                originalInput: rawInput,
                canonicalExpr: "db(\(inner))",
                interpretedLatex: "20\\log_{10}\\left|\(LatexEmitter.emit(expr))\\right|\\,\\text{dB}",
                intent: .convert,
                conversionTarget: "db",
                detectedVariables: expr.collectVariables(imagUnit: options.imagUnit),
                wasAutoBalanced: wasAutoBalanced
            )
        case "db10":
            let expr = parseExpr(lhsRaw, options: options)
            let inner = CanonicalEmitter.emit(expr, options: options)
            return ParsedQuery(
                originalInput: rawInput,
                canonicalExpr: "db10(\(inner))",
                interpretedLatex: "10\\log_{10}\\left|\(LatexEmitter.emit(expr))\\right|\\,\\text{dB}",
                intent: .convert,
                conversionTarget: "db10",
                detectedVariables: expr.collectVariables(imagUnit: options.imagUnit),
                wasAutoBalanced: wasAutoBalanced
            )
        default:
            break
        }

        // Physical unit conversions: e.g. `50 km/h to m/s`, `100 rad/s to Hz`, `180 deg to rad`
        if let (valuePart, srcUnit) = splitTrailingUnit(lhsRaw) {
            if let factorExpr = UnitConverter.conversionExpression(valueExpr: valuePart, from: srcUnit, to: target, options: options) {
                let valAST = parseExpr(valuePart, options: options)
                let latex = "\(LatexEmitter.emit(valAST))\\,\\text{\(srcUnit)} \\to \\text{\(target)}"
                return ParsedQuery(
                    originalInput: rawInput,
                    canonicalExpr: factorExpr,
                    interpretedLatex: latex,
                    intent: .convert,
                    conversionTarget: target,
                    detectedVariables: valAST.collectVariables(imagUnit: options.imagUnit),
                    wasAutoBalanced: wasAutoBalanced
                )
            }
        }

        return nil
    }

    // MARK: - Calculus (`d/dx`, `d2/dx2`, `diff`, `int`, `lim`, `sum`)

    private func tryParseCalculus(
        _ s: String,
        rawInput: String,
        options: ParserOptions,
        wasAutoBalanced: Bool
    ) -> ParsedQuery? {
        // 1. d/dx expr, d2/dx2 expr, d^2/dx^2 expr
        if s.hasPrefix("d/") || s.hasPrefix("d2/") || s.hasPrefix("d3/") || s.hasPrefix("d^") {
            if let parsed = parseDerivativePrefix(s, rawInput: rawInput, options: options, wasAutoBalanced: wasAutoBalanced) {
                return parsed
            }
        }

        // 2. diff expr or diff(expr, x)
        if let rest = stripCommandPrefix(s, names: ["diff", "derive", "derivative of", "derivative"]) {
            if rest.hasPrefix("(") && rest.hasSuffix(")") {
                let expr = parseExpr("diff\(rest)", options: options)
                return ParsedQuery(
                    originalInput: rawInput,
                    canonicalExpr: CanonicalEmitter.emit(expr, options: options),
                    interpretedLatex: LatexEmitter.emit(expr),
                    intent: .differentiate,
                    detectedVariables: expr.collectVariables(imagUnit: options.imagUnit),
                    wasAutoBalanced: wasAutoBalanced
                )
            }
            let bodyExpr = parseExpr(rest, options: options)
            let vars = bodyExpr.collectVariables(imagUnit: options.imagUnit)
            let v = pickPrimaryVariable(from: vars) ?? "x"
            let canonical = "diff(\(CanonicalEmitter.emit(bodyExpr, options: options)), \(v))"
            let latex = "\\frac{d}{d\(v)}\\left(\(LatexEmitter.emit(bodyExpr))\\right)"
            return ParsedQuery(
                originalInput: rawInput,
                canonicalExpr: canonical,
                interpretedLatex: latex,
                intent: .differentiate,
                detectedVariables: vars,
                wasAutoBalanced: wasAutoBalanced
            )
        }

        // 3. Integrals: int_0^pi sin(x) dx, int from 0 to inf e^-x dx, int x^2 dx, integrate ...
        if s.hasPrefix("int_") || s.hasPrefix("int ") || s.hasPrefix("integrate ") || s.hasPrefix("integrate(") || s.hasPrefix("int(") {
            if let parsed = parseIntegral(s, rawInput: rawInput, options: options, wasAutoBalanced: wasAutoBalanced) {
                return parsed
            }
        }

        // 4. Limits: lim x->0 sin(x)/x, limit x->inf 1/x
        if let rest = stripCommandPrefix(s, names: ["lim", "limit"]) {
            if rest.hasPrefix("(") && rest.hasSuffix(")") {
                let expr = parseExpr("limit\(rest)", options: options)
                return ParsedQuery(
                    originalInput: rawInput,
                    canonicalExpr: CanonicalEmitter.emit(expr, options: options),
                    interpretedLatex: LatexEmitter.emit(expr),
                    intent: .limit,
                    detectedVariables: expr.collectVariables(imagUnit: options.imagUnit),
                    wasAutoBalanced: wasAutoBalanced
                )
            }
            if let parsed = parseNaturalLimit(rest, rawInput: rawInput, options: options, wasAutoBalanced: wasAutoBalanced) {
                return parsed
            }
        }

        // 5. Sums: sum i=1 to 10 i^2, sum_i=1^10 i^2, sum(i^2, i, 1, 10)
        if s.hasPrefix("sum_") || s.hasPrefix("sum ") || s.hasPrefix("sum(") {
            if let parsed = parseSum(s, rawInput: rawInput, options: options, wasAutoBalanced: wasAutoBalanced) {
                return parsed
            }
        }

        return nil
    }

    private func parseDerivativePrefix(
        _ s: String,
        rawInput: String,
        options: ParserOptions,
        wasAutoBalanced: Bool
    ) -> ParsedQuery? {
        // Match d/dx <expr>, d2/dx2 <expr>, d^2/dx^2 <expr>
        guard let slashIdx = s.firstIndex(of: "/") else { return nil }
        let numPart = String(s[..<slashIdx]) // "d", "d2", "d^2"
        let afterSlash = String(s[s.index(after: slashIdx)...])
        guard afterSlash.hasPrefix("d") else { return nil }

        var order = 1
        if numPart.count > 1 {
            let digits = numPart.dropFirst().replacingOccurrences(of: "^", with: "")
            if let n = Int(digits), n >= 1 { order = n } else { return nil }
        }

        // Read variable name after "d" in denominator: e.g. "x", "t", "x2", "x^2"
        let denomRest = String(afterSlash.dropFirst())
        guard let spaceOrParen = denomRest.firstIndex(where: { $0.isWhitespace || $0 == "(" || $0 == "[" }) else {
            return nil
        }
        var varToken = String(denomRest[..<spaceOrParen])
        // Strip trailing order e.g. "x2" or "x^2"
        if order > 1 {
            varToken = varToken.replacingOccurrences(of: "^\(order)", with: "")
            if varToken.hasSuffix("\(order)") && varToken.count > 1 {
                varToken = String(varToken.dropLast("\(order)".count))
            }
        }
        guard isValidIdentifier(varToken) else { return nil }

        let bodyStr = String(denomRest[spaceOrParen...]).trimmingCharacters(in: .whitespaces)
        guard !bodyStr.isEmpty else { return nil }
        let bodyExpr = parseExpr(bodyStr, options: options)
        let bodyCanonical = CanonicalEmitter.emit(bodyExpr, options: options)
        let canonical = order == 1 ? "diff(\(bodyCanonical), \(varToken))" : "diff(\(bodyCanonical), \(varToken), \(order))"
        let latex: String
        if order == 1 {
            latex = "\\frac{d}{d\(varToken)}\\left(\(LatexEmitter.emit(bodyExpr))\\right)"
        } else {
            latex = "\\frac{d^{\(order)}}{d\(varToken)^{\(order)}}\\left(\(LatexEmitter.emit(bodyExpr))\\right)"
        }
        return ParsedQuery(
            originalInput: rawInput,
            canonicalExpr: canonical,
            interpretedLatex: latex,
            intent: .differentiate,
            detectedVariables: bodyExpr.collectVariables(imagUnit: options.imagUnit),
            wasAutoBalanced: wasAutoBalanced
        )
    }

    private func parseIntegral(
        _ s: String,
        rawInput: String,
        options: ParserOptions,
        wasAutoBalanced: Bool
    ) -> ParsedQuery? {
        if s.hasPrefix("integrate(") || s.hasPrefix("int(") {
            let normalized = s.hasPrefix("int(") ? "integrate" + String(s.dropFirst(3)) : s
            let expr = parseExpr(normalized, options: options)
            return ParsedQuery(
                originalInput: rawInput,
                canonicalExpr: CanonicalEmitter.emit(expr, options: options),
                interpretedLatex: LatexEmitter.emit(expr),
                intent: .integrate,
                detectedVariables: expr.collectVariables(imagUnit: options.imagUnit),
                wasAutoBalanced: wasAutoBalanced
            )
        }

        var lower: String? = nil
        var upper: String? = nil
        var rest: String = ""

        if s.hasPrefix("int_") {
            // int_0^pi sin(x) dx or int_(0)^(pi) sin(x) dx
            let afterUnder = String(s.dropFirst(4))
            if let caretIdx = afterUnder.firstIndex(of: "^") {
                lower = String(afterUnder[..<caretIdx]).trimmingCharacters(in: CharacterSet(charactersIn: "() "))
                let afterCaret = String(afterUnder[afterUnder.index(after: caretIdx)...])
                if let sp = afterCaret.firstIndex(where: { $0.isWhitespace }) {
                    upper = String(afterCaret[..<sp]).trimmingCharacters(in: CharacterSet(charactersIn: "() "))
                    rest = String(afterCaret[sp...]).trimmingCharacters(in: .whitespaces)
                }
            }
        } else if let stripped = stripCommandPrefix(s, names: ["integrate", "int"]) {
            rest = stripped
            // Check "from <a> to <b> <expr>"
            if rest.lowercased().hasPrefix("from ") {
                let afterFrom = String(rest.dropFirst(5)).trimmingCharacters(in: .whitespaces)
                if let toRange = afterFrom.range(of: " to ", options: .caseInsensitive) {
                    lower = String(afterFrom[..<toRange.lowerBound]).trimmingCharacters(in: .whitespaces)
                    let afterTo = String(afterFrom[toRange.upperBound...]).trimmingCharacters(in: .whitespaces)
                    if let sp = afterTo.firstIndex(where: { $0.isWhitespace }) {
                        upper = String(afterTo[..<sp]).trimmingCharacters(in: .whitespaces)
                        rest = String(afterTo[sp...]).trimmingCharacters(in: .whitespaces)
                    }
                }
            }
        }

        guard !rest.isEmpty else { return nil }

        // Extract trailing differential like `dx`, `dt`, `du`
        var diffVar: String? = nil
        let words = rest.split(separator: " ", omittingEmptySubsequences: true)
        if let lastWord = words.last, lastWord.count == 2, lastWord.hasPrefix("d"), lastWord.last!.isLetter {
            diffVar = String(lastWord.last!)
            rest = words.dropLast().joined(separator: " ")
        } else if rest.count >= 3 {
            // Check attached trailing `dx` e.g. `x^2dx`
            let suffix2 = String(rest.suffix(2))
            if suffix2.hasPrefix("d"), let vChar = suffix2.last, vChar.isLetter,
               ["x", "t", "y", "z", "u", "s"].contains(String(vChar)) {
                let before = String(rest.dropLast(2))
                if !before.isEmpty && !before.last!.isLetter {
                    diffVar = String(vChar)
                    rest = before.trimmingCharacters(in: .whitespaces)
                }
            }
        }

        let bodyExpr = parseExpr(rest, options: options)
        let vars = bodyExpr.collectVariables(imagUnit: options.imagUnit)
        let v = diffVar ?? pickPrimaryVariable(from: vars) ?? "x"
        let bodyCanonical = CanonicalEmitter.emit(bodyExpr, options: options)
        let bodyLatex = LatexEmitter.emit(bodyExpr)

        if let lo = lower, let hi = upper, !lo.isEmpty, !hi.isEmpty {
            let loExpr = parseExpr(lo, options: options)
            let hiExpr = parseExpr(hi, options: options)
            let canonical = "integrate(\(bodyCanonical), \(v), \(CanonicalEmitter.emit(loExpr, options: options)), \(CanonicalEmitter.emit(hiExpr, options: options)))"
            let latex = "\\int_{\(LatexEmitter.emit(loExpr))}^{\(LatexEmitter.emit(hiExpr))} \(bodyLatex)\\,d\(v)"
            return ParsedQuery(
                originalInput: rawInput,
                canonicalExpr: canonical,
                interpretedLatex: latex,
                intent: .integrate,
                detectedVariables: vars,
                wasAutoBalanced: wasAutoBalanced
            )
        } else {
            let canonical = "integrate(\(bodyCanonical), \(v))"
            let latex = "\\int \(bodyLatex)\\,d\(v)"
            return ParsedQuery(
                originalInput: rawInput,
                canonicalExpr: canonical,
                interpretedLatex: latex,
                intent: .integrate,
                detectedVariables: vars,
                wasAutoBalanced: wasAutoBalanced
            )
        }
    }

    private func parseNaturalLimit(
        _ rest: String,
        rawInput: String,
        options: ParserOptions,
        wasAutoBalanced: Bool
    ) -> ParsedQuery? {
        // Expect `x->0 sin(x)/x` or `x -> inf 1/x`
        guard let arrowRange = rest.range(of: "->") else { return nil }
        let varPart = String(rest[..<arrowRange.lowerBound]).trimmingCharacters(in: .whitespaces)
        let afterArrow = String(rest[arrowRange.upperBound...]).trimmingCharacters(in: .whitespaces)
        guard isValidIdentifier(varPart),
              let sp = afterArrow.firstIndex(where: { $0.isWhitespace }) else {
            return nil
        }
        let targetStr = String(afterArrow[..<sp]).trimmingCharacters(in: .whitespaces)
        let bodyStr = String(afterArrow[sp...]).trimmingCharacters(in: .whitespaces)
        guard !targetStr.isEmpty, !bodyStr.isEmpty else { return nil }

        let targetExpr = parseExpr(targetStr, options: options)
        let bodyExpr = parseExpr(bodyStr, options: options)
        let canonical = "limit(\(CanonicalEmitter.emit(bodyExpr, options: options)), \(varPart), \(CanonicalEmitter.emit(targetExpr, options: options)))"
        let latex = "\\lim_{\(varPart) \\to \(LatexEmitter.emit(targetExpr))} \(LatexEmitter.emit(bodyExpr))"

        return ParsedQuery(
            originalInput: rawInput,
            canonicalExpr: canonical,
            interpretedLatex: latex,
            intent: .limit,
            detectedVariables: bodyExpr.collectVariables(imagUnit: options.imagUnit),
            wasAutoBalanced: wasAutoBalanced
        )
    }

    private func parseSum(
        _ s: String,
        rawInput: String,
        options: ParserOptions,
        wasAutoBalanced: Bool
    ) -> ParsedQuery? {
        if s.hasPrefix("sum(") {
            let expr = parseExpr(s, options: options)
            return ParsedQuery(
                originalInput: rawInput,
                canonicalExpr: CanonicalEmitter.emit(expr, options: options),
                interpretedLatex: LatexEmitter.emit(expr),
                intent: .sum,
                detectedVariables: expr.collectVariables(imagUnit: options.imagUnit),
                wasAutoBalanced: wasAutoBalanced
            )
        }

        // sum_i=1^10 i^2 OR sum i=1 to 10 i^2
        var idxVar = "n"
        var lower = "1"
        var upper = "10"
        var bodyStr = ""

        if s.hasPrefix("sum_") {
            let afterUnder = String(s.dropFirst(4))
            if let caretIdx = afterUnder.firstIndex(of: "^") {
                let loPart = String(afterUnder[..<caretIdx]).trimmingCharacters(in: CharacterSet(charactersIn: "() "))
                if let eq = loPart.firstIndex(of: "=") {
                    idxVar = String(loPart[..<eq]).trimmingCharacters(in: .whitespaces)
                    lower = String(loPart[loPart.index(after: eq)...]).trimmingCharacters(in: .whitespaces)
                } else {
                    lower = loPart
                }
                let afterCaret = String(afterUnder[afterUnder.index(after: caretIdx)...])
                if let sp = afterCaret.firstIndex(where: { $0.isWhitespace }) {
                    upper = String(afterCaret[..<sp]).trimmingCharacters(in: CharacterSet(charactersIn: "() "))
                    bodyStr = String(afterCaret[sp...]).trimmingCharacters(in: .whitespaces)
                }
            }
        } else if let rest = stripCommandPrefix(s, names: ["sum"]) {
            // `i=1 to 10 i^2` or `from i=1 to 10 i^2`
            var work = rest
            if work.lowercased().hasPrefix("from ") {
                work = String(work.dropFirst(5)).trimmingCharacters(in: .whitespaces)
            }
            if let toRange = work.range(of: " to ", options: .caseInsensitive) {
                let loPart = String(work[..<toRange.lowerBound]).trimmingCharacters(in: .whitespaces)
                if let eq = loPart.firstIndex(of: "=") {
                    idxVar = String(loPart[..<eq]).trimmingCharacters(in: .whitespaces)
                    lower = String(loPart[loPart.index(after: eq)...]).trimmingCharacters(in: .whitespaces)
                } else {
                    lower = loPart
                }
                let afterTo = String(work[toRange.upperBound...]).trimmingCharacters(in: .whitespaces)
                if let sp = afterTo.firstIndex(where: { $0.isWhitespace }) {
                    upper = String(afterTo[..<sp]).trimmingCharacters(in: .whitespaces)
                    bodyStr = String(afterTo[sp...]).trimmingCharacters(in: .whitespaces)
                }
            }
        }

        guard !bodyStr.isEmpty else { return nil }
        let loExpr = parseExpr(lower, options: options)
        let hiExpr = parseExpr(upper, options: options)
        let bodyExpr = parseExpr(bodyStr, options: options)
        let canonical = "sum(\(CanonicalEmitter.emit(bodyExpr, options: options)), \(idxVar), \(CanonicalEmitter.emit(loExpr, options: options)), \(CanonicalEmitter.emit(hiExpr, options: options)))"
        let latex = "\\sum_{\(idxVar)=\(LatexEmitter.emit(loExpr))}^{\(LatexEmitter.emit(hiExpr))} \(LatexEmitter.emit(bodyExpr))"

        return ParsedQuery(
            originalInput: rawInput,
            canonicalExpr: canonical,
            interpretedLatex: latex,
            intent: .sum,
            detectedVariables: bodyExpr.collectVariables(imagUnit: options.imagUnit),
            wasAutoBalanced: wasAutoBalanced
        )
    }

    // MARK: - EE / Algebra / Matrix Commands

    private func tryParseNamedCommand(
        _ s: String,
        rawInput: String,
        options: ParserOptions,
        wasAutoBalanced: Bool
    ) -> ParsedQuery? {
        // L^-1{...} or L^(-1){...} or ilaplace ...
        let invLaplacePrefixes: [(prefix: String, closer: Character)] = [
            ("L^-1{", "}"),
            ("L^(-1){", "}"),
            ("L^-1(", ")"),
            ("L^(-1)(", ")")
        ]
        for (prefix, closer) in invLaplacePrefixes where s.hasPrefix(prefix) {
            var bodyStr = String(s.dropFirst(prefix.count))
            if bodyStr.last == closer {
                bodyStr.removeLast()
            }
            let bodyExpr = parseExpr(bodyStr, options: options)
            return ParsedQuery(
                originalInput: rawInput,
                canonicalExpr: "ilaplace(\(CanonicalEmitter.emit(bodyExpr, options: options)), s, t)",
                interpretedLatex: "\\mathcal{L}^{-1}\\left\\{\(LatexEmitter.emit(bodyExpr))\\right\\}",
                intent: .inverseLaplace,
                detectedVariables: bodyExpr.collectVariables(imagUnit: options.imagUnit),
                wasAutoBalanced: wasAutoBalanced
            )
        }

        // L{...}
        if s.hasPrefix("L{") && s.hasSuffix("}") {
            let bodyStr = String(s.dropFirst(2).dropLast())
            let bodyExpr = parseExpr(bodyStr, options: options)
            return ParsedQuery(
                originalInput: rawInput,
                canonicalExpr: "laplace(\(CanonicalEmitter.emit(bodyExpr, options: options)), t, s)",
                interpretedLatex: "\\mathcal{L}\\left\\{\(LatexEmitter.emit(bodyExpr))\\right\\}",
                intent: .laplace,
                detectedVariables: bodyExpr.collectVariables(imagUnit: options.imagUnit),
                wasAutoBalanced: wasAutoBalanced
            )
        }

        if let rest = stripCommandPrefix(s, names: ["ilaplace", "invlaplace"]) {
            if rest.hasPrefix("(") && rest.hasSuffix(")") && rest.contains(",") {
                let expr = parseExpr("ilaplace\(rest)", options: options)
                return ParsedQuery(
                    originalInput: rawInput,
                    canonicalExpr: CanonicalEmitter.emit(expr, options: options),
                    interpretedLatex: LatexEmitter.emit(expr),
                    intent: .inverseLaplace,
                    detectedVariables: expr.collectVariables(imagUnit: options.imagUnit),
                    wasAutoBalanced: wasAutoBalanced
                )
            }
            let bodyExpr = parseExpr(rest, options: options)
            return ParsedQuery(
                originalInput: rawInput,
                canonicalExpr: "ilaplace(\(CanonicalEmitter.emit(bodyExpr, options: options)), s, t)",
                interpretedLatex: "\\mathcal{L}^{-1}\\left\\{\(LatexEmitter.emit(bodyExpr))\\right\\}",
                intent: .inverseLaplace,
                detectedVariables: bodyExpr.collectVariables(imagUnit: options.imagUnit),
                wasAutoBalanced: wasAutoBalanced
            )
        }

        if let rest = stripCommandPrefix(s, names: ["laplace"]) {
            if rest.hasPrefix("(") && rest.hasSuffix(")") && rest.contains(",") {
                let expr = parseExpr("laplace\(rest)", options: options)
                return ParsedQuery(
                    originalInput: rawInput,
                    canonicalExpr: CanonicalEmitter.emit(expr, options: options),
                    interpretedLatex: LatexEmitter.emit(expr),
                    intent: .laplace,
                    detectedVariables: expr.collectVariables(imagUnit: options.imagUnit),
                    wasAutoBalanced: wasAutoBalanced
                )
            }
            let bodyExpr = parseExpr(rest, options: options)
            return ParsedQuery(
                originalInput: rawInput,
                canonicalExpr: "laplace(\(CanonicalEmitter.emit(bodyExpr, options: options)), t, s)",
                interpretedLatex: "\\mathcal{L}\\left\\{\(LatexEmitter.emit(bodyExpr))\\right\\}",
                intent: .laplace,
                detectedVariables: bodyExpr.collectVariables(imagUnit: options.imagUnit),
                wasAutoBalanced: wasAutoBalanced
            )
        }

        let simpleCommands: [(names: [String], canonicalFn: String, intent: QueryIntent, latexLabel: String)] = [
            (["factor"], "factor", .factor, "\\text{factor}"),
            (["expand"], "expand", .expand, "\\text{expand}"),
            (["simplify"], "simplify", .simplify, "\\text{simplify}"),
            (["partfrac", "apart", "partial fractions"], "partfrac", .partialFractions, "\\text{partfrac}"),
            (["det", "determinant"], "det", .matrixOp, "\\det"),
            (["rref"], "rref", .matrixOp, "\\text{rref}"),
            (["eigen", "eigenvalues", "eig"], "eigen", .matrixOp, "\\text{eigen}"),
            (["inv", "inverse"], "inv", .matrixOp, "\\text{inv}"),
            (["transpose"], "transpose", .matrixOp, "\\text{transpose}"),
            (["trace"], "trace", .matrixOp, "\\operatorname{tr}"),
            (["bode"], "bode", .bode, "\\text{Bode}"),
            (["plot"], "plot", .plot, "\\text{Plot}")
        ]

        for cmd in simpleCommands {
            if let rest = stripCommandPrefix(s, names: cmd.names) {
                let bodyExpr = parseExpr(rest, options: options)
                let bodyCanonical = CanonicalEmitter.emit(bodyExpr, options: options)
                let canonical: String
                if cmd.intent == .bode || cmd.intent == .plot {
                    canonical = bodyCanonical
                } else {
                    canonical = "\(cmd.canonicalFn)(\(bodyCanonical))"
                }
                let latex = "\(cmd.latexLabel)\\left(\(LatexEmitter.emit(bodyExpr))\\right)"
                return ParsedQuery(
                    originalInput: rawInput,
                    canonicalExpr: canonical,
                    interpretedLatex: latex,
                    intent: cmd.intent,
                    detectedVariables: bodyExpr.collectVariables(imagUnit: options.imagUnit),
                    wasAutoBalanced: wasAutoBalanced
                )
            }
        }

        if let rest = stripCommandPrefix(s, names: ["solve"]) {
            if rest.hasPrefix("(") && rest.hasSuffix(")") {
                let expr = parseExpr("solve\(rest)", options: options)
                return ParsedQuery(
                    originalInput: rawInput,
                    canonicalExpr: CanonicalEmitter.emit(expr, options: options),
                    interpretedLatex: LatexEmitter.emit(expr),
                    intent: .solve,
                    detectedVariables: expr.collectVariables(imagUnit: options.imagUnit),
                    wasAutoBalanced: wasAutoBalanced
                )
            }
            let bodyExpr = parseExpr(rest, options: options)
            let vars = bodyExpr.collectVariables(imagUnit: options.imagUnit)
            let v = pickPrimaryVariable(from: vars) ?? "x"
            return ParsedQuery(
                originalInput: rawInput,
                canonicalExpr: "solve(\(CanonicalEmitter.emit(bodyExpr, options: options)), \(v))",
                interpretedLatex: "\\text{solve}\\left(\(LatexEmitter.emit(bodyExpr))\\right)",
                intent: .solve,
                detectedVariables: vars,
                wasAutoBalanced: wasAutoBalanced
            )
        }

        return nil
    }

    // MARK: - Helpers

    private func parseExpr(_ text: String, options: ParserOptions) -> Expr {
        let tokens = Lexer.tokenize(text, options: options)
        var parser = RecursiveDescentParser(tokens: tokens, options: options)
        return parser.parseSingleExpression()
    }

    private func isEquation(_ expr: Expr) -> Bool {
        if case .binary(.equal, _, _) = expr { return true }
        return false
    }

    private func pickPrimaryVariable(from vars: [String]) -> String? {
        let preferred = ["x", "t", "s", "y", "z", "u", "w", "f"]
        for p in preferred where vars.contains(p) {
            return p
        }
        return vars.first
    }

    private func inferExpressionIntent(expr: Expr, vars: [String]) -> QueryIntent {
        if case .matrix = expr { return .matrixOp }
        if case .call(let name, _) = expr {
            switch name {
            case "factor": return .factor
            case "expand": return .expand
            case "simplify": return .simplify
            case "partfrac": return .partialFractions
            case "diff": return .differentiate
            case "integrate", "int": return .integrate
            case "limit", "lim": return .limit
            case "sum": return .sum
            case "laplace": return .laplace
            case "ilaplace": return .inverseLaplace
            case "solve": return .solve
            case "det", "rref", "eigen", "inv": return .matrixOp
            default: break
            }
        }
        return .evaluate
    }

    private func buildQuickActions(expr: Expr, canonical: String, vars: [String], intent: QueryIntent) -> [QuickAction] {
        var actions: [QuickAction] = []

        // Transfer function in `s`: suggest Bode, Pole-Zero, Inverse Laplace, Partial Fractions
        if vars == ["s"] {
            actions.append(QuickAction(kind: .bode, title: "Bode", commandExpr: "bode \(canonical)", systemImage: "waveform.path.ecg"))
            actions.append(QuickAction(kind: .poleZero, title: "Pole-Zero", commandExpr: canonical, systemImage: "scope"))
            actions.append(QuickAction(kind: .inverseLaplace, title: "L⁻¹", commandExpr: "ilaplace \(canonical)", systemImage: "arrow.uturn.backward"))
            actions.append(QuickAction(kind: .partialFractions, title: "PartFrac", commandExpr: "partfrac \(canonical)", systemImage: "divide"))
            return actions
        }

        // Frequency-domain transfer function in `w`, `omega`, or `f`
        if vars.count == 1, let freqVar = vars.first, ["w", "omega", "f"].contains(freqVar), containsDivision(expr) {
            actions.append(QuickAction(kind: .bode, title: "Bode", commandExpr: "bode \(canonical)", systemImage: "waveform.path.ecg"))
            actions.append(QuickAction(kind: .poleZero, title: "Pole-Zero", commandExpr: canonical, systemImage: "scope"))
            actions.append(QuickAction(kind: .plot2d, title: "Plot", commandExpr: canonical, systemImage: "chart.xyaxis.line"))
            actions.append(QuickAction(kind: .differentiate, title: "Diff", commandExpr: "diff(\(canonical), \(freqVar))", systemImage: "function"))
            return actions
        }

        // Single variable expression (e.g. x, t, p, z)
        if let primaryVar = pickPrimaryVariable(from: vars) {
            if intent == .solve {
                actions.append(QuickAction(kind: .plot2d, title: "Plot", commandExpr: canonical, systemImage: "chart.xyaxis.line"))
                return actions
            }
            actions.append(QuickAction(kind: .factor, title: "Factor", commandExpr: "factor \(canonical)", systemImage: "rectangle.split.2x1"))
            actions.append(QuickAction(kind: .solve, title: "Solve = 0", commandExpr: "solve(\(canonical) = 0, \(primaryVar))", systemImage: "equal.circle"))
            actions.append(QuickAction(kind: .differentiate, title: "Diff", commandExpr: "diff(\(canonical), \(primaryVar))", systemImage: "function"))
            actions.append(QuickAction(kind: .integrate, title: "Integrate", commandExpr: "integrate(\(canonical), \(primaryVar))", systemImage: "sum"))
            actions.append(QuickAction(kind: .plot2d, title: "Plot", commandExpr: canonical, systemImage: "chart.xyaxis.line"))
            if vars.count == 1 && containsDivision(expr) {
                actions.append(QuickAction(kind: .bode, title: "Bode", commandExpr: "bode \(canonical)", systemImage: "waveform.path.ecg"))
                actions.append(QuickAction(kind: .poleZero, title: "Pole-Zero", commandExpr: canonical, systemImage: "scope"))
            }
            return actions
        }

        // Matrix literal
        if case .matrix = expr {
            actions.append(QuickAction(kind: .simplify, title: "Det", commandExpr: "det(\(canonical))", systemImage: "square.grid.2x2"))
            actions.append(QuickAction(kind: .simplify, title: "Inv", commandExpr: "inv(\(canonical))", systemImage: "arrow.triangle.2.circlepath"))
            actions.append(QuickAction(kind: .simplify, title: "RREF", commandExpr: "rref(\(canonical))", systemImage: "list.number"))
            actions.append(QuickAction(kind: .simplify, title: "Eigen", commandExpr: "eigen(\(canonical))", systemImage: "sparkles"))
            return actions
        }

        return actions
    }

    private func containsDivision(_ expr: Expr) -> Bool {
        switch expr {
        case .binary(.divide, _, _):
            return true
        case .binary(.power, _, .unary(.negate, _)):
            return true
        case .binary(_, let l, let r):
            return containsDivision(l) || containsDivision(r)
        case .unary(_, let inner), .unit(let inner, _):
            return containsDivision(inner)
        case .call(_, let args):
            return args.contains(where: containsDivision)
        default:
            return false
        }
    }

    private func stripCommandPrefix(_ s: String, names: [String]) -> String? {
        let lower = s.lowercased()
        for name in names {
            if lower.hasPrefix(name) {
                let after = s.index(s.startIndex, offsetBy: name.count)
                if after == s.endIndex { return nil }
                let nextChar = s[after]
                if nextChar.isWhitespace || nextChar == "(" || nextChar == "[" {
                    let rest = String(s[after...]).trimmingCharacters(in: .whitespaces)
                    // For function-call syntax (`factor(...)` with '(' directly attached, no space),
                    // only treat as a top-level command if the closing ')' ends the expression
                    // (so `factor(x^2 - 1) + 1` or `det(A) * det(B)` falls through to normal expression parsing,
                    // while space-separated command syntax like `expand (x+1)^3` still applies to the full rest).
                    if nextChar == "(" {
                        var depth = 0
                        var matchingEnd: String.Index?
                        for idx in rest.indices {
                            let ch = rest[idx]
                            if ch == "(" { depth += 1 }
                            else if ch == ")" {
                                depth -= 1
                                if depth == 0 {
                                    matchingEnd = idx
                                    break
                                }
                            }
                        }
                        if let endIdx = matchingEnd, rest.index(after: endIdx) != rest.endIndex {
                            return nil
                        }
                    }
                    return rest
                }
            }
        }
        return nil
    }

    private func findTopLevelChar(_ target: Character, in s: String) -> String.Index? {
        var depth = 0
        for idx in s.indices {
            let ch = s[idx]
            if ch == "(" || ch == "[" || ch == "{" { depth += 1 }
            else if ch == ")" || ch == "]" || ch == "}" { depth = max(0, depth - 1) }
            else if ch == target && depth == 0 { return idx }
        }
        return nil
    }

    private func splitTopLevelKeyword(in s: String, keywords: [String]) -> (String, String)? {
        let chars = Array(s)
        var depth = 0
        let lowerChars = Array(s.lowercased())

        for i in 0..<chars.count {
            let ch = chars[i]
            if ch == "(" || ch == "[" || ch == "{" { depth += 1; continue }
            if ch == ")" || ch == "]" || ch == "}" { depth = max(0, depth - 1); continue }
            guard depth == 0 else { continue }

            for kw in keywords {
                let kwChars = Array(kw)
                if i + kwChars.count <= lowerChars.count {
                    var match = true
                    for k in 0..<kwChars.count {
                        if lowerChars[i + k] != kwChars[k] { match = false; break }
                    }
                    if match {
                        let lhs = String(chars[0..<i]).trimmingCharacters(in: .whitespaces)
                        let rhs = String(chars[(i + kwChars.count)...]).trimmingCharacters(in: .whitespaces)
                        return (lhs, rhs)
                    }
                }
            }
        }
        return nil
    }

    private func splitTrailingUnit(_ lhs: String) -> (value: String, unit: String)? {
        let trimmed = lhs.trimmingCharacters(in: .whitespaces)
        // Find last space-separated token (e.g. "50 km/h" -> ("50", "km/h"), "100 rad/s" -> ("100", "rad/s"))
        if let lastSpace = trimmed.lastIndex(of: " ") {
            let valPart = String(trimmed[..<lastSpace]).trimmingCharacters(in: .whitespaces)
            let unitPart = String(trimmed[trimmed.index(after: lastSpace)...]).trimmingCharacters(in: .whitespaces)
            if !valPart.isEmpty && !unitPart.isEmpty && unitPart.first!.isLetter {
                return (valPart, unitPart)
            }
        }
        // Attached unit e.g. "50km/h" or "180deg"
        if let idx = trimmed.firstIndex(where: { $0.isLetter }) {
            let valPart = String(trimmed[..<idx])
            let unitPart = String(trimmed[idx...])
            if !valPart.isEmpty && !unitPart.isEmpty {
                return (valPart, unitPart)
            }
        }
        return nil
    }

    private func isValidIdentifier(_ s: String) -> Bool {
        guard let first = s.first, first.isLetter || first == "_" else { return false }
        return s.allSatisfy { $0.isLetter || $0.isNumber || $0 == "_" }
    }
}

// MARK: - Unit Conversion Engine

internal enum UnitConverter {
    // Linear scale factors to SI base unit per dimension
    private struct UnitDef {
        let dimension: String
        let toSI: Double
    }

    private static let table: [String: UnitDef] = [
        // Speed (base: m/s)
        "m/s": UnitDef(dimension: "speed", toSI: 1.0),
        "km/h": UnitDef(dimension: "speed", toSI: 1000.0 / 3600.0),
        "kph": UnitDef(dimension: "speed", toSI: 1000.0 / 3600.0),
        "mph": UnitDef(dimension: "speed", toSI: 1609.344 / 3600.0),
        "ft/s": UnitDef(dimension: "speed", toSI: 0.3048),
        "knot": UnitDef(dimension: "speed", toSI: 1852.0 / 3600.0),
        "knots": UnitDef(dimension: "speed", toSI: 1852.0 / 3600.0),

        // Length (base: m)
        "m": UnitDef(dimension: "length", toSI: 1.0),
        "km": UnitDef(dimension: "length", toSI: 1000.0),
        "cm": UnitDef(dimension: "length", toSI: 0.01),
        "mm": UnitDef(dimension: "length", toSI: 0.001),
        "um": UnitDef(dimension: "length", toSI: 1e-6),
        "nm": UnitDef(dimension: "length", toSI: 1e-9),
        "in": UnitDef(dimension: "length", toSI: 0.0254),
        "ft": UnitDef(dimension: "length", toSI: 0.3048),
        "yd": UnitDef(dimension: "length", toSI: 0.9144),
        "mi": UnitDef(dimension: "length", toSI: 1609.344),
        "mil": UnitDef(dimension: "length", toSI: 2.54e-5),

        // Mass (base: kg)
        "kg": UnitDef(dimension: "mass", toSI: 1.0),
        "g": UnitDef(dimension: "mass", toSI: 1e-3),
        "mg": UnitDef(dimension: "mass", toSI: 1e-6),
        "lb": UnitDef(dimension: "mass", toSI: 0.45359237),
        "lbs": UnitDef(dimension: "mass", toSI: 0.45359237),
        "oz": UnitDef(dimension: "mass", toSI: 0.028349523125),

        // Time (base: s)
        "s": UnitDef(dimension: "time", toSI: 1.0),
        "sec": UnitDef(dimension: "time", toSI: 1.0),
        "ms": UnitDef(dimension: "time", toSI: 1e-3),
        "us": UnitDef(dimension: "time", toSI: 1e-6),
        "ns": UnitDef(dimension: "time", toSI: 1e-9),
        "min": UnitDef(dimension: "time", toSI: 60.0),
        "hr": UnitDef(dimension: "time", toSI: 3600.0),
        "h": UnitDef(dimension: "time", toSI: 3600.0),
        "day": UnitDef(dimension: "time", toSI: 86400.0),

        // Frequency / Angular frequency (base: Hz)
        "hz": UnitDef(dimension: "freq", toSI: 1.0),
        "khz": UnitDef(dimension: "freq", toSI: 1e3),
        "mHz": UnitDef(dimension: "freq", toSI: 1e-3),
        "MHz": UnitDef(dimension: "freq", toSI: 1e6),
        "mhz": UnitDef(dimension: "freq", toSI: 1e6),
        "ghz": UnitDef(dimension: "freq", toSI: 1e9),
        "rad/s": UnitDef(dimension: "freq", toSI: 1.0 / (2.0 * Double.pi)),
        "rpm": UnitDef(dimension: "freq", toSI: 1.0 / 60.0),

        // Angle (base: rad)
        "rad": UnitDef(dimension: "angle", toSI: 1.0),
        "deg": UnitDef(dimension: "angle", toSI: Double.pi / 180.0),

        // Power (base: W)
        "w": UnitDef(dimension: "power", toSI: 1.0),
        "uW": UnitDef(dimension: "power", toSI: 1e-6),
        "uw": UnitDef(dimension: "power", toSI: 1e-6),
        "mW": UnitDef(dimension: "power", toSI: 1e-3),
        "mw": UnitDef(dimension: "power", toSI: 1e-3),
        "kw": UnitDef(dimension: "power", toSI: 1e3),
        "MW": UnitDef(dimension: "power", toSI: 1e6),
        "GW": UnitDef(dimension: "power", toSI: 1e9),
        "gw": UnitDef(dimension: "power", toSI: 1e9),
        "hp": UnitDef(dimension: "power", toSI: 745.699872),

        // Energy (base: J)
        "j": UnitDef(dimension: "energy", toSI: 1.0),
        "kj": UnitDef(dimension: "energy", toSI: 1e3),
        "MJ": UnitDef(dimension: "energy", toSI: 1e6),
        "mJ": UnitDef(dimension: "energy", toSI: 1e-3),
        "cal": UnitDef(dimension: "energy", toSI: 4.184),
        "kcal": UnitDef(dimension: "energy", toSI: 4184.0),
        "wh": UnitDef(dimension: "energy", toSI: 3600.0),
        "kwh": UnitDef(dimension: "energy", toSI: 3.6e6),
        "ev": UnitDef(dimension: "energy", toSI: 1.602176634e-19),

        // Pressure (base: Pa)
        "pa": UnitDef(dimension: "pressure", toSI: 1.0),
        "mPa": UnitDef(dimension: "pressure", toSI: 1e-3),
        "kpa": UnitDef(dimension: "pressure", toSI: 1e3),
        "MPa": UnitDef(dimension: "pressure", toSI: 1e6),
        "mpa": UnitDef(dimension: "pressure", toSI: 1e6),
        "GPa": UnitDef(dimension: "pressure", toSI: 1e9),
        "gpa": UnitDef(dimension: "pressure", toSI: 1e9),
        "bar": UnitDef(dimension: "pressure", toSI: 1e5),
        "atm": UnitDef(dimension: "pressure", toSI: 101325.0),
        "psi": UnitDef(dimension: "pressure", toSI: 6894.757293168)
    ]

    static func conversionExpression(valueExpr: String, from: String, to: String, options: ParserOptions) -> String? {
        let fLower = from.lowercased()
        let tLower = to.lowercased()

        // Parse numeric/symbolic value expression first
        let tokens = Lexer.tokenize(valueExpr, options: options)
        var parser = RecursiveDescentParser(tokens: tokens, options: options)
        let valCanonical = CanonicalEmitter.emit(parser.parseSingleExpression(), options: options)

        // Exact symbolic conversions for rad/s <-> Hz and deg <-> rad
        if fLower == "rad/s" && tLower == "hz" {
            return "(\(valCanonical))/(2*pi)"
        }
        if fLower == "hz" && tLower == "rad/s" {
            return "(\(valCanonical))*(2*pi)"
        }
        if fLower == "deg" && tLower == "rad" {
            return "(\(valCanonical))*pi/180"
        }
        if fLower == "rad" && tLower == "deg" {
            return "(\(valCanonical))*180/pi"
        }

        // Temperature conversions (C, F, K)
        if (fLower == "c" || fLower == "degc") && (tLower == "f" || tLower == "degf") {
            return "(\(valCanonical))*9/5 + 32"
        }
        if (fLower == "f" || fLower == "degf") && (tLower == "c" || tLower == "degc") {
            return "((\(valCanonical)) - 32)*5/9"
        }
        if (fLower == "c" || fLower == "degc") && tLower == "k" {
            return "(\(valCanonical)) + 273.15"
        }
        if fLower == "k" && (tLower == "c" || tLower == "degc") {
            return "(\(valCanonical)) - 273.15"
        }
        if (fLower == "f" || fLower == "degf") && tLower == "k" {
            return "((\(valCanonical)) - 32)*5/9 + 273.15"
        }
        if fLower == "k" && (tLower == "f" || tLower == "degf") {
            return "((\(valCanonical)) - 273.15)*9/5 + 32"
        }

        // dBm <-> W / mW / kW / MW (case-sensitive on mW vs MW)
        if fLower == "dbm" {
            if from == "dBm" || fLower == "dbm" {
                if to == "mW" || to == "mw" { return "10^((\(valCanonical))/10)" }
                if tLower == "w" { return "10^(((\(valCanonical)) - 30)/10)" }
                if tLower == "kw" { return "10^(((\(valCanonical)) - 60)/10)" }
                if to == "MW" { return "10^(((\(valCanonical)) - 90)/10)" }
            }
        }
        if tLower == "dbm" {
            if from == "mW" || from == "mw" { return "10*log10(\(valCanonical))" }
            if fLower == "w" { return "10*log10(\(valCanonical)) + 30" }
            if fLower == "kw" { return "10*log10(\(valCanonical)) + 60" }
            if from == "MW" { return "10*log10(\(valCanonical)) + 90" }
        }

        // Linear table lookup
        let src = table[from] ?? table[fLower]
        let dst = table[to] ?? table[tLower]
        guard let sDef = src, let dDef = dst, sDef.dimension == dDef.dimension else {
            return nil
        }

        let ratio = sDef.toSI / dDef.toSI
        let ratioStr = String(format: "%.12g", ratio)
        return "(\(valCanonical))*\(ratioStr)"
    }
}

/// Thread-safe bounded memo for `MathParser.parse`.
final class ParseCache: @unchecked Sendable {
    struct Key: Hashable {
        let input: String
        let options: ParserOptions
    }

    static let shared = ParseCache()

    private let lock = NSLock()
    private var entries: [Key: ParsedQuery] = [:]
    private let capacity = 2048

    func value(for key: Key) -> ParsedQuery? {
        lock.lock()
        defer { lock.unlock() }
        return entries[key]
    }

    func store(_ value: ParsedQuery, for key: Key) {
        lock.lock()
        defer { lock.unlock() }
        if entries.count >= capacity {
            // Cheap bounded eviction; the working set (one sheet's lines) refills immediately.
            entries.removeAll(keepingCapacity: true)
        }
        entries[key] = value
    }
}
