import Foundation

internal enum CanonicalEmitter {
    static func emit(_ expr: Expr, options: ParserOptions) -> String {
        switch expr {
        case .number(let raw, let value, let siPrefix):
            if siPrefix != nil {
                return formatCanonicalDouble(value)
            }
            if raw.hasPrefix("0x") || raw.hasPrefix("0X") || raw.hasPrefix("0b") || raw.hasPrefix("0B") || raw.hasPrefix("0o") || raw.hasPrefix("0O") {
                // Preserve exact radix literal so the C++ engine parses arbitrary-precision integers safely
                return raw
            }
            return raw

        case .variable(let name):
            return name

        case .constant(let name):
            return name

        case .unary(let op, let inner):
            let s = emit(inner, options: options)
            switch op {
            case .negate:
                if needsParensForUnary(inner) {
                    return "-(\(s))"
                }
                return "-\(s)"
            case .plus:
                return s
            case .factorial:
                return "factorial(\(s))"
            case .degree:
                return "(\(s)*pi/180)"
            }

        case .binary(let op, let lhs, let rhs):
            if op == .polar {
                let magStr = emitWrappedIfNeeded(lhs, parentPrec: 4, isRight: false, options: options)
                let angStr: String
                if case .unary(.degree, let degInner) = rhs {
                    angStr = "(\(emit(degInner, options: options))*pi/180)"
                } else if options.angleMode == .deg {
                    angStr = "(\(emit(rhs, options: options))*pi/180)"
                } else {
                    angStr = emit(rhs, options: options)
                }
                let u = options.imagUnit.rawValue
                return "(\(magStr)*(cos(\(angStr)) + \(u)*sin(\(angStr))))"
            }

            let prec = precedence(of: op)
            let lStr = emitWrappedIfNeeded(lhs, parentPrec: prec, isRight: false, options: options)
            let rStr = emitWrappedIfNeeded(rhs, parentPrec: prec, isRight: true, options: options)

            switch op {
            case .add: return "\(lStr) + \(rStr)"
            case .subtract: return "\(lStr) - \(rStr)"
            case .multiply: return "\(lStr)*\(rStr)"
            case .divide: return "\(lStr)/\(rStr)"
            case .modulo: return "\(lStr) % \(rStr)"
            case .power: return "\(lStr)^\(rStr)"
            case .parallel: return "(\(lStr) || \(rStr))"
            case .equal: return "\(lStr) = \(rStr)"
            case .comma: return "\(lStr), \(rStr)"
            case .polar: return ""
            }

        case .call(let name, let args):
            let argStrs = args.map { emit($0, options: options) }
            return "\(name)(\(argStrs.joined(separator: ", ")))"

        case .matrix(let rows):
            let rowStrs = rows.map { row in
                "[" + row.map { emit($0, options: options) }.joined(separator: ", ") + "]"
            }
            return "[" + rowStrs.joined(separator: ", ") + "]"

        case .vector(let items):
            return "[" + items.map { emit($0, options: options) }.joined(separator: ", ") + "]"

        case .unit(let inner, _):
            return emit(inner, options: options)
        }
    }

    private static func formatCanonicalDouble(_ value: Double) -> String {
        if value == floor(value) && abs(value) < 1e15 {
            return String(format: "%.0f", value)
        }
        return String(format: "%.12g", value)
    }

    private static func precedence(of op: BinaryOp) -> Int {
        switch op {
        case .comma: return 0
        case .equal: return 1
        case .add, .subtract: return 2
        case .parallel: return 3
        case .multiply, .divide, .modulo: return 4
        case .polar: return 5
        case .power: return 6
        }
    }

