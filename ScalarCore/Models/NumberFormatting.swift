import Foundation

public enum ScalarNumberFormatter {
    private static let siPrefixes: [(exp: Int, symbol: String)] = [
        (-15, "f"),
        (-12, "p"),
        (-9, "n"),
        (-6, "µ"),
        (-3, "m"),
        (0, ""),
        (3, "k"),
        (6, "M"),
        (9, "G"),
        (12, "T"),
        (15, "P")
    ]

    public static func format(
        _ value: Double,
        style: NumberFormatStyle = .engineering,
        precision: Int = 6,
        trimTrailingZeros: Bool = true
    ) -> String {
        if value.isNaN { return "NaN" }
        if value.isInfinite { return value > 0 ? "∞" : "-∞" }
        let sigFigs = min(max(precision, 1), 15)
        if value == 0.0 {
            return "0"
        }

        switch style {
        case .engineering:
            return formatEngineering(value, sigFigs: sigFigs, trimTrailingZeros: trimTrailingZeros)
        case .scientific:
            return formatScientific(value, sigFigs: sigFigs, trimTrailingZeros: trimTrailingZeros)
        case .standard:
            return formatStandard(value, sigFigs: sigFigs, trimTrailingZeros: trimTrailingZeros)
        }
    }

    private static func formatEngineering(_ value: Double, sigFigs: Int, trimTrailingZeros: Bool) -> String {
        let sign = value < 0 ? "-" : ""
        let absVal = abs(value)
        let log10Val = floor(log10(absVal))
        var engExp = Int(floor(log10Val / 3.0)) * 3
        var scaled = absVal / pow(10.0, Double(engExp))

        // Handle rounding boundary (e.g. 999.9999 -> 1000 -> bump to next 10^3)
        let roundedCheck = roundToSignificantDigits(scaled, digits: sigFigs)
        if roundedCheck >= 1000.0 {
            scaled = roundedCheck / 1000.0
            engExp += 3
        } else {
            scaled = roundedCheck
        }

        let mantissa = formatSignificantDigits(scaled, digits: sigFigs, trimTrailingZeros: trimTrailingZeros)
        if let prefix = siPrefixes.first(where: { $0.exp == engExp }) {
            if prefix.symbol.isEmpty {
                return "\(sign)\(mantissa)"
            }
            return "\(sign)\(mantissa) \(prefix.symbol)"
        }
        return "\(sign)\(mantissa)e\(engExp)"
    }

    private static func formatScientific(_ value: Double, sigFigs: Int, trimTrailingZeros: Bool) -> String {
        let sign = value < 0 ? "-" : ""
        let absVal = abs(value)
        var exp = Int(floor(log10(absVal)))
        var scaled = absVal / pow(10.0, Double(exp))

        let roundedCheck = roundToSignificantDigits(scaled, digits: sigFigs)
        if roundedCheck >= 10.0 {
            scaled = roundedCheck / 10.0
            exp += 1
        } else {
            scaled = roundedCheck
        }

        let mantissa = formatSignificantDigits(scaled, digits: sigFigs, trimTrailingZeros: trimTrailingZeros)
        return "\(sign)\(mantissa)e\(exp)"
    }

    private static func formatStandard(_ value: Double, sigFigs: Int, trimTrailingZeros: Bool) -> String {
        let absVal = abs(value)
        if absVal >= 1e12 || absVal < 1e-6 {
            return formatScientific(value, sigFigs: sigFigs, trimTrailingZeros: trimTrailingZeros)
        }
        let sign = value < 0 ? "-" : ""
        let rounded = roundToSignificantDigits(absVal, digits: sigFigs)
        return "\(sign)\(formatSignificantDigits(rounded, digits: sigFigs, trimTrailingZeros: trimTrailingZeros))"
    }

    private static func roundToSignificantDigits(_ value: Double, digits: Int) -> Double {
        guard value > 0, value.isFinite else { return value }
        let d = floor(log10(value)) + 1.0
        let power = Double(digits) - d
        let magnitude = pow(10.0, power)
        guard magnitude.isFinite, magnitude > 0 else { return value }
        return (value * magnitude).rounded() / magnitude
    }

