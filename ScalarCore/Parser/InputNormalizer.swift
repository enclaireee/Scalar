import Foundation

internal struct NormalizationResult: Sendable {
    let text: String
    let wasAutoBalanced: Bool
}

internal enum InputNormalizer {
    private static let superscriptMap: [Character: String] = [
        "⁰": "0", "¹": "1", "²": "2", "³": "3", "⁴": "4",
        "⁵": "5", "⁶": "6", "⁷": "7", "⁸": "8", "⁹": "9",
        "⁻": "-", "⁺": "+"
    ]

    static func normalize(_ raw: String) -> NormalizationResult {
        var s = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !s.isEmpty else { return NormalizationResult(text: "", wasAutoBalanced: false) }

        // Strip enclosing LaTeX math delimiters: $...$, $$...$$, \[...\], \(...\)
        s = stripMathDelimiters(s)

        // Normalize LaTeX commands & environments if any backslash is present
        if s.contains("\\") {
            s = normalizeLatex(s)
        }

        // Normalize Unicode symbols and superscripts
        s = normalizeUnicode(s)

        // Auto-balance unclosed brackets for mid-typing resilience
        let (balanced, didBalance) = autoBalance(s)

        return NormalizationResult(text: balanced, wasAutoBalanced: didBalance)
    }

