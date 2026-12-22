import Foundation

/// Неизменяемая сводка закрытого календарного месяца.
struct BudgetMonthlySnapshot: Codable, Hashable, Identifiable {
    let period: BudgetPeriod
    let openingAmount: Double
    let incomeAmount: Double
    let expenseAmount: Double
    let closingAmount: Double
    let foreignHoldings: [ForeignHolding]?
    /// Older months contain only the summary. Never substitute live cards for them.
    let details: BudgetMonthDetails?

    var id: String { period.key }

    init(
        period: BudgetPeriod,
        openingAmount: Double,
        incomeAmount: Double,
        expenseAmount: Double,
        closingAmount: Double,
        foreignHoldings: [ForeignHolding]? = nil,
        details: BudgetMonthDetails? = nil
    ) {
        self.period = period
        self.openingAmount = CoreBudgetValue.signedAmount(openingAmount)
        self.incomeAmount = CoreBudgetValue.amount(incomeAmount)
        self.expenseAmount = CoreBudgetValue.amount(expenseAmount)
        self.closingAmount = CoreBudgetValue.signedAmount(closingAmount)
        self.foreignHoldings = foreignHoldings?.isEmpty == false ? foreignHoldings : nil
        self.details = details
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
            && (details?.isValid ?? true)
            && (foreignHoldings?.allSatisfy {
                !$0.currencyCode.isEmpty && $0.amount.isFinite && $0.amount > 0 && ForeignHolding.validRate($0.rate)
            } ?? true)
    }
}

/// The dashboard's inputs, without the journal, schedules or earlier snapshots.
struct BudgetMonthDetails: Codable, Hashable {
    let currencyCode: String
    let essentials: SharedCategoryBudgetState
    let wants: SharedCategoryBudgetState
    let finance: FinanceBudgetState
    let cardDisplayOrder: [ExpenseCategoryType: [UUID]]
    let budgets: [SharedExpenseCategoryKind: Double]
    let fromSavings: [SharedExpenseCategoryKind: Double]
    let financeExpenses: [UUID: Double]
    let financeIncome: Double

    init(state: AppBudgetState, inactiveMonth: Bool = false) {
        currencyCode = state.currencyCode
        essentials = state.essentials
        wants = state.wants
        finance = state.finance
        cardDisplayOrder = state.cardDisplayOrder
        if inactiveMonth {
            budgets = [.essentials: essentials.availableAmount, .wants: wants.availableAmount]
            fromSavings = [:]
            financeIncome = 0
            financeExpenses = [:]
            return
        }
        let funding = state.periodCategoryFunding
        budgets = funding.budgets
        fromSavings = funding.fromSavings

        let initial = state.initialIncome.flatMap { income in
            BudgetPeriod(date: income.createdAt) == state.period
                ? income.allocations.first(where: { $0.category == .finance })?.amount : nil
        } ?? 0
        var income = initial
        var expenses: [UUID: Double] = [:]
        for entry in state.history {
            let operation = entry.operation
            guard operation.kind == .income || operation.kind == .financeExpense,
                  BudgetPeriod(date: entry.createdAt) == state.period else { continue }
            if operation.kind == .income {
                income += operation.incomeCategoryAllocations?.first(where: { $0.category == .finance })?.amount ?? 0
            } else if let id = operation.accountID {
                expenses[id, default: 0] += operation.amount
            }
        }
        financeIncome = income
        financeExpenses = expenses
    }

    func orderedCardIDs(in category: ExpenseCategoryType) -> [UUID] {
        let ids: [UUID]
        switch category {
        case .essentials: ids = essentials.cards.map(\.id)
        case .wants: ids = wants.cards.map(\.id)
        case .savings: ids = finance.accounts.map(\.id)
        }
        return Self.orderedIDs(ids, preferred: cardDisplayOrder[category] ?? [])
    }

    static func orderedIDs(_ ids: [UUID], preferred: [UUID]) -> [UUID] {
        var remaining = Set(ids)
        return (preferred + ids).filter { remaining.remove($0) != nil }
    }

    var isValid: Bool {
        let cardIDs = (essentials.cards + wants.cards).map(\.id)
        return !currencyCode.isEmpty && essentials.kind == .essentials && wants.kind == .wants
            && essentials.id != wants.id
            && Set(cardIDs).count == cardIDs.count
            && Set(finance.accounts.map(\.id)).count == finance.accounts.count
            && AppBudgetState.isValid(essentials) && AppBudgetState.isValid(wants) && AppBudgetState.isValid(finance)
            && budgets.values.allSatisfy(\.isFinite)
            && fromSavings.values.allSatisfy { $0.isFinite && $0 >= 0 }
            && financeExpenses.values.allSatisfy { $0.isFinite && $0 >= 0 }
            && financeIncome.isFinite && financeIncome >= 0
    }
}
