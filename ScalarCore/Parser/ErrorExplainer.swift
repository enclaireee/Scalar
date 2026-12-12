import Foundation

/// A calculation error put into words people can act on: what went wrong, what to try, and the
/// character in the input it points at.
public struct ExplainedError: Sendable, Equatable {
    /// One short sentence, e.g. "There's an extra “)”."
    public let message: String
    /// What to try next, or nil when there's nothing useful to add.
    public let hint: String?
    /// Offset, in characters, of the character the error points at in the input, when known.
    public let position: Int?

    public init(message: String, hint: String? = nil, position: Int? = nil) {
        self.message = message
        self.hint = hint
        self.position = position
    }
}

/// Turns the engine's terse errors ("Unexpected token ')' in expression") into plain sentences
/// with a hint, and finds where in the input the problem is.
public enum ScalarErrorExplainer {

    /// Explains `rawError`, raised while evaluating `input` (the text as the user typed it).
    public static func explain(_ rawError: String, input: String) -> ExplainedError {
        let raw = rawError.trimmingCharacters(in: .whitespacesAndNewlines)
        let lower = raw.lowercased()

        // Syntax errors: brackets first, because they're the most common and we can find them exactly.
        let isSyntaxError = lower.hasPrefix("unexpected") || lower.hasPrefix("expected")
        if isSyntaxError, let bracket = bracketProblem(in: input) {
            return bracket
        }

        if lower.hasPrefix("unexpected character"), let char = quotedFragment(in: raw) {
            return ExplainedError(
                message: "Scalar can't read “\(char)” here.",
                hint: "Remove it, or look up the syntax in Settings ▸ Reference.",
                position: offset(of: char, in: input)
            )
        }

        if lower.hasPrefix("unexpected token") {
            let token = quotedFragment(in: raw) ?? ""
            if token.isEmpty {
                return ExplainedError(
                    message: "The expression ends too early.",
                    hint: "Finish it, for example with a number after the last operator.",
                    position: lastNonSpaceOffset(in: input)
                )
            }
            return ExplainedError(
                message: "“\(token)” doesn't fit here.",
                hint: "Check for a missing number, operator or bracket next to it.",
                position: offset(of: token, in: input)
            )
        }

        if lower.hasPrefix("expected ')' after arguments to") {
            let name = raw.components(separatedBy: " ").last ?? ""
            return ExplainedError(
                message: name.isEmpty ? "A function call is missing its “)”." : "“\(name)(” is missing its closing “)”.",
                hint: "Add “)” after the last argument.",
                position: name.isEmpty ? nil : offset(of: name + "(", in: input)
            )
        }

        if lower == "expected ')'" || lower == "expected ']'" {
            let closer = lower.contains("]") ? "]" : ")"
            return ExplainedError(
                message: "A bracket is never closed.",
                hint: "Add “\(closer)” where it should end.",
                position: nil
            )
        }

        if lower.contains("division by zero") || lower.contains("polynomial division by zero") {
            return ExplainedError(
                message: "This divides by zero.",
                hint: "Check the denominator. A variable defined above may be 0."
            )
        }

        if lower.hasPrefix("function '"), lower.contains("expects") {
            let name = quotedFragment(in: raw) ?? "This function"
            let counts = raw.components(separatedBy: " ").compactMap { Int($0.trimmingCharacters(in: .punctuationCharacters)) }
            if counts.count >= 2 {
                let expected = counts[0]
                let got = counts[1]
                return ExplainedError(
                    message: "“\(name)” takes \(expected) \(expected == 1 ? "argument" : "arguments"), but got \(got).",
                    hint: "Match the definition of \(name) above.",
                    position: offset(of: name + "(", in: input)
                )
            }
            return ExplainedError(message: sentence(raw), position: offset(of: name + "(", in: input))
        }

        if lower.hasPrefix("maximum function expansion depth") {
            let name = quotedFragment(in: raw) ?? "A function"
            return ExplainedError(
                message: "“\(name)” keeps calling itself.",
                hint: "A function can't be defined in terms of itself."
            )
        }

        if lower.contains("singular") && lower.contains("matrix") {
            return ExplainedError(
                message: "This matrix has no inverse.",
                hint: "Its determinant is 0, so its rows depend on each other."
            )
        }
        if lower.contains("requires square matrix") || lower.contains("require square matrix") {
            return ExplainedError(message: "This needs a square matrix.", hint: "Use as many rows as columns.")
        }
        if lower.contains("matrix dimensions") {
            return ExplainedError(message: "The matrix sizes don't match for this operation.")
        }
        if lower.contains("symbolic matrix") {
            return ExplainedError(
                message: "This only works on matrices of numbers.",
                hint: "Give every variable in the matrix a value first."
            )
        }

        if lower.hasPrefix("no solutions found") {
            return ExplainedError(
                message: "Scalar found no solution.",
                hint: "Check the equation. If it has no exact solution, turn on Decimal fallback in Settings ▸ Math & EE."
            )
        }
        if lower.hasPrefix("linear system is singular") {
            return ExplainedError(
                message: "These equations don't have one unique solution.",
                hint: "Two of them may say the same thing, or contradict each other."
            )
        }
        if lower.hasPrefix("system solve requires equal number") {
            return ExplainedError(message: "Give as many equations as unknowns.")
        }
        if lower.hasPrefix("nonlinear or symbolic system") || lower.hasPrefix("non-numeric constant in linear system") {
            return ExplainedError(message: "Scalar can only solve systems of linear equations with numbers.")
        }

        if lower.hasPrefix("invalid hex literal") {
            return ExplainedError(message: "“0x” needs hex digits after it, as in 0xFF.", position: offset(of: "0x", in: input))
        }
        if lower.hasPrefix("invalid binary literal") {
            return ExplainedError(message: "“0b” needs binary digits after it, as in 0b1010.", position: offset(of: "0b", in: input))
        }
        if lower.hasPrefix("invalid octal literal") {
            return ExplainedError(message: "“0o” needs octal digits after it, as in 0o17.", position: offset(of: "0o", in: input))
        }

        if lower.hasPrefix("empty expression") {
            return ExplainedError(message: "There's nothing to calculate yet.")
        }
        if lower.hasPrefix("evaluation timed out") {
            return ExplainedError(
                message: "This took too long to work out.",
                hint: "Try a simpler form, or allow more time in Settings ▸ Advanced."
            )
        }
        if lower.hasPrefix("evaluation superseded") || lower == "cancelled" {
            return ExplainedError(message: "Stopped, because the line changed.")
        }
        if lower.hasPrefix("expression is not a rational transfer function") {
            return ExplainedError(message: "This isn't a transfer function Scalar can analyze.")
        }

        // Anything else: still check the brackets, then pass the engine's words through as a sentence.
        if let bracket = bracketProblem(in: input) {
            return bracket
        }
        return ExplainedError(message: sentence(raw))
    }

