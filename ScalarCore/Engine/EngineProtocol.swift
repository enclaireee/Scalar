import Foundation

// MARK: - Protocol Subtypes

public struct UserFunctionDef: Codable, Sendable, Equatable {
    public let name: String
    public let params: [String]
    public let body: String

    public init(name: String, params: [String], body: String) {
        self.name = name
        self.params = params
        self.body = body
    }
}

public struct PolarForm: Codable, Sendable, Equatable {
    public let mag: Double
    public let angleDeg: Double
    public let angleRad: Double
    public let db: Double?

    public init(mag: Double, angleDeg: Double, angleRad: Double, db: Double? = nil) {
        self.mag = mag
        self.angleDeg = angleDeg
        self.angleRad = angleRad
        self.db = db
    }
}

public struct BaseRepresentations: Codable, Sendable, Equatable {
    public let dec: String
    public let hex: String
    public let bin: String
    public let oct: String

    public init(dec: String, hex: String, bin: String, oct: String) {
        self.dec = dec
        self.hex = hex
        self.bin = bin
        self.oct = oct
    }
}

public enum ResultKind: String, Codable, Sendable, Equatable {
    case number
    case complex
    case integer
    case expression
    case equation
    case matrix
    case transferFunction = "transfer_function"
    case unknown

    public init(from decoder: Decoder) throws {
        let container = try decoder.singleValueContainer()
        let raw = (try? container.decode(String.self)) ?? "unknown"
        self = ResultKind(rawValue: raw) ?? .unknown
    }
}

public enum PlotHint: String, Codable, Sendable, Equatable {
    case none
    case plot2d = "2d"
    case bode

    public init(from decoder: Decoder) throws {
        let container = try decoder.singleValueContainer()
        let raw = (try? container.decode(String.self)) ?? "none"
        self = PlotHint(rawValue: raw) ?? .none
    }
}

/// One value of a result that isn't a single number: a solution (`2/3`) or a named one
/// (`x = 5/3`), as a decimal the app formats in the user's number style.
public struct NumericItem: Codable, Sendable, Equatable {
    public let name: String?
    public let re: Double?
    public let im: Double?

    public init(name: String? = nil, re: Double, im: Double = 0) {
        self.name = name
        self.re = re
        self.im = im
    }
}

// MARK: - Responses

public struct EvalResult: Codable, Sendable, Equatable {
    public let id: Int
    public let ok: Bool
    public let exact: String?
    public let latex: String?
    public let numeric: String?
    public let numericValue: Double?
    public let imagValue: Double?
    /// Decimal values of solutions (`[2/3, 1]`, `[x = 5/3, y = 2/3]`) when the exact form holds a
    /// fraction or a constant. `numeric` then holds the whole result with decimals, as a fallback.
    public let numericItems: [NumericItem]?
    public let isComplex: Bool?
    public let polar: PolarForm?
    public let bases: BaseRepresentations?
    public let kind: ResultKind?
    public let plotHint: PlotHint?
    public let elapsedMs: Double?
    public let error: String?

    public init(
        id: Int,
        ok: Bool,
        exact: String? = nil,
        latex: String? = nil,
        numeric: String? = nil,
        numericValue: Double? = nil,
        imagValue: Double? = nil,
        numericItems: [NumericItem]? = nil,
        isComplex: Bool? = nil,
        polar: PolarForm? = nil,
        bases: BaseRepresentations? = nil,
        kind: ResultKind? = nil,
        plotHint: PlotHint? = nil,
        elapsedMs: Double? = nil,
        error: String? = nil
    ) {
        self.id = id
        self.ok = ok
        self.exact = exact
        self.latex = latex
        self.numeric = numeric
        self.numericValue = numericValue
        self.imagValue = imagValue
        self.numericItems = numericItems
        self.isComplex = isComplex
        self.polar = polar
        self.bases = bases
        self.kind = kind
        self.plotHint = plotHint
        self.elapsedMs = elapsedMs
        self.error = error
    }
}

public struct InspectItem: Codable, Sendable, Equatable, Identifiable {
    public let label: String
    public let exact: String
    public let latex: String

    public var id: String { "\(label):\(exact)" }

    public init(label: String, exact: String, latex: String) {
        self.label = label
        self.exact = exact
        self.latex = latex
    }
}

public struct InspectResult: Codable, Sendable, Equatable {
    public let id: Int
    public let ok: Bool
    public let items: [InspectItem]?
    public let error: String?

