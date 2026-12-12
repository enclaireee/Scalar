import Foundation

internal struct RecursiveDescentParser {
    private let tokens: [Token]
    private var pos: Int = 0
    private let options: ParserOptions

    private static let singleArgBareFunctions: Set<String> = [
        "sin", "cos", "tan", "csc", "sec", "cot",
        "asin", "acos", "atan", "acsc", "asec", "acot",
        "arcsin", "arccos", "arctan",
        "sinh", "cosh", "tanh", "asinh", "acosh", "atanh",
        "ln", "log", "log10", "log2", "exp", "sqrt", "cbrt", "abs"
    ]

    private static let inverseTrigMap: [String: String] = [
        "sin": "asin",
        "cos": "acos",
        "tan": "atan",
        "csc": "acsc",
        "sec": "asec",
        "cot": "acot",
        "sinh": "asinh",
        "cosh": "acosh",
        "tanh": "atanh"
    ]

    init(tokens: [Token], options: ParserOptions) {
        self.tokens = tokens
        self.options = options
    }

    private var current: Token {
        pos < tokens.count ? tokens[pos] : Token(kind: .eof, precededBySpace: false)
    }

    private func peek(_ offset: Int = 1) -> Token {
        let idx = pos + offset
        return idx < tokens.count ? tokens[idx] : Token(kind: .eof, precededBySpace: false)
    }

    @discardableResult
    private mutating func advance() -> Token {
        let tok = current
        if pos < tokens.count { pos += 1 }
        return tok
    }

    mutating func parseExpressionList() -> [Expr] {
        var list: [Expr] = []
        guard current.kind != .eof else { return list }
        list.append(parseEquation())
        while current.kind == .comma {
            advance()
            if current.kind == .eof { break }
            list.append(parseEquation())
        }
        return list
    }

    mutating func parseSingleExpression() -> Expr {
        let expr = parseEquation()
        return expr
    }

    private mutating func parseEquation() -> Expr {
        var lhs = parseAdditive()
        while current.kind == .equal {
            advance()
            if current.kind == .eof { break }
            let rhs = parseAdditive()
            lhs = .binary(.equal, lhs, rhs)
        }
        return lhs
    }

    private mutating func parseAdditive() -> Expr {
        var lhs = parseParallel()
        while true {
            switch current.kind {
            case .plus:
                advance()
                if isExpressionEnd(current.kind) { return lhs }
                let rhs = parseParallel()
                lhs = .binary(.add, lhs, rhs)
            case .minus:
                advance()
                if isExpressionEnd(current.kind) { return lhs }
                let rhs = parseParallel()
                lhs = .binary(.subtract, lhs, rhs)
            default:
                return lhs
            }
        }
    }

    private mutating func parseParallel() -> Expr {
        var lhs = parseMultiplicative()
        while current.kind == .parallel {
            advance()
            if isExpressionEnd(current.kind) { return lhs }
            let rhs = parseMultiplicative()
            lhs = .binary(.parallel, lhs, rhs)
        }
        return lhs
    }

    private mutating func parseMultiplicative() -> Expr {
        var lhs = parsePolar()
        while true {
            switch current.kind {
            case .star:
                advance()
                if isExpressionEnd(current.kind) { return lhs }
                let rhs = parsePolar()
                lhs = .binary(.multiply, lhs, rhs)
            case .slash:
                advance()
                if isExpressionEnd(current.kind) { return lhs }
                let rhs = parsePolar()
                lhs = .binary(.divide, lhs, rhs)
            case .percent:
                advance()
                if isExpressionEnd(current.kind) { return lhs }
                let rhs = parsePolar()
                lhs = .binary(.modulo, lhs, rhs)
            default:
                if canStartImplicitMultiplication(current.kind) {
                    let rhs = parsePolar()
                    lhs = .binary(.multiply, lhs, rhs)
                } else {
                    return lhs
                }
            }
        }
    }

