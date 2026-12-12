import SwiftUI

/// Pure native SwiftUI LaTeX math renderer (zero WebViews, zero external dependencies).
/// Supports fractions, superscripts/subscripts, radicals, integrals, sums, products, limits,
/// Greek letters, operators, stretchy delimiters, matrices, accents, and graceful fallback.
struct MathFormulaView: View {
    let latex: String
    var fontSize: CGFloat = 18
    var color: Color = .primary
    var alignment: HorizontalAlignment = .leading

    var body: some View {
        let ast = LaTeXParseCache.shared.node(for: latex)
        MathNodeView(node: ast, fontSize: fontSize, color: color)
            .frame(alignment: Alignment(horizontal: alignment, vertical: .center))
            .fixedSize(horizontal: false, vertical: true)
            .accessibilityElement(children: .ignore)
            .accessibilityLabel(latex)
    }
}

/// Memo for `LaTeXParser.parse`. `MathFormulaView.body` runs on every re-render (each keystroke
/// re-renders every visible sheet line), but the LaTeX strings themselves rarely change.
final class LaTeXParseCache: @unchecked Sendable {
    static let shared = LaTeXParseCache()

    private let lock = NSLock()
    private var nodes: [String: MathNode] = [:]
    private let capacity = 1024

    func node(for latex: String) -> MathNode {
        lock.lock()
        if let hit = nodes[latex] {
            lock.unlock()
            return hit
        }
        lock.unlock()

        let parsed = LaTeXParser.parse(latex)

        lock.lock()
        if nodes.count >= capacity {
            nodes.removeAll(keepingCapacity: true)
        }
        nodes[latex] = parsed
        lock.unlock()
        return parsed
    }
}

// MARK: - AST

indirect enum MathNode: Equatable {
    case empty
    case sequence([MathNode])
    case number(String)
    case variable(String)
    case text(String)
    case op(String, spaced: Bool)
    case fraction(numerator: MathNode, denominator: MathNode)
    case sqrt(index: MathNode?, radicand: MathNode)
    case script(base: MathNode, sup: MathNode?, sub: MathNode?)
    case bigOp(symbol: String, lower: MathNode?, upper: MathNode?, limitsAboveBelow: Bool)
    case delimited(left: String, content: MathNode, right: String)
    case matrix(rows: [[MathNode]], style: MatrixStyle)
    case accent(kind: AccentKind, content: MathNode)
    case space(CGFloat)

    enum MatrixStyle: Equatable {
        case bracket     // bmatrix [...]
        case parenthesis // pmatrix (...)
        case determinant // vmatrix |...|
        case plain       // matrix
        case cases       // cases { ...
    }

    enum AccentKind: Equatable {
        case hat, bar, vec, dot, ddot, tilde, overline
    }
}

// MARK: - Tokenizer & Recursive-Descent Parser

private enum LaTeXParser {
    static func parse(_ input: String) -> MathNode {
        let cleaned = input.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !cleaned.isEmpty else { return .empty }
        var parser = ParserState(cleaned)
        let nodes = parser.parseUntil(stopToken: nil)
        return collapse(nodes)
    }

    private static func collapse(_ nodes: [MathNode]) -> MathNode {
        let filtered = nodes.filter { $0 != .empty }
        if filtered.isEmpty { return .empty }
        if filtered.count == 1 { return filtered[0] }
        return .sequence(filtered)
    }

    private struct ParserState {
        let chars: [Character]
        var index: Int = 0

        init(_ string: String) {
            self.chars = Array(string)
        }

        var isAtEnd: Bool { index >= chars.count }

        func peek(_ offset: Int = 0) -> Character? {
            let i = index + offset
            return i < chars.count ? chars[i] : nil
        }

        mutating func advance() -> Character? {
            guard !isAtEnd else { return nil }
            let ch = chars[index]
            index += 1
            return ch
        }

        mutating func skipWhitespace() {
            while let ch = peek(), ch.isWhitespace {
                index += 1
            }
        }

