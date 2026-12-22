import Foundation

enum CurrencyInputFormatter {
    /// Editing text stays ungrouped: inserting/deleting digits must not turn a
    /// thousands separator into a decimal. Invalid text stays visible.
    static func sanitized(_ input: String, allowsNegative: Bool = false,
                          maximumFractionDigits: Int = 2, locale: Locale = AppLocale.numbers) -> String {
        guard let canonical = canonical(input, allowsNegative: allowsNegative,
                                        maximumFractionDigits: maximumFractionDigits, locale: locale) else {
            return input
        }
        return canonical.replacingOccurrences(of: ".", with: decimalSeparator(locale: locale))
    }

    /// Empty optional fields mean zero. Invalid/incomplete values are NaN and
    /// cannot pass BudgetInputLimit/isFinite at monetary entry points.
    static func value(from input: String, allowsNegative: Bool = true,
                      maximumFractionDigits: Int = 2, locale: Locale = AppLocale.numbers) -> Double {
        guard let canonical = canonical(input, allowsNegative: allowsNegative,
                                        maximumFractionDigits: maximumFractionDigits, locale: locale) else { return .nan }
        if canonical.isEmpty { return 0 }
        guard let value = Double(canonical), value.isFinite else { return .nan }
        return value
    }

    /// Numeric prefill avoids String(Double)'s exponents and foreign separators.
    static func string(_ value: Double, maximumFractionDigits: Int = 2,
                       locale: Locale = AppLocale.numbers) -> String {
        guard value.isFinite else { return "" }
        let formatter = NumberFormatter()
        formatter.locale = locale
        formatter.numberStyle = .decimal
        formatter.usesGroupingSeparator = false
        formatter.minimumFractionDigits = 0
        formatter.maximumFractionDigits = maximumFractionDigits
        return formatter.string(from: NSNumber(value: value)) ?? ""
    }

    static func decimalSeparator(locale: Locale = AppLocale.numbers) -> String {
        locale.decimalSeparator ?? "."
    }

    static func validationMessage(_ input: String, allowsNegative: Bool = false,
                                  maximumFractionDigits: Int = 2, locale: Locale = AppLocale.numbers) -> String? {
        let amount = value(from: input, allowsNegative: allowsNegative,
                           maximumFractionDigits: maximumFractionDigits, locale: locale)
        if !amount.isFinite {
            return AppLocalization.text("Check the amount and separators. Do not include currency symbols.")
        }
        return BudgetInputLimit.isValid(amount, allowsNegative: allowsNegative) ? nil : BudgetInputLimit.message
    }

    static func appendingDigit(_ digit: String, to input: String, locale: Locale = AppLocale.numbers) -> String {
        guard digit.count == 1, digit.allSatisfy(isDigit),
              canonical(input + digit, allowsNegative: false, maximumFractionDigits: 2, locale: locale) != nil else { return input }
        return sanitized(input + digit, locale: locale)
    }

    static func appendingDecimal(to input: String, locale: Locale = AppLocale.numbers) -> String {
        let separator = decimalSeparator(locale: locale)
        guard !input.contains(separator), value(from: input, allowsNegative: false, locale: locale).isFinite else { return input }
        return (input.isEmpty ? "0" : sanitized(input, locale: locale)) + separator
    }

    private static func canonical(_ input: String, allowsNegative: Bool,
                                  maximumFractionDigits: Int, locale: Locale) -> String? {
        guard input.count <= 512, (0...12).contains(maximumFractionDigits) else { return nil }
        var text = normalized(input.trimmingCharacters(in: .whitespacesAndNewlines))
        if text.isEmpty { return "" }
        var sign = ""
        if text.hasPrefix("-") || text.hasPrefix("+") {
            if text.removeFirst() == "-" {
                guard allowsNegative else { return nil }
                sign = "-"
            }
        }
        guard !text.isEmpty else { return nil }
        let punctuation = Set(text.filter { $0 == "." || $0 == "," })
        let localDecimal = normalized(decimalSeparator(locale: locale))
        let localGrouping = normalized(locale.groupingSeparator ?? " ")
        var decimal: Character?
        if punctuation.count == 2 {
            decimal = text.last(where: { $0 == "." || $0 == "," })
        } else if let separator = punctuation.first {
            let count = text.filter { $0 == separator }.count
            if count == 1 {
                let suffix = text.split(separator: separator, omittingEmptySubsequences: false).last ?? ""
                // Resolve one separator by the local convention. Never guess
                // a three-digit foreign fraction as a thousands group.
                if String(separator) != localDecimal,
                   String(separator) == localGrouping, suffix.count == 3 {
                    decimal = nil
                } else {
                    decimal = separator
                }
            } else if String(separator) == localDecimal {
                return nil
            }
        }
        let parts = decimal.map { text.split(separator: $0, omittingEmptySubsequences: false).map(String.init) } ?? [text]
        guard parts.count <= 2 else { return nil }
        let fraction = parts.count == 2 ? parts[1] : ""
        guard fraction.allSatisfy(isDigit), fraction.count <= maximumFractionDigits,
              decimal == nil || maximumFractionDigits > 0 else { return nil }

        let integer = parts[0]
        let separators = Set(integer.filter { !isDigit($0) })
        guard separators.count <= 1,
              separators.allSatisfy({ " ,.'".contains($0) }) else { return nil }
        var digits = integer
        if let separator = separators.first {
            let groups = integer.split(separator: separator, omittingEmptySubsequences: false)
            let formatter = NumberFormatter()
            formatter.locale = locale
            formatter.numberStyle = .decimal
            let secondary = formatter.secondaryGroupingSize > 0 ? formatter.secondaryGroupingSize : 3
            let standardGrouping = validGroups(groups, primary: 3, secondary: 3)
            let regionalGrouping = String(separator) == localGrouping
                && validGroups(groups, primary: formatter.groupingSize, secondary: secondary)
            guard standardGrouping || regionalGrouping else { return nil }
            digits = groups.joined()
        }
        guard digits.allSatisfy(isDigit), !digits.isEmpty || decimal != nil else { return nil }
        let trimmed = digits.drop(while: { $0 == "0" })
        let whole = trimmed.isEmpty ? "0" : String(trimmed)
        return sign + whole + (decimal == nil ? "" : "." + fraction)
    }

    private static func validGroups(_ groups: [Substring], primary: Int, secondary: Int) -> Bool {
        guard groups.count >= 2, primary > 0, secondary > 0,
              let first = groups.first, let last = groups.last,
              (1...secondary).contains(first.count), first.first != "0", last.count == primary,
              groups.allSatisfy({ $0.allSatisfy(isDigit) }) else { return false }
        return groups.dropFirst().dropLast().allSatisfy { $0.count == secondary }
    }

    private static func isDigit(_ character: Character) -> Bool { ("0"..."9").contains(character) }

    private static func normalized(_ input: String) -> String {
        var result = ""
        for scalar in input.unicodeScalars {
            switch scalar.value {
            case 0x00A0, 0x202F: result += " "
            case 0x2212: result += "-"
            case 0x2019: result += "'"
            case 0x066B: result += "."
            case 0x066C: result += ","
            default:
                if scalar.properties.generalCategory == .decimalNumber,
                   let value = Character(String(scalar)).wholeNumberValue {
                    result += String(value)
                } else {
                    result.unicodeScalars.append(scalar)
                }
            }
        }
        return result
    }
}