    private mutating func parsePolar() -> Expr {
        var lhs = parseUnary()
        while current.kind == .at {
            advance()
            if isExpressionEnd(current.kind) { return lhs }
            let rhs = parseUnary()
            lhs = .binary(.polar, lhs, rhs)
        }
        return lhs
    }

    private mutating func parseUnary() -> Expr {
        switch current.kind {
        case .minus:
            advance()
            if isExpressionEnd(current.kind) { return .number(raw: "0", value: 0, siPrefix: nil) }
            let operand = parseUnary()
            return .unary(.negate, operand)
        case .plus:
            advance()
            if isExpressionEnd(current.kind) { return .number(raw: "0", value: 0, siPrefix: nil) }
            return parseUnary()
        default:
            return parsePower()
        }
    }

    private mutating func parsePower() -> Expr {
        let base = parsePostfix()
        if current.kind == .caret {
            advance()
            if isExpressionEnd(current.kind) { return base }
            let exponent = parseExponent()
            return .binary(.power, base, exponent)
        }
        return base
    }

    /// Parses the RHS of `^`. Handles `e^-2t` -> `e^(-2*t)` when tokens are tightly juxtaposed.
    private mutating func parseExponent() -> Expr {
        var isNeg = false
        if current.kind == .minus {
            isNeg = true
            advance()
        } else if current.kind == .plus {
            advance()
        }

        var expr = parsePostfix()
        // If tightly juxtaposed without spaces (e.g. e^-2t, e^-jw), bind them into the exponent!
        while !current.precededBySpace && canStartImplicitMultiplication(current.kind) {
            let nextFactor = parsePostfix()
            expr = .binary(.multiply, expr, nextFactor)
        }
        if current.kind == .caret {
            advance()
            let rhs = parseExponent()
            expr = .binary(.power, expr, rhs)
        }
        return isNeg ? .unary(.negate, expr) : expr
    }

    private mutating func parsePostfix() -> Expr {
        var expr = parsePrimary()
        while true {
            if current.kind == .bang {
                advance()
                expr = .unary(.factorial, expr)
            } else if case .ident("deg") = current.kind {
                advance()
                expr = .unary(.degree, expr)
            } else if case .unit(let u) = current.kind {
                advance()
                expr = .unit(expr, unit: u)
            } else {
                break
            }
        }
        return expr
    }

