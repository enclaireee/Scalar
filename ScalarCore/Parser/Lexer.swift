import Foundation

internal enum TokenKind: Equatable, Sendable {
    case number(raw: String, value: Double, siPrefix: String?)
    case ident(String)
    case unit(String)
    case plus
    case minus
    case star
    case slash
    case percent         // %
    case caret
    case parallel        // || or //
    case at              // @ (polar angle)
    case equal           // =
    case comma           // ,
    case bang            // !
    case arrow           // ->
    case lParen          // (
    case rParen          // )
    case lBracket        // [
    case rBracket        // ]
    case lBrace          // {
    case rBrace          // }
    case eof
}

internal struct Token: Equatable, Sendable {
    let kind: TokenKind
    let precededBySpace: Bool
}

internal enum Lexer {
    static let siMultipliers: [Character: Double] = [
        "f": 1e-15,
        "p": 1e-12,
        "n": 1e-9,
        "u": 1e-6,
        "m": 1e-3,
        "k": 1e3,
        "M": 1e6,
        "G": 1e9,
        "T": 1e12,
        "P": 1e15
    ]

    static let knownFunctions: Set<String> = [
        "sin", "cos", "tan", "csc", "sec", "cot",
        "asin", "acos", "atan", "atan2", "acsc", "asec", "acot",
        "arcsin", "arccos", "arctan",
        "sinh", "cosh", "tanh", "asinh", "acosh", "atanh",
        "ln", "log", "log10", "log2", "exp", "sqrt", "cbrt",
        "abs", "floor", "ceil", "round", "sign", "sgn",
        "real", "re", "imag", "im", "conj", "arg", "angle", "phase",
        "db", "db10", "db20",
        "det", "inv", "rref", "eigen", "eig", "eigenvalues", "trace", "tr", "transpose", "rank",
        "solve", "nsolve", "diff", "integrate", "int", "limit", "lim", "sum", "prod",
        "taylor", "series", "laplace", "ilaplace",
        "factor", "expand", "simplify", "partfrac", "apart",
        "gcd", "lcm", "mod", "nCr", "nPr", "factorial", "min", "max",
        "polar", "rect", "bode", "polezero", "plot"
    ]

    private static let bareFuncNumberPrefixes: [String] = [
        "asinh", "acosh", "atanh",
        "asin", "acos", "atan",
        "sinh", "cosh", "tanh",
        "sqrt", "cbrt",
        "sin", "cos", "tan",
        "exp", "log", "abs", "ln"
    ]

    static let knownConstants: Set<String> = [
        "pi", "inf", "infinity", "tau", "phi", "ans", "true", "false"
    ]

    static let greekLetters: Set<String> = [
        "alpha", "beta", "gamma", "delta", "epsilon", "zeta", "eta", "theta",
        "iota", "kappa", "lambda", "mu", "nu", "xi", "rho", "sigma", "tau",
        "upsilon", "phi", "chi", "psi", "omega",
        "Delta", "Gamma", "Lambda", "Omega", "Phi", "Psi", "Sigma", "Theta"
    ]

    static let eeBaseUnits: Set<String> = [
        "Ohm", "ohm", "Ohms", "ohms",
        "Hz", "hz",
        "V", "A", "W", "F", "H", "S", "C", "J", "N", "Pa", "T", "Wb",
        "s", "sec", "ms", "us", "ns", "min", "hr", "h",
        "m", "km", "cm", "mm", "mi", "ft", "in", "yd",
        "g", "kg", "mg", "lb", "oz",
        "L", "mL", "dB", "dBm", "rad", "deg"
    ]

    // Prefixed EE units like kOhm, MOhm, uF, nF, pF, mH, uH, nH, kHz, MHz, GHz, mV, uV, kV, mA, uA, nA, mW, kW, MW
    static func parsePrefixedEEUnit(_ word: String) -> (siPrefix: Character, multiplier: Double, baseUnit: String)? {
        guard word.count >= 2, let first = word.first, let mult = siMultipliers[first] else {
            return nil
        }
        let rest = String(word.dropFirst())
        let allowedBases: Set<String> = [
            "Ohm", "ohm", "Ohms", "ohms", "Hz", "hz",
            "V", "A", "W", "F", "H", "S", "s", "m", "g", "L", "J", "N", "Pa", "B", "b"
        ]
        if allowedBases.contains(rest) {
            return (first, mult, rest)
        }
        return nil
    }

