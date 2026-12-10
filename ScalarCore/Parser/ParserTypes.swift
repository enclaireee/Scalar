import Foundation

public struct ParserOptions: Sendable, Equatable {
    public var enableSIPrefixes: Bool
    public var enableParallelOp: Bool
    public var allowDoubleSlashParallel: Bool
    public var angleMode: AngleMode
    public var imagUnit: ImagUnit
    public var scratchpadMode: Bool
    public var knownVariables: Set<String>
    public var knownFunctions: Set<String>

    public init(
        enableSIPrefixes: Bool = true,
        enableParallelOp: Bool = true,
        allowDoubleSlashParallel: Bool = false,
        angleMode: AngleMode = .rad,
        imagUnit: ImagUnit = .j,
        scratchpadMode: Bool = false,
        knownVariables: Set<String> = [],
        knownFunctions: Set<String> = []
    ) {
        self.enableSIPrefixes = enableSIPrefixes
        self.enableParallelOp = enableParallelOp
        self.allowDoubleSlashParallel = allowDoubleSlashParallel
        self.angleMode = angleMode
        self.imagUnit = imagUnit
        self.scratchpadMode = scratchpadMode
        self.knownVariables = knownVariables
        self.knownFunctions = knownFunctions
    }
}

public enum QueryIntent: String, Codable, Sendable, Equatable {
    case evaluate
    case solve
    case differentiate
    case integrate
    case limit
    case sum
    case laplace
    case inverseLaplace
    case factor
    case expand
    case simplify
    case partialFractions
    case matrixOp
    case convert
    case assignment
    case plot
    case bode
    case comment
    case empty
}

public enum QuickActionKind: String, Codable, Sendable, Equatable {
    case factor
    case expand
    case simplify
    case solve
    case differentiate
    case integrate
    case partialFractions
    case plot2d
    case bode
    case poleZero
    case inverseLaplace
    case laplace
    case toPolar
    case toDB
}

public struct QuickAction: Identifiable, Codable, Sendable, Equatable {
    public let id: String
    public let kind: QuickActionKind
    public let title: String
    public let commandExpr: String
    public let systemImage: String

    public init(
        kind: QuickActionKind,
        title: String,
        commandExpr: String,
        systemImage: String = "function"
    ) {
        self.id = "\(kind.rawValue):\(title)"
        self.kind = kind
        self.title = title
        self.commandExpr = commandExpr
        self.systemImage = systemImage
    }
}

public struct AssignmentInfo: Sendable, Equatable {
    public let name: String
    public let params: [String]?
    public let rhs: String

    public init(name: String, params: [String]? = nil, rhs: String) {
        self.name = name
        self.params = params
        self.rhs = rhs
    }
}

public struct ParsedQuery: Sendable {
    public let originalInput: String
    public let canonicalExpr: String
    public let interpretedLatex: String
    public let intent: QueryIntent
    public let suggestedActions: [QuickAction]
    public let isAssignment: (name: String, rhs: String)?
    public let functionAssignment: AssignmentInfo?
    public let conversionTarget: String?
    public let detectedVariables: [String]
    public let wasAutoBalanced: Bool

    public init(
        originalInput: String,
        canonicalExpr: String,
        interpretedLatex: String,
        intent: QueryIntent,
        suggestedActions: [QuickAction] = [],
        isAssignment: (name: String, rhs: String)? = nil,
        functionAssignment: AssignmentInfo? = nil,
        conversionTarget: String? = nil,
        detectedVariables: [String] = [],
        wasAutoBalanced: Bool = false
    ) {
        self.originalInput = originalInput
        self.canonicalExpr = canonicalExpr
        self.interpretedLatex = interpretedLatex
        self.intent = intent
        self.suggestedActions = suggestedActions
        self.isAssignment = isAssignment
        self.functionAssignment = functionAssignment
        self.conversionTarget = conversionTarget
        self.detectedVariables = detectedVariables
        self.wasAutoBalanced = wasAutoBalanced
    }
}
