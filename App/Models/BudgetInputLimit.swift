import Foundation

enum BudgetInputLimit {
    static let maximumAmount = 1_000_000_000.0
    static var message: String {
        AppLocalization.format("Enter an amount up to %@.", AppCurrencyFormatter.numberString(maximumAmount))
    }

    static func isValid(_ value: Double, allowsNegative: Bool = false) -> Bool {
        value.isFinite && abs(value) <= maximumAmount && (allowsNegative || value >= 0)
    }
}