    private static func emitWrappedIfNeeded(_ expr: Expr, parentPrec: Int, isRight: Bool, options: ParserOptions) -> String {
        let s = emit(expr, options: options)
        switch expr {
        case .binary(let childOp, _, _):
            let childPrec = precedence(of: childOp)
            if childPrec < parentPrec {
                return "(\(s))"
            }
            if !isRight && childOp == .power && parentPrec == 6 {
                return "(\(s))"
            }
            if isRight && childPrec == parentPrec && (childOp == .subtract || childOp == .divide || childOp == .modulo || childOp == .add || childOp == .multiply) {
                if parentPrec == 2 || parentPrec == 4 {
                    return "(\(s))"
                }
            }
            return s
        case .unary(.negate, _):
            if parentPrec >= 6 { // e.g. (-x)^2 or x^(-2)
                return "(\(s))"
            }
            return s
        default:
            return s
        }
    }

    private static func needsParensForUnary(_ expr: Expr) -> Bool {
        if case .binary(let op, _, _) = expr {
            return op == .add || op == .subtract || op == .equal
        }
        return false
    }
}

internal enum LatexEmitter {
    private static let latexGreek: [String: String] = [
        "pi": "\\pi",
        "omega": "\\omega",
        "w": "\\omega",
        "theta": "\\theta",
        "alpha": "\\alpha",
        "beta": "\\beta",
        "gamma": "\\gamma",
        "delta": "\\delta",
        "epsilon": "\\epsilon",
        "zeta": "\\zeta",
        "eta": "\\eta",
        "lambda": "\\lambda",
        "mu": "\\mu",
        "nu": "\\nu",
        "xi": "\\xi",
        "rho": "\\rho",
        "sigma": "\\sigma",
        "tau": "\\tau",
        "phi": "\\phi",
        "chi": "\\chi",
        "psi": "\\psi",
        "Delta": "\\Delta",
        "Gamma": "\\Gamma",
        "Lambda": "\\Lambda",
        "Omega": "\\Omega",
        "Phi": "\\Phi",
        "Psi": "\\Psi",
        "Sigma": "\\Sigma",
        "Theta": "\\Theta",
        "inf": "\\infty",
        "infinity": "\\infty"
    ]

    private static let latexStandardFunctions: Set<String> = [
        "sin", "cos", "tan", "csc", "sec", "cot",
        "sinh", "cosh", "tanh", "ln", "log", "exp", "det", "gcd", "min", "max"
    ]

