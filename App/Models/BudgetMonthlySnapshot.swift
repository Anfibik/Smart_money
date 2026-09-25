import Foundation

/// Неизменяемая сводка закрытого календарного месяца.
struct BudgetMonthlySnapshot: Codable, Hashable, Identifiable {
    let period: BudgetPeriod
    let openingAmount: Double
    let incomeAmount: Double
    let expenseAmount: Double
    let closingAmount: Double

    var id: String { period.key }

    init(
        period: BudgetPeriod,
        openingAmount: Double,
        incomeAmount: Double,
        expenseAmount: Double,
        closingAmount: Double
    ) {
        self.period = period
        self.openingAmount = CoreBudgetValue.signedAmount(openingAmount)
        self.incomeAmount = CoreBudgetValue.amount(incomeAmount)
        self.expenseAmount = CoreBudgetValue.amount(expenseAmount)
        self.closingAmount = CoreBudgetValue.signedAmount(closingAmount)
    }

    var isValid: Bool {
        period.year >= 1
            && (1...12).contains(period.month)
            && openingAmount.isFinite
            && incomeAmount.isFinite
            && incomeAmount >= 0
            && expenseAmount.isFinite
            && expenseAmount >= 0
            && closingAmount.isFinite
    }
}