    public init(id: Int, ok: Bool, items: [InspectItem]? = nil, error: String? = nil) {
        self.id = id
        self.ok = ok
        self.items = items
        self.error = error
    }
}

public struct Plot2DResult: Codable, Sendable, Equatable {
    public let id: Int
    public let ok: Bool
    public let points: [[Double]]?
    public let roots: [[Double]]?
    public let extrema: [[Double]]?
    public let error: String?

    public init(
        id: Int,
        ok: Bool,
        points: [[Double]]? = nil,
        roots: [[Double]]? = nil,
        extrema: [[Double]]? = nil,
        error: String? = nil
    ) {
        self.id = id
        self.ok = ok
        self.points = points
        self.roots = roots
        self.extrema = extrema
        self.error = error
    }
}

public struct BodeResult: Codable, Sendable, Equatable {
    public let id: Int
    public let ok: Bool
    public let freqs: [Double]?
    public let magDb: [Double]?
    public let phaseDeg: [Double]?
    public let cutoffHz: Double?
    public let gainMarginDb: Double?
    public let phaseMarginDeg: Double?
    public let error: String?

    public init(
        id: Int,
        ok: Bool,
        freqs: [Double]? = nil,
        magDb: [Double]? = nil,
        phaseDeg: [Double]? = nil,
        cutoffHz: Double? = nil,
        gainMarginDb: Double? = nil,
        phaseMarginDeg: Double? = nil,
        error: String? = nil
    ) {
        self.id = id
        self.ok = ok
        self.freqs = freqs
        self.magDb = magDb
        self.phaseDeg = phaseDeg
        self.cutoffHz = cutoffHz
        self.gainMarginDb = gainMarginDb
        self.phaseMarginDeg = phaseMarginDeg
        self.error = error
    }
}

public struct PoleZeroResult: Codable, Sendable, Equatable {
    public let id: Int
    public let ok: Bool
    public let poles: [[Double]]?
    public let zeros: [[Double]]?
    public let error: String?

    public init(
        id: Int,
        ok: Bool,
        poles: [[Double]]? = nil,
        zeros: [[Double]]? = nil,
        error: String? = nil
    ) {
        self.id = id
        self.ok = ok
        self.poles = poles
        self.zeros = zeros
        self.error = error
    }
}

// MARK: - Requests (Internal)

internal struct EvalRequest: Encodable, Sendable {
    let id: Int
    let op: String = "eval"
    let expr: String
    let vars: [String: String]
    let funcs: [String: UserFunctionDef]
    let angleMode: String
    let imagUnit: String
    let precision: Int
    let autoNumericFallback: Bool
}

internal struct InspectRequest: Encodable, Sendable {
    let id: Int
    let op: String = "inspect"
    let expr: String
    let vars: [String: String]
    let funcs: [String: UserFunctionDef]
    let angleMode: String
    let imagUnit: String
}

internal struct Plot2DRequest: Encodable, Sendable {
    let id: Int
    let op: String = "plot2d"
    let expr: String
    let `var`: String
    let vars: [String: String]
    let funcs: [String: UserFunctionDef]
    let xMin: Double
    let xMax: Double
    let samples: Int
    let angleMode: String
}

internal struct BodeRequest: Encodable, Sendable {
    let id: Int
    let op: String = "bode"
    let expr: String
    let `var`: String
    let vars: [String: String]
    let funcs: [String: UserFunctionDef]
    let fMin: Double
    let fMax: Double
    let samples: Int
}

internal struct PoleZeroRequest: Encodable, Sendable {
    let id: Int
    let op: String = "polezero"
    let expr: String
    let `var`: String
    let vars: [String: String]
    let funcs: [String: UserFunctionDef]
}

// MARK: - Errors

public enum EngineError: Error, LocalizedError, Sendable, Equatable {
    case binaryNotFound(searchedPaths: [String])
    case processFailed(String)
    case timeout(Double)
    case cancelled
    case invalidResponse(String)
    case engineError(String)

    public var errorDescription: String? {
        switch self {
        case .binaryNotFound(let paths):
            return "scalar-engine executable not found (searched: \(paths.joined(separator: ", ")))"
        case .processFailed(let msg):
            return "Engine process failed: \(msg)"
        case .timeout(let secs):
            return "Evaluation timed out after \(String(format: "%.1f", secs))s"
        case .cancelled:
            return "Evaluation superseded by a newer request"
        case .invalidResponse(let msg):
            return "Invalid engine response: \(msg)"
        case .engineError(let msg):
            return msg
        }
    }
}