        mutating func parseUntil(stopToken: String?) -> [MathNode] {
            var result: [MathNode] = []
            while !isAtEnd {
                skipWhitespace()
                guard let ch = peek() else { break }

                if let stop = stopToken {
                    if stop == "}" && ch == "}" {
                        index += 1
                        break
                    }
                    if stop == "]" && ch == "]" {
                        index += 1
                        break
                    }
                    if stop == "\\right" && startsWith("\\right") {
                        break
                    }
                    if stop == "\\end" && startsWith("\\end") {
                        break
                    }
                }

                // Matrix row/column separators stop caller when parsing matrix cells
                if stopToken == "CELL" && (ch == "&" || startsWith("\\\\") || startsWith("\\end")) {
                    break
                }

                if ch == "}" {
                    // Stray closing brace in malformed input: consume safely
                    index += 1
                    continue
                }

                if let atom = parseAtomWithScripts() {
                    result.append(atom)
                }
            }
            return result
        }

        func startsWith(_ prefix: String) -> Bool {
            let pChars = Array(prefix)
            guard index + pChars.count <= chars.count else { return false }
            for i in 0..<pChars.count where chars[index + i] != pChars[i] {
                return false
            }
            return true
        }

        mutating func parseAtomWithScripts() -> MathNode? {
            guard let base = parseAtom() else { return nil }
            var sup: MathNode?
            var sub: MathNode?

            while true {
                skipWhitespace()
                guard let ch = peek() else { break }
                if ch == "^" {
                    index += 1
                    sup = parseScriptArgument()
                } else if ch == "_" {
                    index += 1
                    sub = parseScriptArgument()
                } else if ch == "'" {
                    index += 1
                    let primeNode: MathNode = .text("′")
                    if let existing = sup {
                        sup = .sequence([existing, primeNode])
                    } else {
                        sup = primeNode
                    }
                } else {
                    break
                }
            }

            if sup != nil || sub != nil {
                if case .bigOp(let sym, let existingLow, let existingHigh, let aboveBelow) = base {
                    return .bigOp(
                        symbol: sym,
                        lower: sub ?? existingLow,
                        upper: sup ?? existingHigh,
                        limitsAboveBelow: aboveBelow
                    )
                }
                return .script(base: base, sup: sup, sub: sub)
            }
            return base
        }

        mutating func parseScriptArgument() -> MathNode {
            skipWhitespace()
            guard let ch = peek() else { return .empty }
            if ch == "{" {
                index += 1
                return collapse(parseUntil(stopToken: "}"))
            }
            return parseAtom() ?? .empty
        }

        mutating func parseGroupOrSingle() -> MathNode {
            skipWhitespace()
            guard let ch = peek() else { return .empty }
            if ch == "{" {
                index += 1
                return collapse(parseUntil(stopToken: "}"))
            }
            return parseAtom() ?? .empty
        }

        mutating func parseAtom() -> MathNode? {
            skipWhitespace()
            guard let ch = peek() else { return nil }

            switch ch {
            case "{":
                index += 1
                return collapse(parseUntil(stopToken: "}"))

            case "\\":
                return parseCommand()

            case "0"..."9":
                var num = ""
                while let c = peek(), c.isNumber || c == "." {
                    num.append(c)
                    index += 1
                }
                return .number(num)

            case "a"..."z", "A"..."Z":
                index += 1
                return .variable(String(ch))

            case "+":
                index += 1
                return .op("+", spaced: true)
            case "-":
                index += 1
                return .op("−", spaced: true)
            case "=":
                index += 1
                return .op("=", spaced: true)
            case "<":
                index += 1
                return .op("<", spaced: true)
            case ">":
                index += 1
                return .op(">", spaced: true)
            case ",":
                index += 1
                return .op(",", spaced: false)
            case ";":
                index += 1
                return .op(";", spaced: false)
            case ":":
                index += 1
                return .op(":", spaced: false)
            case "|":
                index += 1
                return .op("|", spaced: false)
            case "/":
                index += 1
                return .op("/", spaced: false)
            case "*":
                index += 1
                return .op("·", spaced: true)
            case "(", ")", "[", "]", "!", ".", "°", "∠", "π", "∞", "±", "×", "÷", "·", "−":
                index += 1
                let isSpaced = ch == "±" || ch == "×" || ch == "÷" || ch == "·" || ch == "−" || ch == "∠"
                return .op(String(ch), spaced: isSpaced)

            default:
                index += 1
                return .text(String(ch))
            }
        }