    private mutating func parsePrimary() -> Expr {
        switch current.kind {
        case .number(let raw, let val, let si):
            advance()
            return .number(raw: raw, value: val, siPrefix: si)

        case .ident(let rawName):
            advance()
            let lower = rawName.lowercased()

            // Constants
            if lower == "pi" { return .constant("pi") }
            if lower == "inf" || lower == "infinity" { return .constant("inf") }
            if rawName == "e" && !options.knownVariables.contains("e") { return .constant("e") }
            if rawName == options.imagUnit.rawValue && !options.knownVariables.contains(rawName) {
                return .constant(options.imagUnit.rawValue)
            }

            // Subscripted base logarithm: log_2(8), log_10(100), log_3(27), log_b(x), log_2 8
            if lower.hasPrefix("log_") && rawName.count > 4 && !options.knownFunctions.contains(rawName) {
                let baseRaw = String(rawName.dropFirst(4))

                // Optional power notation: log_2^2(8) -> (log2(8))^2
                var powerExp: Expr? = nil
                if current.kind == .caret {
                    advance()
                    powerExp = parseSimpleExponent()
                }

                let arg: Expr?
                if current.kind == .lParen {
                    arg = parseCallArguments().first
                } else if canStartBareArg(current.kind) {
                    arg = parseBareFunctionArg()
                } else {
                    arg = nil
                }

                if let arg {
                    let callExpr: Expr
                    if baseRaw == "2" {
                        callExpr = .call(name: "log2", args: [arg])
                    } else if baseRaw == "10" {
                        callExpr = .call(name: "log10", args: [arg])
                    } else {
                        let baseExpr: Expr
                        if let num = Double(baseRaw) {
                            baseExpr = .number(raw: baseRaw, value: num, siPrefix: nil)
                        } else if baseRaw == "e" {
                            baseExpr = .constant("e")
                        } else if baseRaw.lowercased() == "pi" {
                            baseExpr = .constant("pi")
                        } else {
                            baseExpr = .variable(baseRaw)
                        }
                        callExpr = .call(name: "log", args: [arg, baseExpr])
                    }
                    if let exp = powerExp {
                        return .binary(.power, callExpr, exp)
                    }
                    return callExpr
                } else if let exp = powerExp {
                    return .binary(.power, .variable(rawName), exp)
                }
            }

            // Canonicalize inverse trig aliases
            let fnName: String
            switch lower {
            case "arcsin": fnName = "asin"
            case "arccos": fnName = "acos"
            case "arctan": fnName = "atan"
            default: fnName = Lexer.knownFunctions.contains(lower) ? lower : rawName
            }

            // Check trig/function power notation: sin^2(x) -> (sin(x))^2, sin^-1(x) -> asin(x)
            if Self.singleArgBareFunctions.contains(fnName), current.kind == .caret {
                advance() // consume '^'
                let expExpr = parseSimpleExponent()
                let arg: Expr
                if current.kind == .lParen {
                    arg = parseParenthesizedArg()
                } else {
                    arg = parseBareFunctionArg()
                }

                // Check for inverse trig: sin^-1(x) -> asin(x)
                if isNegativeOne(expExpr), let invFn = Self.inverseTrigMap[fnName] {
                    return .call(name: invFn, args: [arg])
                }
                return .binary(.power, .call(name: fnName, args: [arg]), expExpr)
            }

            // Explicit parenthesized call: fn(a, b) or user function f(x)
            if current.kind == .lParen && (Lexer.knownFunctions.contains(lower) || options.knownFunctions.contains(rawName) || !current.precededBySpace) {
                // Distinguish f(x) vs x(x+1):
                // If it's a user-defined function, always a call.
                if options.knownFunctions.contains(rawName) {
                    let args = parseCallArguments()
                    return .call(name: rawName, args: args)
                }
                // If it's a known function, always a call.
                // If it's a single letter like 'f', 'g', 'h', 'H', 'G', 'Z', 'Y', 'V', 'I' followed immediately by '(' with no space, check if it's likely a function call vs implicit mult!
                // Wait: in `3(x+1)` LHS is number; in `x(x+1)` x is a variable; in `H(s)` H is a transfer function!
                if Lexer.knownFunctions.contains(lower) {
                    let args = parseCallArguments()
                    return .call(name: fnName, args: args)
                }
                if !current.precededBySpace && isLikelyFunctionName(rawName) {
                    let args = parseCallArguments()
                    return .call(name: rawName, args: args)
                }
            }

            // Bare function call without parens: sin x, cos 2x, ln x^2, sqrt 2
            if Self.singleArgBareFunctions.contains(fnName), canStartBareArg(current.kind) {
                let arg = parseBareFunctionArg()
                return .call(name: fnName, args: [arg])
            }

            return .variable(rawName)

        case .lParen:
            advance()
            if current.kind == .rParen {
                advance()
                return .number(raw: "0", value: 0, siPrefix: nil)
            }
            let inner = parseEquation()
            if current.kind == .rParen {
                advance()
            }
            return inner

        case .lBracket:
            return parseBracketLiteral()

        case .lBrace:
            advance()
            let inner = parseEquation()
            if current.kind == .rBrace { advance() }
            return inner

        default:
            advance()
            return .number(raw: "0", value: 0, siPrefix: nil)
        }
    }

    /// Parses a simple exponent for trig powers like `sin^2(x)` or `sin^-1(x)` or `sin^(-1)(x)` without consuming `(x)`.
    private mutating func parseSimpleExponent() -> Expr {
        var isNeg = false
        if current.kind == .minus {
            isNeg = true
            advance()
        } else if current.kind == .plus {
            advance()
        }
        let atom = parsePrimary()
        return isNeg ? .unary(.negate, atom) : atom
    }