    static func tokenize(_ input: String, options: ParserOptions) -> [Token] {
        let chars = Array(input)
        var i = 0
        var tokens: [Token] = []
        tokens.reserveCapacity(input.count / 2 + 4)

        while i < chars.count {
            var sawSpace = false
            while i < chars.count && chars[i].isWhitespace {
                sawSpace = true
                i += 1
            }
            guard i < chars.count else { break }

            let c = chars[i]

            // Numbers: hex 0x..., bin 0b..., oct 0o..., decimal / scientific
            if c.isNumber || (c == "." && i + 1 < chars.count && chars[i + 1].isNumber) {
                let start = i
                if c == "0" && i + 1 < chars.count {
                    let next = chars[i + 1]
                    if next == "x" || next == "X" {
                        i += 2
                        while i < chars.count && chars[i].isHexDigit { i += 1 }
                        let raw = String(chars[start..<i])
                        let val = Double(UInt64(raw.dropFirst(2), radix: 16) ?? 0)
                        tokens.append(Token(kind: .number(raw: raw, value: val, siPrefix: nil), precededBySpace: sawSpace))
                        continue
                    } else if next == "b" || next == "B" {
                        i += 2
                        while i < chars.count && (chars[i] == "0" || chars[i] == "1") { i += 1 }
                        let raw = String(chars[start..<i])
                        let val = Double(UInt64(raw.dropFirst(2), radix: 2) ?? 0)
                        tokens.append(Token(kind: .number(raw: raw, value: val, siPrefix: nil), precededBySpace: sawSpace))
                        continue
                    } else if next == "o" || next == "O" {
                        i += 2
                        while i < chars.count && (chars[i] >= "0" && chars[i] <= "7") { i += 1 }
                        let raw = String(chars[start..<i])
                        let val = Double(UInt64(raw.dropFirst(2), radix: 8) ?? 0)
                        tokens.append(Token(kind: .number(raw: raw, value: val, siPrefix: nil), precededBySpace: sawSpace))
                        continue
                    }
                }

                // Decimal digits
                while i < chars.count && chars[i].isNumber { i += 1 }
                if i < chars.count && chars[i] == "." {
                    i += 1
                    while i < chars.count && chars[i].isNumber { i += 1 }
                }

                // Scientific notation e.g. 1.5e-3 or 2E6
                if i < chars.count && (chars[i] == "e" || chars[i] == "E") {
                    let expPos = i
                    var j = i + 1
                    if j < chars.count && (chars[j] == "+" || chars[j] == "-") {
                        j += 1
                    }
                    let digitStart = j
                    while j < chars.count && chars[j].isNumber { j += 1 }
                    if j > digitStart {
                        i = j
                    } else {
                        i = expPos
                    }
                }

                let numStr = String(chars[start..<i])
                let baseVal = Double(numStr) ?? 0.0

                // Check for directly attached SI prefix (no space) when enableSIPrefixes is true
                var siPrefix: String? = nil
                var finalVal = baseVal

                if options.enableSIPrefixes && i < chars.count && chars[i].isLetter {
                    // Peek full following word
                    var wEnd = i
                    while wEnd < chars.count && (chars[wEnd].isLetter) { wEnd += 1 }
                    let word = String(chars[i..<wEnd])

                    if word.count == 1,
                       let ch = word.first,
                       let mult = siMultipliers[ch],
                       !options.knownVariables.contains(word) {
                        // Single SI prefix letter directly attached to number: 4.7k, 100n, 22p, 10u, 2.4G, 50m
                        siPrefix = word
                        finalVal = baseVal * mult
                        i = wEnd
                    } else if let prefixedUnit = parsePrefixedEEUnit(word) {
                        // e.g. 4.7kOhm, 10uF, 100nH, 2.4GHz, 50mV
                        siPrefix = String(prefixedUnit.siPrefix)
                        finalVal = baseVal * prefixedUnit.multiplier
                        i = wEnd
                        tokens.append(Token(kind: .number(raw: numStr, value: finalVal, siPrefix: siPrefix), precededBySpace: sawSpace))
                        tokens.append(Token(kind: .unit(prefixedUnit.baseUnit), precededBySpace: false))
                        continue
                    }
                }

                tokens.append(Token(kind: .number(raw: numStr, value: finalVal, siPrefix: siPrefix), precededBySpace: sawSpace))
                continue
            }

            // Identifiers / keywords / units
            if c.isLetter || c == "_" {
                let start = i
                while i < chars.count && (chars[i].isLetter || chars[i].isNumber || chars[i] == "_") {
                    i += 1
                }
                let word = String(chars[start..<i])

                // Handle spaced prefixed EE unit immediately after a number, e.g. "4.7 kOhm", "10 uF"
                if options.enableSIPrefixes,
                   let lastToken = tokens.last,
                   case let .number(rawNum, val, nil) = lastToken.kind,
                   let prefixedUnit = parsePrefixedEEUnit(word) {
                    tokens[tokens.count - 1] = Token(
                        kind: .number(raw: rawNum, value: val * prefixedUnit.multiplier, siPrefix: String(prefixedUnit.siPrefix)),
                        precededBySpace: lastToken.precededBySpace
                    )
                    tokens.append(Token(kind: .unit(prefixedUnit.baseUnit), precededBySpace: true))
                    continue
                }

                // Handle standalone EE unit directly after a number, e.g. "12 V", "50 Hz", "4.7 Ohm"
                if let lastToken = tokens.last,
                   case .number = lastToken.kind,
                   eeBaseUnits.contains(word),
                   word != "m", word != "s", word != "g", word != "h", word != "C", word != "L", word != "F", word != "H", word != "S", word != "T", word != "J", word != "N", word != "W", word != "A", word != "V" || isLikelyUnitContext(word: word, chars: chars, nextIndex: i) {
                    // For single-letter ambiguous units (V, A, W, etc.), only treat as unit if preceded by space and not followed by '('
                    if word.count == 1 && !sawSpace {
                        // e.g. 2s or 3m or 5C -> keep as ident/variable (or SI handled above)
                    } else if word == "deg" {
                        tokens.append(Token(kind: .ident("deg"), precededBySpace: sawSpace))
                        continue
                    } else if word == "Ohm" || word == "ohm" || word == "Hz" || word == "hz" || word == "V" || word == "A" || word == "W" {
                        tokens.append(Token(kind: .unit(word), precededBySpace: sawSpace))
                        continue
                    }
                }

                // Bare function + number without space or parens (e.g., ln30, ln3.5, log100, sin30, cos45, sqrt16, exp2)
                if !options.knownVariables.contains(word),
                   !options.knownFunctions.contains(word),
                   let splitFnNum = trySplitBareFuncNumber(word: word, chars: chars, nextIndex: &i, options: options) {
                    tokens.append(Token(kind: .ident(splitFnNum.funcName), precededBySpace: sawSpace))
                    tokens.append(Token(kind: .number(raw: splitFnNum.numRaw, value: splitFnNum.numValue, siPrefix: splitFnNum.siPrefix), precededBySpace: false))
                    if splitFnNum.hasTrailingDeg {
                        tokens.append(Token(kind: .ident("deg"), precededBySpace: false))
                    }
                    continue
                }

                // Smart identifier splitting for implicit multiplication (e.g. jwC -> j, w, C; xy -> x, y)
                let split = splitIdentifier(word, options: options)
                for (idx, part) in split.enumerated() {
                    tokens.append(Token(kind: .ident(part), precededBySpace: idx == 0 ? sawSpace : false))
                }
                continue
            }

            // Two-character operators
            if i + 1 < chars.count {
                let next = chars[i + 1]
                if c == "|" && next == "|" && options.enableParallelOp {
                    tokens.append(Token(kind: .parallel, precededBySpace: sawSpace))
                    i += 2
                    continue
                }
                if c == "/" && next == "/" && options.enableParallelOp && options.allowDoubleSlashParallel {
                    tokens.append(Token(kind: .parallel, precededBySpace: sawSpace))
                    i += 2
                    continue
                }
                if c == "-" && next == ">" {
                    tokens.append(Token(kind: .arrow, precededBySpace: sawSpace))
                    i += 2
                    continue
                }
                if c == "*" && next == "*" {
                    tokens.append(Token(kind: .caret, precededBySpace: sawSpace))
                    i += 2
                    continue
                }
            }

            // Single-character operators
            switch c {
            case "+": tokens.append(Token(kind: .plus, precededBySpace: sawSpace))
            case "-": tokens.append(Token(kind: .minus, precededBySpace: sawSpace))
            case "*": tokens.append(Token(kind: .star, precededBySpace: sawSpace))
            case "/": tokens.append(Token(kind: .slash, precededBySpace: sawSpace))
            case "%": tokens.append(Token(kind: .percent, precededBySpace: sawSpace))
            case "^": tokens.append(Token(kind: .caret, precededBySpace: sawSpace))
            case "@": tokens.append(Token(kind: .at, precededBySpace: sawSpace))
            case "=": tokens.append(Token(kind: .equal, precededBySpace: sawSpace))
            case ",": tokens.append(Token(kind: .comma, precededBySpace: sawSpace))
            case "!": tokens.append(Token(kind: .bang, precededBySpace: sawSpace))
            case "(": tokens.append(Token(kind: .lParen, precededBySpace: sawSpace))
            case ")": tokens.append(Token(kind: .rParen, precededBySpace: sawSpace))
            case "[": tokens.append(Token(kind: .lBracket, precededBySpace: sawSpace))
            case "]": tokens.append(Token(kind: .rBracket, precededBySpace: sawSpace))
            case "{": tokens.append(Token(kind: .lBrace, precededBySpace: sawSpace))
            case "}": tokens.append(Token(kind: .rBrace, precededBySpace: sawSpace))
            default:
                break
            }
            i += 1
        }

        tokens.append(Token(kind: .eof, precededBySpace: false))
        return tokens
    }