        mutating func readCommandName() -> String {
            guard peek() == "\\" else { return "" }
            index += 1
            guard let first = peek() else { return "" }
            if !first.isLetter {
                index += 1
                return String(first)
            }
            var name = ""
            while let c = peek(), c.isLetter {
                name.append(c)
                index += 1
            }
            return name
        }

        mutating func readBraceLiteral() -> String {
            skipWhitespace()
            guard peek() == "{" else { return "" }
            index += 1
            var depth = 1
            var out = ""
            while let c = advance() {
                if c == "{" {
                    depth += 1
                    out.append(c)
                } else if c == "}" {
                    depth -= 1
                    if depth == 0 { break }
                    out.append(c)
                } else {
                    out.append(c)
                }
            }
            return out
        }

        mutating func parseCommand() -> MathNode {
            let cmd = readCommandName()
            switch cmd {
            case "frac", "dfrac", "tfrac":
                let num = parseGroupOrSingle()
                let den = parseGroupOrSingle()
                return .fraction(numerator: num, denominator: den)

            case "sqrt":
                skipWhitespace()
                var rootIndex: MathNode?
                if peek() == "[" {
                    index += 1
                    rootIndex = collapse(parseUntil(stopToken: "]"))
                }
                let radicand = parseGroupOrSingle()
                return .sqrt(index: rootIndex, radicand: radicand)

            case "left":
                let leftDelim = readDelimiter()
                let content = collapse(parseUntil(stopToken: "\\right"))
                var rightDelim = ""
                if startsWith("\\right") {
                    _ = readCommandName()
                    rightDelim = readDelimiter()
                }
                return .delimited(left: leftDelim, content: content, right: rightDelim)

            case "right":
                _ = readDelimiter()
                return .empty

            case "begin":
                let env = readBraceLiteral()
                return parseEnvironment(env)

            case "end":
                _ = readBraceLiteral()
                return .empty

            case "text", "textrm", "mathrm", "operatorname", "mathbf", "mathsf", "mathtt":
                let content = readBraceLiteral()
                return .text(content)

            case "hat", "widehat":
                return .accent(kind: .hat, content: parseGroupOrSingle())
            case "bar":
                return .accent(kind: .bar, content: parseGroupOrSingle())
            case "overline":
                return .accent(kind: .overline, content: parseGroupOrSingle())
            case "vec":
                return .accent(kind: .vec, content: parseGroupOrSingle())
            case "dot":
                return .accent(kind: .dot, content: parseGroupOrSingle())
            case "ddot":
                return .accent(kind: .ddot, content: parseGroupOrSingle())
            case "tilde", "widetilde":
                return .accent(kind: .tilde, content: parseGroupOrSingle())

            // Big operators
            case "int":
                return .bigOp(symbol: "∫", lower: nil, upper: nil, limitsAboveBelow: false)
            case "iint":
                return .bigOp(symbol: "∬", lower: nil, upper: nil, limitsAboveBelow: false)
            case "iiint":
                return .bigOp(symbol: "∭", lower: nil, upper: nil, limitsAboveBelow: false)
            case "oint":
                return .bigOp(symbol: "∮", lower: nil, upper: nil, limitsAboveBelow: false)
            case "sum":
                return .bigOp(symbol: "∑", lower: nil, upper: nil, limitsAboveBelow: true)
            case "prod":
                return .bigOp(symbol: "∏", lower: nil, upper: nil, limitsAboveBelow: true)
            case "lim":
                return .bigOp(symbol: "lim", lower: nil, upper: nil, limitsAboveBelow: true)

            // Standard math function names (upright)
            case "sin", "cos", "tan", "cot", "sec", "csc",
                 "arcsin", "arccos", "arctan", "sinh", "cosh", "tanh",
                 "ln", "log", "exp", "det", "dim", "ker", "min", "max",
                 "sup", "inf", "arg", "deg", "gcd", "lcm", "mod", "Re", "Im":
                return .text(cmd)

            // Spacing
            case ",": return .space(3)
            case ";": return .space(5)
            case ":": return .space(4)
            case "!": return .space(-2)
            case "quad": return .space(12)
            case "qquad": return .space(20)
            case " ": return .space(4)

            // Style/layout hints with no visual glyph
            case "displaystyle", "textstyle", "scriptstyle", "limits", "nolimits":
                return .empty

            case "mathcal":
                let raw = readBraceLiteral()
                let map: [String: String] = ["L": "ℒ", "F": "ℱ", "H": "ℋ", "O": "𝒪", "P": "𝒫", "Z": "𝒵"]
                return .variable(map[raw] ?? raw)

            case "mathbb":
                let raw = readBraceLiteral()
                let map: [String: String] = ["R": "ℝ", "C": "ℂ", "Z": "ℤ", "N": "ℕ", "Q": "ℚ"]
                return .text(map[raw] ?? raw)

            // Escaped punctuation
            case "{": return .op("{", spaced: false)
            case "}": return .op("}", spaced: false)
            case "%": return .op("%", spaced: false)
            case "$": return .op("$", spaced: false)
            case "_": return .op("_", spaced: false)
            case "|": return .op("‖", spaced: false)

            default:
                if let (sym, spaced) = Self.symbolTable[cmd] {
                    return .op(sym, spaced: spaced)
                }
                if let greek = Self.greekTable[cmd] {
                    return .variable(greek)
                }
                return .text(cmd)
            }
        }

