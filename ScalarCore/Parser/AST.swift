import Foundation

public enum UnaryOp: String, Sendable, Equatable {
    case negate = "-"
    case plus = "+"
    case factorial = "!"
    case degree = "deg"
}

public enum BinaryOp: String, Sendable, Equatable {
    case add = "+"
    case subtract = "-"
    case multiply = "*"
    case divide = "/"
    case modulo = "%"
    case power = "^"
    case parallel = "||"
    case polar = "@"
    case equal = "="
    case comma = ","
}

public indirect enum Expr: Sendable, Equatable {
    case number(raw: String, value: Double, siPrefix: String?)
    case variable(String)
    case constant(String)
    case unary(UnaryOp, Expr)
    case binary(BinaryOp, Expr, Expr)
    case call(name: String, args: [Expr])
    case matrix([[Expr]])
    case vector([Expr])
    case unit(Expr, unit: String)

    public func collectVariables(imagUnit: ImagUnit = .j) -> [String] {
        var ordered: [String] = []
        var seen: Set<String> = []
        collectVariablesImpl(into: &ordered, seen: &seen, imagUnit: imagUnit)
        return ordered
    }

    private func collectVariablesImpl(into ordered: inout [String], seen: inout Set<String>, imagUnit: ImagUnit) {
        switch self {
        case .number, .constant:
            break
        case .variable(let name):
            if name == imagUnit.rawValue || name == "e" || name == "pi" || name == "inf" {
                return
            }
            if !seen.contains(name) {
                seen.insert(name)
                ordered.append(name)
            }
        case .unary(_, let inner):
            inner.collectVariablesImpl(into: &ordered, seen: &seen, imagUnit: imagUnit)
        case .binary(_, let lhs, let rhs):
            lhs.collectVariablesImpl(into: &ordered, seen: &seen, imagUnit: imagUnit)
            rhs.collectVariablesImpl(into: &ordered, seen: &seen, imagUnit: imagUnit)
        case .call(_, let args):
            for arg in args {
                arg.collectVariablesImpl(into: &ordered, seen: &seen, imagUnit: imagUnit)
            }
        case .matrix(let rows):
            for row in rows {
                for cell in row {
                    cell.collectVariablesImpl(into: &ordered, seen: &seen, imagUnit: imagUnit)
                }
            }
        case .vector(let items):
            for item in items {
                item.collectVariablesImpl(into: &ordered, seen: &seen, imagUnit: imagUnit)
            }
        case .unit(let inner, _):
            inner.collectVariablesImpl(into: &ordered, seen: &seen, imagUnit: imagUnit)
        }
    }
}
