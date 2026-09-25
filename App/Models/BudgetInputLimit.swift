import Foundation

enum BudgetInputLimit {
    static let maximumAmount = 1_000_000_000.0
    static let message = "Введите сумму не больше 1 000 000 000."

    static func isValid(_ value: Double, allowsNegative: Bool = false) -> Bool {
        value.isFinite && abs(value) <= maximumAmount && (allowsNegative || value >= 0)
    }
}