        mutating func readDelimiter() -> String {
            skipWhitespace()
            guard let ch = peek() else { return "" }
            if ch == "." {
                index += 1
                return ""
            }
            if ch == "\\" {
                let name = readCommandName()
                switch name {
                case "{", "lbrace": return "{"
                case "}", "rbrace": return "}"
                case "langle": return "⟨"
                case "rangle": return "⟩"
                case "lfloor": return "⌊"
                case "rfloor": return "⌋"
                case "lceil": return "⌈"
                case "rceil": return "⌉"
                case "|", "Vert": return "‖"
                case "vert": return "|"
                default: return name
                }
            }
            index += 1
            return String(ch)
        }

        mutating func parseEnvironment(_ env: String) -> MathNode {
            let style: MathNode.MatrixStyle
            switch env {
            case "bmatrix": style = .bracket
            case "pmatrix": style = .parenthesis
            case "vmatrix", "Vmatrix": style = .determinant
            case "cases": style = .cases
            default: style = .plain
            }

            var rows: [[MathNode]] = []
            var currentRow: [MathNode] = []

            while !isAtEnd {
                let cellNodes = parseUntil(stopToken: "CELL")
                currentRow.append(collapse(cellNodes))

                if peek() == "&" {
                    index += 1
                    continue
                } else if startsWith("\\\\") {
                    index += 2
                    rows.append(currentRow)
                    currentRow = []
                    continue
                } else if startsWith("\\end") {
                    _ = readCommandName()
                    _ = readBraceLiteral()
                    if !currentRow.isEmpty {
                        rows.append(currentRow)
                    }
                    break
                } else {
                    if !currentRow.isEmpty {
                        rows.append(currentRow)
                    }
                    break
                }
            }
            return .matrix(rows: rows, style: style)
        }

        private static let greekTable: [String: String] = [
            "alpha": "α", "beta": "β", "gamma": "γ", "delta": "δ",
            "epsilon": "ε", "varepsilon": "ε", "zeta": "ζ", "eta": "η",
            "theta": "θ", "vartheta": "ϑ", "iota": "ι", "kappa": "κ",
            "lambda": "λ", "mu": "μ", "nu": "ν", "xi": "ξ",
            "pi": "π", "varpi": "ϖ", "rho": "ρ", "varrho": "ϱ",
            "sigma": "σ", "varsigma": "ς", "tau": "τ", "upsilon": "υ",
            "phi": "φ", "varphi": "ϕ", "chi": "χ", "psi": "ψ", "omega": "ω",
            "Gamma": "Γ", "Delta": "Δ", "Theta": "Θ", "Lambda": "Λ",
            "Xi": "Ξ", "Pi": "Π", "Sigma": "Σ", "Upsilon": "Υ",
            "Phi": "Φ", "Psi": "Ψ", "Omega": "Ω"
        ]