    // MARK: - Brackets

    /// The first bracket problem in `input`: an extra closer, a closer that doesn't match its
    /// opener, or an opener that's never closed.
    public static func bracketProblem(in input: String) -> ExplainedError? {
        let pairs: [Character: Character] = ["(": ")", "[": "]", "{": "}"]
        let closers: Set<Character> = [")", "]", "}"]
        var stack: [(char: Character, offset: Int)] = []

        for (offset, char) in input.enumerated() {
            if pairs[char] != nil {
                stack.append((char: char, offset: offset))
            } else if closers.contains(char) {
                guard let open = stack.last else {
                    let opener = pairs.first(where: { $0.value == char })?.key ?? "("
                    return ExplainedError(
                        message: "There's an extra “\(char)”.",
                        hint: "Delete it, or add a matching “\(opener)” before it.",
                        position: offset
                    )
                }
                if pairs[open.char] != char {
                    return ExplainedError(
                        message: "“\(char)” doesn't match the “\(open.char)” it closes.",
                        hint: "Use “\(pairs[open.char] ?? ")")” here.",
                        position: offset
                    )
                }
                stack.removeLast()
            }
        }

        if let open = stack.last {
            let closer = pairs[open.char] ?? ")"
            return ExplainedError(
                message: "This “\(open.char)” is never closed.",
                hint: "Add “\(closer)” where it should end.",
                position: open.offset
            )
        }
        return nil
    }

    // MARK: - Helpers

    /// The text between the first pair of single quotes, e.g. `'x'` in "Unexpected character: 'x'".
    static func quotedFragment(in text: String) -> String? {
        guard let start = text.firstIndex(of: "'") else { return nil }
        let rest = text[text.index(after: start)...]
        guard let end = rest.firstIndex(of: "'") else { return nil }
        return String(rest[..<end])
    }

    /// Character offset of the first occurrence of `fragment` in `input`.
    static func offset(of fragment: String, in input: String) -> Int? {
        guard !fragment.isEmpty, let range = input.range(of: fragment) else { return nil }
        return input.distance(from: input.startIndex, to: range.lowerBound)
    }

    static func lastNonSpaceOffset(in input: String) -> Int? {
        guard let index = input.lastIndex(where: { !$0.isWhitespace }) else { return nil }
        return input.distance(from: input.startIndex, to: index)
    }

    /// "matrix is singular" -> "Matrix is singular."
    static func sentence(_ text: String) -> String {
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard let first = trimmed.first else { return "Something went wrong." }
        var result = first.uppercased() + trimmed.dropFirst()
        if let last = result.last, !".!?".contains(last) {
            result += "."
        }
        return result
    }
}