    private static func stripMathDelimiters(_ input: String) -> String {
        var s = input
        if s.hasPrefix("$$") && s.hasSuffix("$$") && s.count >= 4 {
            s = String(s.dropFirst(2).dropLast(2))
        } else if s.hasPrefix("$") && s.hasSuffix("$") && s.count >= 2 {
            s = String(s.dropFirst().dropLast())
        } else if s.hasPrefix("\\[") && s.hasSuffix("\\]") && s.count >= 4 {
            s = String(s.dropFirst(2).dropLast(2))
        } else if s.hasPrefix("\\(") && s.hasSuffix("\\)") && s.count >= 4 {
            s = String(s.dropFirst(2).dropLast(2))
        }
        return s.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    private static func normalizeUnicode(_ input: String) -> String {
        var out = ""
        out.reserveCapacity(input.count + 8)
        let chars = Array(input)
        var i = 0

        while i < chars.count {
            let c = chars[i]

            // Handle consecutive Unicode superscripts like ² or ⁻¹ or ²³
            if let mapped = superscriptMap[c] {
                var expStr = mapped
                var j = i + 1
                while j < chars.count, let nextMapped = superscriptMap[chars[j]] {
                    expStr += nextMapped
                    j += 1
                }
                if expStr.count == 1 {
                    out += "^\(expStr)"
                } else {
                    out += "^(\(expStr))"
                }
                i = j
                continue
            }

            switch c {
            case "×", "·", "⋅", "∗":
                out += "*"
            case "÷":
                out += "/"
            case "−", "–", "—":
                out += "-"
            case "π":
                out += " pi "
            case "∞":
                out += " inf "
            case "√":
                out += "sqrt "
            case "∠":
                out += "@"
            case "°":
                out += "deg"
            case "Ω", "Ω":
                out += "Ohm"
            case "µ", "μ":
                // Treat as micro SI prefix 'u' if preceded by a digit OR followed by a unit symbol (e.g. "10 µF", "µH", "µΩ")
                let nextChar: Character? = (i + 1 < chars.count) ? chars[i + 1] : nil
                let isFollowedByUnit = nextChar.map { ch in
                    ch == "F" || ch == "H" || ch == "V" || ch == "A" || ch == "W" ||
                    ch == "S" || ch == "s" || ch == "m" || ch == "g" || ch == "L" ||
                    ch == "J" || ch == "N" || ch == "P" || ch == "O" || ch == "Ω" || ch == "Ω"
                } ?? false
                if (out.last?.isNumber == true) || isFollowedByUnit {
                    out += "u"
                } else {
                    out += "mu"
                }
            case "ω":
                out += "omega"
            case "θ":
                out += "theta"
            case "α":
                out += "alpha"
            case "β":
                out += "beta"
            case "γ":
                out += "gamma"
            case "δ":
                out += "delta"
            case "λ":
                out += "lambda"
            case "φ", "ϕ":
                out += "phi"
            case "σ":
                out += "sigma"
            case "τ":
                out += "tau"
            case "∫":
                out += "int "
            case "∑":
                out += "sum "
            case "→":
                out += "->"
            case "≈":
                out += "="
            case "≤":
                out += "<="
            case "≥":
                out += ">="
            case "≠":
                out += "!="
            case "∥":
                out += "||"
            case " ": // non-breaking space
                out += " "
            default:
                out.append(c)
            }
            i += 1
        }
        return out
    }

    private static func normalizeLatex(_ input: String) -> String {
        let chars = Array(input)
        var i = 0
        var out = ""
        out.reserveCapacity(chars.count)

        func skipSpaces() {
            while i < chars.count && chars[i].isWhitespace { i += 1 }
        }

        func readBraceGroup() -> String? {
            skipSpaces()
            guard i < chars.count else { return nil }
            if chars[i] == "{" {
                i += 1
                var depth = 1
                var content = ""
                while i < chars.count && depth > 0 {
                    let ch = chars[i]
                    if ch == "{" {
                        depth += 1
                        content.append(ch)
                    } else if ch == "}" {
                        depth -= 1
                        if depth > 0 { content.append(ch) }
                    } else {
                        content.append(ch)
                    }
                    i += 1
                }
                return normalizeLatex(content)
            } else {
                // Single token fallback (e.g. \int_0^\pi)
                if chars[i] == "\\" {
                    let start = i
                    i += 1
                    while i < chars.count && chars[i].isLetter { i += 1 }
                    return normalizeLatex(String(chars[start..<i]))
                }
                let ch = chars[i]
                i += 1
                return String(ch)
            }
        }

        func readBracketGroup() -> String? {
            skipSpaces()
            guard i < chars.count, chars[i] == "[" else { return nil }
            i += 1
            var depth = 1
            var content = ""
            while i < chars.count && depth > 0 {
                let ch = chars[i]
                if ch == "[" { depth += 1; content.append(ch) }
                else if ch == "]" { depth -= 1; if depth > 0 { content.append(ch) } }
                else { content.append(ch) }
                i += 1
            }
            return normalizeLatex(content)
        }

        var braceIsLaplaceStack: [Bool] = []
        while i < chars.count {
            let c = chars[i]
            if c == "\\" {
                i += 1
                if i >= chars.count { break }

                // Spacing commands \, \; \! \: \ 
                let next = chars[i]
                if next == "," || next == ";" || next == "!" || next == ":" || next == " " {
                    out += " "
                    i += 1
                    continue
                }
                if next == "{" || next == "}" {
                    out.append(next)
                    i += 1
                    continue
                }

                // Read command name
                var cmd = ""
                while i < chars.count && chars[i].isLetter {
                    cmd.append(chars[i])
                    i += 1
                }

                switch cmd {
                case "left", "right", "big", "Big", "bigg", "Bigg", "displaystyle":
                    break
                case "quad", "qquad":
                    out += " "
                case "cdot", "times", "ast":
                    out += " * "
                case "div":
                    out += " / "
                case "to", "rightarrow":
                    out += "->"
                case "parallel":
                    out += " || "
                case "angle":
                    out += "@"
                case "circ":
                    out += "deg"
                case "infty":
                    out += " inf "
                case "frac", "dfrac", "tfrac":
                    if let num = readBraceGroup(), let den = readBraceGroup() {
                        out += "((\(num))/(\(den)))"
                    }
                case "sqrt":
                    if let n = readBracketGroup(), let inner = readBraceGroup() {
                        out += "((\(inner))^(1/(\(n))))"
                    } else if let inner = readBraceGroup() {
                        out += "sqrt(\(inner))"
                    } else {
                        out += "sqrt"
                    }
                case "text", "mathrm", "operatorname", "mathbf", "mathit":
                    if let inner = readBraceGroup() {
                        out += inner
                    }
                case "int":
                    out += "int"
                    skipSpaces()
                    if i < chars.count && chars[i] == "_" {
                        i += 1
                        let lower = (readBraceGroup() ?? "").trimmingCharacters(in: .whitespaces)
                        skipSpaces()
                        var upper = ""
                        if i < chars.count && chars[i] == "^" {
                            i += 1
                            upper = (readBraceGroup() ?? "").trimmingCharacters(in: .whitespaces)
                        }
                        out += "_\(lower)^\(upper) "
                    } else {
                        out += " "
                    }
                case "sum":
                    out += "sum"
                    skipSpaces()
                    if i < chars.count && chars[i] == "_" {
                        i += 1
                        let lower = (readBraceGroup() ?? "").trimmingCharacters(in: .whitespaces)
                        skipSpaces()
                        var upper = ""
                        if i < chars.count && chars[i] == "^" {
                            i += 1
                            upper = (readBraceGroup() ?? "").trimmingCharacters(in: .whitespaces)
                        }
                        out += "_\(lower)^\(upper) "
                    } else {
                        out += " "
                    }
                case "lim":
                    out += "lim "
                    skipSpaces()
                    if i < chars.count && chars[i] == "_" {
                        i += 1
                        let sub = readBraceGroup() ?? ""
                        out += "\(sub) "
                    }
                case "begin":
                    if let env = readBraceGroup() {
                        let endToken = "\\end{\(env)}"
                        let rest = String(chars[i...])
                        if let range = rest.range(of: endToken) {
                            let body = String(rest[..<range.lowerBound])
                            let consumed = rest.distance(from: rest.startIndex, to: range.upperBound)
                            i += consumed
                            let matrixStr = parseLatexMatrix(body)
                            if env == "vmatrix" || env == "Vmatrix" {
                                out += "det(\(matrixStr))"
                            } else {
                                out += matrixStr
                            }
                        }
                    }
                case "log":
                    skipSpaces()
                    if i < chars.count && chars[i] == "_" {
                        i += 1
                        let base = (readBraceGroup() ?? "").trimmingCharacters(in: .whitespaces)
                        if !base.isEmpty && base.allSatisfy({ $0.isLetter || $0.isNumber }) {
                            out += " log_\(base)"
                            break
                        }
                    }
                    out += " log "
                case "pi", "omega", "theta", "alpha", "beta", "gamma", "delta", "epsilon",
                     "lambda", "mu", "phi", "sigma", "tau", "Omega", "Delta", "Theta", "Phi",
                     "sin", "cos", "tan", "csc", "sec", "cot",
                     "arcsin", "arccos", "arctan", "sinh", "cosh", "tanh",
                     "ln", "exp", "det", "gcd", "min", "max":
                    let mapped: String
                    switch cmd {
                    case "arcsin": mapped = "asin"
                    case "arccos": mapped = "acos"
                    case "arctan": mapped = "atan"
                    default: mapped = cmd
                    }
                    out += " \(mapped) "
                default:
                    out += cmd
                }
            } else if c == "{" {
                // Bare LaTeX group e.g. e^{-2t} -> e^(-2t)
                // Only keep braces when preceded by Laplace operator L or L^-1 (not inside an existing L{...} group)
                let trimmedOut = out.trimmingCharacters(in: .whitespaces)
                let isLaplaceOp = trimmedOut.hasSuffix("L^-1") || trimmedOut.hasSuffix("L^(-1)") ||
                    (trimmedOut.hasSuffix("L") && {
                        let beforeL = trimmedOut.dropLast()
                        return beforeL.isEmpty || !(beforeL.last!.isLetter || beforeL.last!.isNumber || beforeL.last == "_")
                    }())
                if isLaplaceOp {
                    braceIsLaplaceStack.append(true)
                    out.append(c)
                    i += 1
                } else {
                    braceIsLaplaceStack.append(false)
                    out.append("(")
                    i += 1
                }
            } else if c == "}" {
                // Match each closing brace to its corresponding opener on the stack
                if let isLaplace = braceIsLaplaceStack.popLast() {
                    out.append(isLaplace ? "}" : ")")
                } else {
                    out.append("}")
                }
                i += 1
            } else {
                out.append(c)
                i += 1
            }
        }
        return out
    }

    private static func parseLatexMatrix(_ body: String) -> String {
        let rows = body.components(separatedBy: "\\\\")
            .map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }
            .filter { !$0.isEmpty }
        let parsedRows = rows.map { row -> String in
            let cols = row.components(separatedBy: "&")
                .map { normalizeLatex($0.trimmingCharacters(in: .whitespacesAndNewlines)) }
            return "[" + cols.joined(separator: ", ") + "]"
        }
        return "[" + parsedRows.joined(separator: ", ") + "]"
    }

    private static func autoBalance(_ input: String) -> (String, Bool) {
        var stack: [Character] = []
        var out = input

        for ch in input {
            switch ch {
            case "(": stack.append(")")
            case "[": stack.append("]")
            case "{": stack.append("}")
            case ")", "]", "}":
                if let top = stack.last, top == ch {
                    stack.removeLast()
                }
            default:
                break
            }
        }

        if stack.isEmpty {
            return (out, false)
        }

        while let closer = stack.popLast() {
            out.append(closer)
        }
        return (out, true)
    }
}