    private static func formatSignificantDigits(_ absVal: Double, digits: Int, trimTrailingZeros: Bool) -> String {
        guard absVal > 0 else { return "0" }
        let intDigits = Int(floor(log10(absVal))) + 1
        let fracDigits = max(0, digits - intDigits)

        let formatted: String
        if fracDigits == 0 {
            let rounded = roundToSignificantDigits(absVal, digits: digits)
            formatted = String(format: "%.0f", rounded)
        } else {
            formatted = String(format: "%.\(fracDigits)f", absVal)
        }

        guard trimTrailingZeros, formatted.contains(".") else { return formatted }
        var result = formatted
        while result.last == "0" {
            result.removeLast()
        }
        if result.last == "." {
            result.removeLast()
        }
        return result
    }

    public static func formatComplex(
        real: Double,
        imag: Double,
        imagUnit: ImagUnit = .j,
        style: NumberFormatStyle = .engineering,
        precision: Int = 6
    ) -> String {
        if real.isNaN || imag.isNaN { return "NaN" }
        let u = imagUnit.rawValue
        let scale = max(abs(real), abs(imag))
        let relEps = scale * 1e-12
        let hasReal = abs(real) > relEps && real != 0.0
        let hasImag = abs(imag) > relEps && imag != 0.0

        if !hasReal && !hasImag {
            return "0"
        }
        if !hasImag {
            return format(real, style: style, precision: precision)
        }
        func formatImagPart(_ val: Double) -> String {
            if abs(abs(val) - 1.0) <= 1e-12 {
                return val < 0 ? "-\(u)" : u
            }
            let numStr = format(val, style: style, precision: precision)
            // Separate SI prefix letter from imaginary unit (e.g. "4 k j" instead of "4 kj")
            if let last = numStr.last, last.isLetter || last == "µ" {
                return "\(numStr) \(u)"
            }
            return "\(numStr)\(u)"
        }
        if !hasReal {
            return formatImagPart(imag)
        }

        let rStr = format(real, style: style, precision: precision)
        let sign = imag >= 0 ? " + " : " - "
        let iStr = formatImagPart(abs(imag))
        return "\(rStr)\(sign)\(iStr)"
    }

    /// Formats the decimal values of solutions in the user's number style:
    /// `[2.366, 0.634]` -> "2.366, 0.634", `[x = 1.667, y = 0.667]` -> "x = 1.667, y = 0.667".
    /// `relation` joins a name to its value ("=" for copying, "≈" for display).
    /// Returns nil when there's nothing to format.
    public static func formatNumericItems(
        _ items: [NumericItem],
        imagUnit: ImagUnit = .j,
        style: NumberFormatStyle = .engineering,
        precision: Int = 6,
        relation: String = "="
    ) -> String? {
        var parts: [String] = []
        for item in items {
            guard let re = item.re, re.isFinite else { return nil }
            let im = item.im ?? 0
            guard im.isFinite else { return nil }
            let value = formatComplex(real: re, imag: im, imagUnit: imagUnit, style: style, precision: precision)
            if let name = item.name, !name.isEmpty {
                parts.append("\(name) \(relation) \(value)")
            } else {
                parts.append(value)
            }
        }
        return parts.isEmpty ? nil : parts.joined(separator: ", ")
    }

    public static func formatPolar(
        mag: Double,
        angleDeg: Double,
        style: NumberFormatStyle = .engineering,
        precision: Int = 4
    ) -> String {
        let magStr = format(mag, style: style, precision: precision)
        let angStr = format(angleDeg, style: .standard, precision: precision)
        return "\(magStr) ∠ \(angStr)°"
    }

    public static func formatDB(_ db: Double, precision: Int = 4) -> String {
        "\(format(db, style: .standard, precision: precision)) dB"
    }

    public static func formatBases(_ value: Int64) -> BaseRepresentations {
        let dec = String(value)
        if value >= 0 {
            let hex = "0x" + String(value, radix: 16, uppercase: true)
            let bin = "0b" + String(value, radix: 2)
            let oct = "0o" + String(value, radix: 8)
            return BaseRepresentations(dec: dec, hex: hex, bin: bin, oct: oct)
        } else {
            let mag = UInt64(bitPattern: value)
            let hex = "0x" + String(mag, radix: 16, uppercase: true)
            let bin = "0b" + String(mag, radix: 2)
            let oct = "0o" + String(mag, radix: 8)
            return BaseRepresentations(dec: dec, hex: hex, bin: bin, oct: oct)
        }
    }
}
