struct BudgetStatisticsSummary: Hashable {
    let totalIncome: Double
    let totalExpense: Double
    let netResult: Double
    let operationCount: Int
    let incomeOperationsCount: Int
    let expenseOperationsCount: Int
    let transferOperationsCount: Int

    static let empty = BudgetStatisticsSummary(
        totalIncome: 0,
        totalExpense: 0,
        netResult: 0,
        operationCount: 0,
        incomeOperationsCount: 0,
        expenseOperationsCount: 0,
        transferOperationsCount: 0
    )
}