    private static func trySplitBareFuncNumber(
        word: String,
        chars: [Character],
        nextIndex i: inout Int,
        options: ParserOptions
    ) -> (funcName: String, numRaw: String, numValue: Double, siPrefix: String?, hasTrailingDeg: Bool)? {
        let lower = word.lowercased()

        for prefix in bareFuncNumberPrefixes {
            guard lower.hasPrefix(prefix), lower.count > prefix.count else { continue }
            let tail = String(word.dropFirst(prefix.count))
            guard let first = tail.first, first.isNumber else { continue }

            // Special handling for `log2` and `log10`:
            // Keep as `log2`/`log10` function when followed by an argument (`(`, `^`, digit, or letter),
            // UNLESS immediately followed by `.digits` (e.g. `log2.5` -> `log(2.5)`).
            if lower == "log2" || lower == "log10" {
                let hasDecimalTail = (i < chars.count && chars[i] == "." && i + 1 < chars.count && chars[i + 1].isNumber)
                if !hasDecimalTail {
                    var j = i
                    while j < chars.count && chars[j].isWhitespace { j += 1 }
                    if j < chars.count {
                        let nextCh = chars[j]
                        if nextCh == "(" || nextCh == "^" || nextCh.isNumber || nextCh.isLetter {
                            return nil
                        }
                    }
                }
            }

            // Parse numeric tail: digits, optional trailing "deg" (e.g. sin30deg / sin30°), or optional SI prefix (e.g. log10k)
            var digitsPart = tail
            var siPrefix: String? = nil
            var siMult: Double = 1.0
            var hasTrailingDeg = false

            if digitsPart.lowercased().hasSuffix("deg") && digitsPart.count > 3 {
                let candidate = String(digitsPart.dropLast(3))
                if candidate.allSatisfy(\.isNumber) {
                    digitsPart = candidate
                    hasTrailingDeg = true
                }
            }

            if !hasTrailingDeg && !digitsPart.allSatisfy(\.isNumber) {
                if options.enableSIPrefixes,
                   digitsPart.count >= 2,
                   let lastCh = digitsPart.last,
                   let mult = siMultipliers[lastCh],
                   digitsPart.dropLast().allSatisfy(\.isNumber) {
                    digitsPart = String(digitsPart.dropLast())
                    siPrefix = String(lastCh)
                    siMult = mult
                } else {
                    continue
                }
            }

            var numStr = digitsPart
            // Check for decimal continuation right after the word (e.g. `ln3.5`, `log2.5`, `sin30.5deg`)
            if siPrefix == nil && !hasTrailingDeg && i < chars.count && chars[i] == "." && i + 1 < chars.count && chars[i + 1].isNumber {
                i += 1 // consume '.'
                numStr.append(".")
                while i < chars.count && chars[i].isNumber {
                    numStr.append(chars[i])
                    i += 1
                }
                // Optional SI prefix or "deg" right after decimal digits
                if i < chars.count && chars[i].isLetter {
                    var wEnd = i
                    while wEnd < chars.count && chars[wEnd].isLetter { wEnd += 1 }
                    let suffixWord = String(chars[i..<wEnd])
                    if suffixWord.lowercased() == "deg" {
                        hasTrailingDeg = true
                        i = wEnd
                    } else if options.enableSIPrefixes, suffixWord.count == 1, let ch = suffixWord.first, let mult = siMultipliers[ch] {
                        siPrefix = suffixWord
                        siMult = mult
                        i = wEnd
                    }
                }
            }

            guard let baseVal = Double(numStr) else { continue }
            return (prefix, numStr, baseVal * siMult, siPrefix, hasTrailingDeg)
        }

        return nil
    }

