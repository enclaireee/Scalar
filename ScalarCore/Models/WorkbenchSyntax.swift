import Foundation

// MARK: - Line Notes

/// A Workbench line can end in a note after `#`, such as a unit: `fc = 1/(2*pi*R*C)  # Hz`.
/// The note is shown after the answer and never reaches the engine. A line that starts with `#`
/// is a heading, not a note.
public struct ScratchpadLineParts: Sendable, Equatable {
    /// The part that's calculated, as typed (not trimmed).
    public let expression: String
    /// The text after `#`, trimmed, or nil when there is none.
    public let note: String?

    public init(expression: String, note: String?) {
        self.expression = expression
        self.note = note
    }

    public static func split(_ input: String) -> ScratchpadLineParts {
        guard let hashIndex = input.firstIndex(of: "#") else {
            return ScratchpadLineParts(expression: input, note: nil)
        }
        let before = String(input[..<hashIndex])
        guard !before.trimmingCharacters(in: .whitespaces).isEmpty else {
            // `# Heading`: the whole line is a heading.
            return ScratchpadLineParts(expression: input, note: nil)
        }
        let after = input[input.index(after: hashIndex)...].trimmingCharacters(in: .whitespaces)
        return ScratchpadLineParts(expression: before, note: after.isEmpty ? nil : after)
    }
}

// MARK: - Syntax Guide

/// One command Scalar understands, with an example to learn from.
public struct SyntaxGuideEntry: Sendable, Equatable, Identifiable {
    /// What the line starts with, lowercased: `partfrac`, `d/dx`, `int`.
    public let keyword: String
    /// What Tab inserts once the keyword is recognised, e.g. `partfrac(`.
    public let completion: String
    /// A complete example, e.g. `partfrac(1/(s*(s+1)))`.
    public let example: String
    /// What it does, e.g. "Partial fractions".
    public let summary: String

    public var id: String { keyword }

    public init(keyword: String, completion: String, example: String, summary: String) {
        self.keyword = keyword
        self.completion = completion
        self.example = example
        self.summary = summary
    }
}

/// The commands the Workbench can hint at while you type, and offer as examples.
public enum ScalarSyntaxGuide {
    public static let entries: [SyntaxGuideEntry] = [
        SyntaxGuideEntry(keyword: "d/dx", completion: "d/dx ", example: "d/dx ln(x^2 + 1)", summary: "Derivative"),
        SyntaxGuideEntry(keyword: "d2/dx2", completion: "d2/dx2 ", example: "d2/dx2 sin(x)", summary: "Second derivative"),
        SyntaxGuideEntry(keyword: "diff", completion: "diff(", example: "diff(x^3, x)", summary: "Derivative"),
        SyntaxGuideEntry(keyword: "integrate", completion: "integrate(", example: "integrate(x^2, x)", summary: "Integral"),
        SyntaxGuideEntry(keyword: "int", completion: "int ", example: "int_0^pi sin(x) dx", summary: "Integral (int_a^b … dx for a definite one)"),
        SyntaxGuideEntry(keyword: "limit", completion: "limit(", example: "limit(sin(x)/x, x, 0)", summary: "Limit"),
        SyntaxGuideEntry(keyword: "lim", completion: "lim ", example: "lim x->0 sin(x)/x", summary: "Limit"),
        SyntaxGuideEntry(keyword: "sum", completion: "sum_", example: "sum_i=1^10 i^2", summary: "Summation"),
        SyntaxGuideEntry(keyword: "solve", completion: "solve(", example: "solve(x^2 - 4 = 0, x)", summary: "Solve an equation"),
        SyntaxGuideEntry(keyword: "factor", completion: "factor(", example: "factor(x^3 - 1)", summary: "Factor a polynomial"),
        SyntaxGuideEntry(keyword: "expand", completion: "expand(", example: "expand((x + 1)^3)", summary: "Expand"),
        SyntaxGuideEntry(keyword: "simplify", completion: "simplify(", example: "simplify(sin(x)^2 + cos(x)^2)", summary: "Simplify"),
        SyntaxGuideEntry(keyword: "partfrac", completion: "partfrac(", example: "partfrac(1/(s*(s + 1)))", summary: "Partial fractions"),
        SyntaxGuideEntry(keyword: "laplace", completion: "laplace ", example: "laplace e^(-2t)", summary: "Laplace transform"),
        SyntaxGuideEntry(keyword: "ilaplace", completion: "ilaplace ", example: "ilaplace 1/(s + 100)", summary: "Inverse Laplace transform"),
        SyntaxGuideEntry(keyword: "det", completion: "det(", example: "det([[1, 2], [3, 4]])", summary: "Determinant"),
        SyntaxGuideEntry(keyword: "inv", completion: "inv(", example: "inv([[1, 2], [3, 4]])", summary: "Matrix inverse"),
        SyntaxGuideEntry(keyword: "rref", completion: "rref(", example: "rref([[1, 2, 3], [4, 5, 6]])", summary: "Reduced row echelon form"),
        SyntaxGuideEntry(keyword: "eigen", completion: "eigen(", example: "eigen([[2, 1], [1, 2]])", summary: "Eigenvalues"),
        SyntaxGuideEntry(keyword: "transpose", completion: "transpose(", example: "transpose([[1, 2], [3, 4]])", summary: "Transpose"),
        SyntaxGuideEntry(keyword: "trace", completion: "trace(", example: "trace([[1, 2], [3, 4]])", summary: "Trace")
    ]

    private static let entriesByLength: [SyntaxGuideEntry] =
        entries.sorted { $0.keyword.count > $1.keyword.count }

    /// The command a line starts with, if any. A full keyword matches when it's followed by a
    /// space, a bracket or the end of the line (`factor(x^2 - 1)`, `lim x->0 …`); while it's still
    /// being typed, three or more letters match the first command they begin (`partf` → partfrac).
    public static func entry(forInput input: String) -> SyntaxGuideEntry? {
        let text = input.trimmingCharacters(in: .whitespaces).lowercased()
        guard !text.isEmpty else { return nil }

        // Longest keyword first, so `integrate` wins over `int` and `ilaplace` over nothing shorter.
        for entry in entriesByLength where text.hasPrefix(entry.keyword) {
            let rest = text.dropFirst(entry.keyword.count)
            guard let next = rest.first else { return entry }
            // `trace = 5` assigns a variable; it isn't the command.
            if rest.drop(while: { $0 == " " }).first == "=" { continue }
            if next == " " || next == "(" || next == "_" || next == "[" {
                return entry
            }
        }

        // Still typing the command's name.
        guard text.count >= 3, text.allSatisfy({ $0.isLetter }) else { return nil }
        return entries.first { $0.keyword.hasPrefix(text) && $0.keyword != text }
    }

    /// What Tab should turn `input` into, or nil when there's nothing to complete: only while the
    /// command's name is still being typed (`partf` → `partfrac(`).
    public static func completion(forInput input: String) -> String? {
        let trimmed = input.trimmingCharacters(in: .whitespaces)
        guard let entry = entry(forInput: trimmed) else { return nil }
        let lower = trimmed.lowercased()
        guard entry.keyword.hasPrefix(lower), lower.count < entry.completion.count else { return nil }
        let leading = String(input.prefix(while: { $0 == " " }))
        return leading + entry.completion
    }
}