    static func emit(_ expr: Expr) -> String {
        switch expr {
        case .number(let raw, _, let siPrefix):
            if let si = siPrefix {
                let displayPrefix = si == "u" ? "\\mu" : "\\text{\(si)}"
                return "\(raw)\\,\(displayPrefix)"
            }
            return raw

        case .variable(let name):
            if let g = latexGreek[name] { return g }
            // Subscript formatting: R1 -> R_{1}, V_in -> V_{\text{in}}
            if let idx = name.firstIndex(of: "_") {
                let base = String(name[..<idx])
                let sub = String(name[name.index(after: idx)...]).replacingOccurrences(of: "_", with: "\\_")
                return "\(base)_{\(sub)}"
            }
            if name.count >= 2, let first = name.first, first.isLetter, name.dropFirst().allSatisfy({ $0.isNumber }) {
                return "\(first)_{\(name.dropFirst())}"
            }
            return name

        case .constant(let name):
            return latexGreek[name] ?? name

        case .unary(let op, let inner):
            let s = emit(inner)
            switch op {
            case .negate:
                if case .binary(let bop, _, _) = inner, bop == .add || bop == .subtract {
                    return "-(\(s))"
                }
                return "-\(s)"
            case .plus:
                return s
            case .factorial:
                if case .binary = inner { return "(\(s))!" }
                return "\(s)!"
            case .degree:
                return "\(s)^{\\circ}"
            }

        case .binary(let op, let lhs, let rhs):
            switch op {
            case .add:
                return "\(emit(lhs)) + \(emit(rhs))"
            case .subtract:
                let r = emit(rhs)
                if case .binary(let rop, _, _) = rhs, rop == .add || rop == .subtract {
                    return "\(emit(lhs)) - (\(r))"
                }
                return "\(emit(lhs)) - \(r)"
            case .divide:
                return "\\frac{\(emit(lhs))}{\(emit(rhs))}"
            case .modulo:
                return "\(emit(lhs)) \\bmod \(emit(rhs))"
            case .multiply:
                return emitMultiply(lhs, rhs)
            case .power:
                // Special nice rendering: (sin(x))^2 -> \sin^{2}(x)
                if case .call(let fn, let args) = lhs, args.count == 1, latexStandardFunctions.contains(fn) {
                    return "\\\(fn)^{\(emit(rhs))}(\(emit(args[0])))"
                }
                let baseStr: String
                switch lhs {
                case .binary, .unary:
                    baseStr = "(\(emit(lhs)))"
                default:
                    baseStr = emit(lhs)
                }
                return "\(baseStr)^{\(emit(rhs))}"
            case .parallel:
                return "\(emit(lhs)) \\parallel \(emit(rhs))"
            case .polar:
                return "\(emit(lhs)) \\angle \(emit(rhs))"
            case .equal:
                return "\(emit(lhs)) = \(emit(rhs))"
            case .comma:
                return "\(emit(lhs)),\\; \(emit(rhs))"
            }

        case .call(let name, let args):
            if name == "sqrt", args.count == 1 {
                return "\\sqrt{\(emit(args[0]))}"
            }
            if name == "cbrt", args.count == 1 {
                return "\\sqrt[3]{\(emit(args[0]))}"
            }
            if name == "abs", args.count == 1 {
                return "\\left|\(emit(args[0]))\\right|"
            }
            if name == "log", args.count == 2 {
                return "\\log_{\(emit(args[1]))}\\left(\(emit(args[0]))\\right)"
            }
            if name == "log2", args.count == 1 {
                return "\\log_{2}\\left(\(emit(args[0]))\\right)"
            }
            if name == "log10", args.count == 1 {
                return "\\log_{10}\\left(\(emit(args[0]))\\right)"
            }
            let argList = args.map { emit($0) }.joined(separator: ", ")
            if latexStandardFunctions.contains(name) {
                return "\\\(name)(\(argList))"
            }
            switch name {
            case "asin": return "\\arcsin(\(argList))"
            case "acos": return "\\arccos(\(argList))"
            case "atan": return "\\arctan(\(argList))"
            default:
                return "\\operatorname{\(name)}(\(argList))"
            }

        case .matrix(let rows):
            let body = rows.map { row in
                row.map { emit($0) }.joined(separator: " & ")
            }.joined(separator: " \\\\ ")
            return "\\begin{bmatrix} \(body) \\end{bmatrix}"

        case .vector(let items):
            let body = items.map { emit($0) }.joined(separator: ", ")
            return "\\left[\(body)\\right]"

        case .unit(let inner, let u):
            let uLatex = (u == "Ohm" || u == "ohm") ? "\\Omega" : "\\text{\(u)}"
            return "\(emit(inner))\\,\(uLatex)"
        }
    }

    private static func emitMultiply(_ lhs: Expr, _ rhs: Expr) -> String {
        let lStr = wrapIfAddSub(lhs)
        let rStr = wrapIfAddSub(rhs)

        // Omit \cdot when multiplying number * variable/constant/call/paren, or variable * variable
        let omitDot: Bool
        switch (lhs, rhs) {
        case (.number, .variable), (.number, .constant), (.number, .call), (.number, .binary(.power, _, _)):
            omitDot = true
        case (.constant, .variable), (.variable, .variable), (.variable, .call), (.variable, .constant):
            omitDot = true
        case (_, .binary(.add, _, _)), (_, .binary(.subtract, _, _)):
            omitDot = true
        case (.binary(.add, _, _), _), (.binary(.subtract, _, _), _):
            omitDot = true
        default:
            omitDot = false
        }

        if omitDot {
            return "\(lStr) \(rStr)"
        }
        return "\(lStr) \\cdot \(rStr)"
    }

    private static func wrapIfAddSub(_ expr: Expr) -> String {
        let s = emit(expr)
        if case .binary(let op, _, _) = expr, op == .add || op == .subtract {
            return "(\(s))"
        }
        return s
    }
}