    private mutating func parseParenthesizedArg() -> Expr {
        guard current.kind == .lParen else { return parseBareFunctionArg() }
        advance()
        let inner = parseEquation()
        if current.kind == .rParen { advance() }
        return inner
    }

    private mutating func parseCallArguments() -> [Expr] {
        guard current.kind == .lParen else { return [] }
        advance()
        var args: [Expr] = []
        if current.kind != .rParen && current.kind != .eof {
            args.append(parseEquation())
            while current.kind == .comma {
                advance()
                if current.kind == .rParen || current.kind == .eof { break }
                args.append(parseEquation())
            }
        }
        if current.kind == .rParen { advance() }
        return args
    }

    /// Parses a bare function argument like `sin x`, `cos 2x`, `ln x^2`, `sqrt 2`, `sin -x`, `sin pi/2`.
    private mutating func parseBareFunctionArg() -> Expr {
        var lhs = parseUnary()
        while true {
            if current.kind == .slash && !current.precededBySpace {
                advance()
                let rhs = parseUnary()
                lhs = .binary(.divide, lhs, rhs)
            } else if canStartImplicitMultiplication(current.kind) && !isStandaloneFunction(current.kind) {
                let rhs = parsePower()
                lhs = .binary(.multiply, lhs, rhs)
            } else {
                break
            }
        }
        return lhs
    }

    private mutating func parseBracketLiteral() -> Expr {
        advance() // consume '['
        if current.kind == .rBracket {
            advance()
            return .vector([])
        }

        var items: [Expr] = []
        items.append(parseEquation())
        while current.kind == .comma {
            advance()
            if current.kind == .rBracket || current.kind == .eof { break }
            items.append(parseEquation())
        }
        if current.kind == .rBracket { advance() }

        // Check if this is a 2D matrix: every item is a .vector
        if !items.isEmpty && items.allSatisfy({ if case .vector = $0 { return true }; return false }) {
            let rows: [[Expr]] = items.compactMap { item in
                if case .vector(let row) = item { return row }
                return nil
            }
            return .matrix(rows)
        }

        return .vector(items)
    }

    private func isNegativeOne(_ expr: Expr) -> Bool {
        switch expr {
        case .unary(.negate, .number(_, let v, nil)):
            return v == 1.0
        case .number(_, let v, nil):
            return v == -1.0
        default:
            return false
        }
    }

    private func isLikelyFunctionName(_ name: String) -> Bool {
        if options.knownVariables.contains(name) && !options.knownFunctions.contains(name) {
            return false
        }
        // Common math/EE function names (NOT x, y, z, t, s, a, b, c, R, C, L which are usually variables in implicit mult like x(x+1))
        let fnNames: Set<String> = ["f", "g", "h", "H", "G", "F", "T", "Z", "Y", "V", "I", "P", "X", "u", "v"]
        if fnNames.contains(name) { return true }
        return name.count >= 2 && !Lexer.knownConstants.contains(name.lowercased())
    }

    private func canStartImplicitMultiplication(_ kind: TokenKind) -> Bool {
        switch kind {
        case .number, .ident, .lParen, .lBracket:
            if case .ident("deg") = kind { return false }
            return true
        default:
            return false
        }
    }

    private func canStartBareArg(_ kind: TokenKind) -> Bool {
        switch kind {
        case .number, .ident, .minus, .plus, .lParen:
            if case .ident("deg") = kind { return false }
            return true
        default:
            return false
        }
    }

    private func isStandaloneFunction(_ kind: TokenKind) -> Bool {
        if case .ident(let s) = kind {
            return Self.singleArgBareFunctions.contains(s.lowercased())
        }
        return false
    }

    private func isExpressionEnd(_ kind: TokenKind) -> Bool {
        switch kind {
        case .eof, .rParen, .rBracket, .rBrace, .comma, .equal:
            return true
        default:
            return false
        }
    }
}