        private static let symbolTable: [String: (String, Bool)] = [
            "cdot": ("·", true),
            "times": ("×", true),
            "div": ("÷", true),
            "pm": ("±", true),
            "mp": ("∓", true),
            "infty": ("∞", false),
            "angle": ("∠", true),
            "degree": ("°", false),
            "circ": ("°", false),
            "leq": ("≤", true),
            "le": ("≤", true),
            "geq": ("≥", true),
            "ge": ("≥", true),
            "neq": ("≠", true),
            "ne": ("≠", true),
            "approx": ("≈", true),
            "equiv": ("≡", true),
            "sim": ("∼", true),
            "propto": ("∝", true),
            "to": ("→", true),
            "rightarrow": ("→", true),
            "leftarrow": ("←", true),
            "leftrightarrow": ("↔", true),
            "Rightarrow": ("⇒", true),
            "Leftarrow": ("⇐", true),
            "Leftrightarrow": ("⇔", true),
            "implies": ("⟹", true),
            "iff": ("⟺", true),
            "partial": ("∂", false),
            "nabla": ("∇", false),
            "forall": ("∀", false),
            "exists": ("∃", false),
            "in": ("∈", true),
            "notin": ("∉", true),
            "subset": ("⊂", true),
            "subseteq": ("⊆", true),
            "cup": ("∪", true),
            "cap": ("∩", true),
            "emptyset": ("∅", false),
            "dots": ("…", false),
            "ldots": ("…", false),
            "cdots": ("⋯", false),
            "parallel": ("∥", true),
            "perp": ("⊥", true),
            "ell": ("ℓ", false),
            "hbar": ("ℏ", false)
        ]
    }
}

// MARK: - SwiftUI Node Renderer

private struct MathNodeView: View {
    let node: MathNode
    let fontSize: CGFloat
    let color: Color