    private static func isLikelyUnitContext(word: String, chars: [Character], nextIndex: Int) -> Bool {
        // Avoid treating "V" in "V(t)" as a unit
        if nextIndex < chars.count && chars[nextIndex] == "(" {
            return false
        }
        return true
    }

    private static func splitIdentifier(_ word: String, options: ParserOptions) -> [String] {
        // Single char, known function, constant, Greek letter, keyword, or user-defined variable: keep intact
        if word.count <= 1
            || knownFunctions.contains(word)
            || knownFunctions.contains(word.lowercased())
            || knownConstants.contains(word.lowercased())
            || greekLetters.contains(word)
            || options.knownVariables.contains(word)
            || options.knownFunctions.contains(word)
            || word.contains("_")
            || word == "deg" || word == "rad" || word == "to" || word == "in" || word == "from"
            || word == "hex" || word == "bin" || word == "oct" || word == "dec"
        {
            return [word]
        }

        // Subscripted variable like R1, C2, x0, V1: keep intact
        if let first = word.first, first.isLetter, word.dropFirst().allSatisfy({ $0.isNumber }) {
            return [word]
        }

        // EE complex frequency products: jw, jwC, jwL, jwc, jwl, jomega, jomegaC, jomegaL, iw, iwC, iwL
        let imagStr = options.imagUnit.rawValue
        if word.hasPrefix(imagStr) || word.hasPrefix("j") || word.hasPrefix("i") {
            let firstChar = String(word.first!)
            let rest = String(word.dropFirst())
            if rest == "w" {
                return [firstChar, "w"]
            }
            if rest == "omega" {
                return [firstChar, "omega"]
            }
            if rest.hasPrefix("w") && rest.count == 2 {
                let tail = String(rest.dropFirst())
                if tail == "C" || tail == "c" || tail == "L" || tail == "l" || tail == "R" || tail == "t" {
                    return [firstChar, "w", tail]
                }
            }
            if rest.hasPrefix("omega") && rest.count == 6 {
                let tail = String(rest.dropFirst(5))
                if tail == "C" || tail == "c" || tail == "L" || tail == "l" || tail == "R" || tail == "t" {
                    return [firstChar, "omega", tail]
                }
            }
        }

        // Common short math products like xy, xz, yz, xyz, st, wx, wt, RC, LC, RL
        let commonProducts: Set<String> = [
            "xy", "xz", "yz", "xyz", "xt", "yt", "st", "wt", "wx", "kx", "ax", "bx", "cx", "dx", "dt", "dy", "dz"
        ]
        if commonProducts.contains(word) {
            // Note: dx/dt/dy/dz are kept intact if needed? Wait: in "int x dx" the intent router handles dx before tokenization!
            if word == "dx" || word == "dt" || word == "dy" || word == "dz" {
                return [word]
            }
            return word.map { String($0) }
        }

        return [word]
    }
}