    var body: some View {
        switch node {
        case .empty:
            EmptyView()

        case .sequence(let items):
            HStack(alignment: .center, spacing: max(0.6, fontSize * 0.045)) {
                ForEach(Array(items.enumerated()), id: \.offset) { idx, item in
                    if case .op(let sym, true) = item,
                       (sym == "−" || sym == "+" || sym == "±"),
                       isUnaryOperator(at: idx, in: items) {
                        Text(sym)
                            .font(.system(size: fontSize, weight: .regular, design: .serif))
                            .foregroundStyle(color)
                            .padding(.leading, idx == 0 ? 0 : max(1.0, fontSize * 0.06))
                            .padding(.trailing, 0.5)
                    } else {
                        MathNodeView(node: item, fontSize: fontSize, color: color)
                    }
                }
            }

        case .number(let str):
            Text(str)
                .font(.system(size: fontSize, weight: .regular, design: .serif))
                .monospacedDigit()
                .foregroundStyle(color)

        case .variable(let str):
            Text(str)
                .font(.system(size: fontSize, weight: .regular, design: .serif).italic())
                .foregroundStyle(color)

        case .text(let str):
            Text(str)
                .font(.system(size: fontSize * 0.94, weight: .regular, design: .serif))
                .foregroundStyle(color)
                .padding(.leading, str.count >= 2 ? max(1.0, fontSize * 0.045) : 0)
                .padding(.trailing, str.count >= 2 ? max(1.5, fontSize * 0.09) : 0)

        case .op(let sym, let spaced):
            Text(sym)
                .font(.system(size: fontSize, weight: .regular, design: .serif))
                .foregroundStyle(color)
                .padding(.leading, operatorLeadingPadding(sym: sym, spaced: spaced))
                .padding(.trailing, operatorTrailingPadding(sym: sym, spaced: spaced))

        case .space(let width):
            if width > 0 {
                Spacer().frame(width: width * (fontSize / 18.0))
            }

        case .fraction(let num, let den):
            let subSize = max(10, fontSize * 0.78)
            let barOverhang = max(4.0, fontSize * 0.22)
            VStack(spacing: max(2.5, fontSize * 0.13)) {
                MathNodeView(node: num, fontSize: subSize, color: color)
                    .padding(.horizontal, barOverhang)
                Capsule()
                    .fill(color.opacity(0.84))
                    .frame(height: max(1.0, fontSize * 0.05))
                MathNodeView(node: den, fontSize: subSize, color: color)
                    .padding(.horizontal, barOverhang)
            }
            .fixedSize()
            .padding(.horizontal, max(2.5, fontSize * 0.12))

        case .sqrt(let rootIndex, let radicand):
            let strokeWidth = max(1.0, fontSize * 0.058)
            HStack(alignment: .center, spacing: 0) {
                if let rootIndex {
                    MathNodeView(node: rootIndex, fontSize: max(9, fontSize * 0.56), color: color)
                        .offset(x: max(3.0, fontSize * 0.16), y: -fontSize * 0.30)
                }
                HStack(alignment: .top, spacing: 0) {
                    RadicalCheckShape(topJoinInset: strokeWidth * 0.5)
                        .stroke(color, style: StrokeStyle(lineWidth: strokeWidth, lineCap: .round, lineJoin: .round))
                        .frame(width: max(8.5, fontSize * 0.48))
                    VStack(spacing: 0) {
                        Rectangle()
                            .fill(color)
                            .frame(height: strokeWidth)
                        MathNodeView(node: radicand, fontSize: fontSize * 0.95, color: color)
                            .padding(.top, max(2.5, fontSize * 0.14))
                            .padding(.leading, max(3.0, fontSize * 0.14))
                            .padding(.trailing, max(4.0, fontSize * 0.18))
                    }
                }
            }
            .fixedSize()
            .padding(.horizontal, max(2.0, fontSize * 0.09))

        case .script(let base, let sup, let sub):
            let scriptSize = max(9.5, fontSize * 0.66)
            let isItalicBase: Bool = {
                if case .variable = base { return true }
                return false
            }()
            HStack(alignment: .center, spacing: 0.5) {
                MathNodeView(node: base, fontSize: fontSize, color: color)
                VStack(alignment: .leading, spacing: max(1.0, fontSize * 0.05)) {
                    if let sup {
                        MathNodeView(node: sup, fontSize: scriptSize, color: color)
                            .padding(.leading, isItalicBase ? max(0.5, fontSize * 0.03) : 0)
                            .padding(.bottom, sub == nil ? fontSize * 0.36 : 0)
                    }
                    if let sub {
                        MathNodeView(node: sub, fontSize: scriptSize, color: color)
                            .offset(x: isItalicBase ? -fontSize * 0.04 : 0)
                            .padding(.top, sup == nil ? fontSize * 0.32 : 0)
                    }
                }
            }
            .fixedSize()

        case .bigOp(let symbol, let lower, let upper, let aboveBelow):
            let limitSize = max(9.5, fontSize * 0.60)
            if aboveBelow {
                VStack(spacing: 1) {
                    if let upper {
                        MathNodeView(node: upper, fontSize: limitSize, color: color)
                    }
                    Text(symbol)
                        .font(.system(size: symbol == "lim" ? fontSize * 0.95 : fontSize * 1.45, weight: .regular, design: .serif))
                        .foregroundStyle(color)
                    if let lower {
                        MathNodeView(node: lower, fontSize: limitSize, color: color)
                    }
                }
                .fixedSize()
                .padding(.horizontal, max(2.5, fontSize * 0.12))
            } else {
                HStack(alignment: .center, spacing: max(1.5, fontSize * 0.08)) {
                    Text(symbol)
                        .font(.system(size: fontSize * 1.55, weight: .light, design: .serif))
                        .foregroundStyle(color)
                    if lower != nil || upper != nil {
                        VStack(alignment: .leading, spacing: fontSize * 0.24) {
                            if let upper {
                                MathNodeView(node: upper, fontSize: limitSize, color: color)
                            }
                            if let lower {
                                MathNodeView(node: lower, fontSize: limitSize, color: color)
                            }
                        }
                    }
                }
                .fixedSize()
                .padding(.horizontal, max(2.5, fontSize * 0.12))
            }

        case .delimited(let left, let content, let right):
            HStack(alignment: .center, spacing: max(2.0, fontSize * 0.10)) {
                if !left.isEmpty {
                    StretchyDelimiter(symbol: left, color: color, fontSize: fontSize)
                }
                MathNodeView(node: content, fontSize: fontSize, color: color)
                if !right.isEmpty {
                    StretchyDelimiter(symbol: right, color: color, fontSize: fontSize)
                }
            }
            .fixedSize()

        case .matrix(let rows, let style):
            let cellSize = max(11, fontSize * 0.88)
            HStack(alignment: .center, spacing: max(5, fontSize * 0.22)) {
                matrixLeftFence(style)
                Grid(
                    alignment: .center,
                    horizontalSpacing: max(12, fontSize * 0.72),
                    verticalSpacing: max(5, fontSize * 0.30)
                ) {
                    ForEach(Array(rows.enumerated()), id: \.offset) { _, row in
                        GridRow {
                            ForEach(Array(row.enumerated()), id: \.offset) { _, cell in
                                MathNodeView(node: cell, fontSize: cellSize, color: color)
                                    .frame(minWidth: fontSize * 0.8)
                            }
                        }
                    }
                }
                .padding(.vertical, max(4, fontSize * 0.18))
                matrixRightFence(style)
            }
            .fixedSize()

        case .accent(let kind, let content):
            VStack(spacing: -2) {
                accentMark(kind)
                MathNodeView(node: content, fontSize: fontSize, color: color)
            }
            .fixedSize()
        }
    }

    @ViewBuilder
    private func accentMark(_ kind: MathNode.AccentKind) -> some View {
        switch kind {
        case .hat:
            Text("^").font(.system(size: fontSize * 0.7)).foregroundStyle(color)
        case .bar, .overline:
            Rectangle().fill(color).frame(height: 1.0).padding(.bottom, 2)
        case .vec:
            Text("→").font(.system(size: fontSize * 0.65)).foregroundStyle(color)
        case .dot:
            Text("˙").font(.system(size: fontSize * 0.8)).foregroundStyle(color)
        case .ddot:
            Text("¨").font(.system(size: fontSize * 0.8)).foregroundStyle(color)
        case .tilde:
            Text("~").font(.system(size: fontSize * 0.7)).foregroundStyle(color)
        }
    }

    private func isUnaryOperator(at index: Int, in items: [MathNode]) -> Bool {
        if index == 0 { return true }
        let prev = items[index - 1]
        if case .op(let prevSym, _) = prev {
            // Closing delimiters and postfix operators precede binary ops, not unary ops
            let postfixOrClosing: Set<String> = [")", "]", "}", "|", "‖", "!", "°"]
            return !postfixOrClosing.contains(prevSym)
        }
        return false
    }

    private func operatorLeadingPadding(sym: String, spaced: Bool) -> CGFloat {
        if sym == "," || sym == ";" || sym == ":" {
            return 0
        }
        guard spaced else { return 0.5 }
        switch sym {
        case "=", "≈", "≠", "≤", "≥", "≡", "∼", "∝", "→", "←", "↔", "⇒", "⇐", "⇔", "⟹", "⟺", "∈", "∉", "⊂", "⊆":
            return max(3.0, fontSize * 0.19)
        default:
            return max(2.0, fontSize * 0.14)
        }
    }

    private func operatorTrailingPadding(sym: String, spaced: Bool) -> CGFloat {
        if sym == "," || sym == ";" {
            return max(2.5, fontSize * 0.15)
        }
        if sym == ":" {
            return max(1.5, fontSize * 0.10)
        }
        guard spaced else { return 0.5 }
        switch sym {
        case "=", "≈", "≠", "≤", "≥", "≡", "∼", "∝", "→", "←", "↔", "⇒", "⇐", "⇔", "⟹", "⟺", "∈", "∉", "⊂", "⊆":
            return max(3.0, fontSize * 0.19)
        default:
            return max(2.0, fontSize * 0.14)
        }
    }

    @ViewBuilder
    private func matrixLeftFence(_ style: MathNode.MatrixStyle) -> some View {
        let bracketWidth = max(5.5, fontSize * 0.28)
        let parenWidth = max(6.5, fontSize * 0.34)
        switch style {
        case .bracket:
            MatrixBracketShape(isLeft: true)
                .stroke(color.opacity(0.9), lineWidth: max(1.1, fontSize * 0.06))
                .frame(width: bracketWidth)
        case .parenthesis:
            MatrixParenShape(isLeft: true)
                .stroke(color.opacity(0.9), lineWidth: max(1.1, fontSize * 0.06))
                .frame(width: parenWidth)
        case .determinant:
            Rectangle()
                .fill(color.opacity(0.9))
                .frame(width: max(1.1, fontSize * 0.06))
        case .cases:
            Text("{")
                .font(.system(size: fontSize * 1.9, weight: .ultraLight))
                .foregroundStyle(color.opacity(0.9))
        case .plain:
            EmptyView()
        }
    }

    @ViewBuilder
    private func matrixRightFence(_ style: MathNode.MatrixStyle) -> some View {
        let bracketWidth = max(5.5, fontSize * 0.28)
        let parenWidth = max(6.5, fontSize * 0.34)
        switch style {
        case .bracket:
            MatrixBracketShape(isLeft: false)
                .stroke(color.opacity(0.9), lineWidth: max(1.1, fontSize * 0.06))
                .frame(width: bracketWidth)
        case .parenthesis:
            MatrixParenShape(isLeft: false)
                .stroke(color.opacity(0.9), lineWidth: max(1.1, fontSize * 0.06))
                .frame(width: parenWidth)
        case .determinant:
            Rectangle()
                .fill(color.opacity(0.9))
                .frame(width: max(1.1, fontSize * 0.06))
        case .cases, .plain:
            EmptyView()
        }
    }
}

// MARK: - Vector Shapes

private struct RadicalCheckShape: Shape {
    var topJoinInset: CGFloat = 0.5

    func path(in rect: CGRect) -> Path {
        var p = Path()
        p.move(to: CGPoint(x: rect.minX, y: rect.minY + rect.height * 0.58))
        p.addLine(to: CGPoint(x: rect.minX + rect.width * 0.28, y: rect.minY + rect.height * 0.50))
        p.addLine(to: CGPoint(x: rect.minX + rect.width * 0.56, y: rect.maxY - 1))
        p.addLine(to: CGPoint(x: rect.maxX, y: rect.minY + topJoinInset))
        return p
    }
}

private struct MatrixBracketShape: Shape {
    let isLeft: Bool
    func path(in rect: CGRect) -> Path {
        var p = Path()
        if isLeft {
            p.move(to: CGPoint(x: rect.maxX, y: rect.minY))
            p.addLine(to: CGPoint(x: rect.minX, y: rect.minY))
            p.addLine(to: CGPoint(x: rect.minX, y: rect.maxY))
            p.addLine(to: CGPoint(x: rect.maxX, y: rect.maxY))
        } else {
            p.move(to: CGPoint(x: rect.minX, y: rect.minY))
            p.addLine(to: CGPoint(x: rect.maxX, y: rect.minY))
            p.addLine(to: CGPoint(x: rect.maxX, y: rect.maxY))
            p.addLine(to: CGPoint(x: rect.minX, y: rect.maxY))
        }
        return p
    }
}

private struct MatrixParenShape: Shape {
    let isLeft: Bool
    func path(in rect: CGRect) -> Path {
        var p = Path()
        if isLeft {
            p.move(to: CGPoint(x: rect.maxX, y: rect.minY))
            p.addQuadCurve(
                to: CGPoint(x: rect.maxX, y: rect.maxY),
                control: CGPoint(x: rect.minX - rect.width * 0.3, y: rect.midY)
            )
        } else {
            p.move(to: CGPoint(x: rect.minX, y: rect.minY))
            p.addQuadCurve(
                to: CGPoint(x: rect.minX, y: rect.maxY),
                control: CGPoint(x: rect.maxX + rect.width * 0.3, y: rect.midY)
            )
        }
        return p
    }
}

private struct StretchyDelimiter: View {
    let symbol: String
    let color: Color
    let fontSize: CGFloat

    var body: some View {
        switch symbol {
        case "(":
            MatrixParenShape(isLeft: true)
                .stroke(color.opacity(0.88), lineWidth: max(1.0, fontSize * 0.06))
                .frame(width: max(5, fontSize * 0.32))
        case ")":
            MatrixParenShape(isLeft: false)
                .stroke(color.opacity(0.88), lineWidth: max(1.0, fontSize * 0.06))
                .frame(width: max(5, fontSize * 0.32))
        case "[":
            MatrixBracketShape(isLeft: true)
                .stroke(color.opacity(0.88), lineWidth: max(1.0, fontSize * 0.06))
                .frame(width: max(5, fontSize * 0.28))
        case "]":
            MatrixBracketShape(isLeft: false)
                .stroke(color.opacity(0.88), lineWidth: max(1.0, fontSize * 0.06))
                .frame(width: max(5, fontSize * 0.28))
        case "|":
            Rectangle()
                .fill(color.opacity(0.88))
                .frame(width: max(1.0, fontSize * 0.055))
        default:
            Text(symbol)
                .font(.system(size: fontSize * 1.15, weight: .light, design: .serif))
                .foregroundStyle(color.opacity(0.9))
        }
    }
}
