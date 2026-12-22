import Foundation

enum CoreBudgetEngineError: Error, Equatable {
    case invalidAmount
    case invalidCategoryAllocation(totalPercentage: Double)
    case invalidState
    case cardNotFound
    case cardIsHidden
    case dateBeforeBudgetPeriod
}

struct IncomeDistributionResult: Equatable {
    let incomeAmount: Double
    let essentialsAmount: Double
    let wantsAmount: Double
    let financeAmount: Double

    var totalDistributedAmount: Double {
        essentialsAmount + wantsAmount + financeAmount
    }
}

struct ExpenseRegistrationResult: Equatable {
    let category: SharedExpenseCategoryKind
    let cardID: UUID
    let amount: Double
    let categoryPoolAmount: Double
}

/// Чистая бизнес-логика общих бюджетов новой версии.
///
/// Движок не хранит состояние и не выполняет запись на диск. Каждая операция
/// сначала рассчитывается на копии и только после успешной проверки заменяет
/// исходное состояние.
struct CoreBudgetEngine {
    @discardableResult
    func distributeIncome(
        _ amount: Double,
        for period: BudgetPeriod,
        in state: inout AppBudgetState
    ) throws -> IncomeDistributionResult {
        guard let incomeAmount = normalizedPositiveAmount(amount) else {
            throw CoreBudgetEngineError.invalidAmount
        }

        var updatedState = state
        try validateBalances(in: updatedState)
        guard !period.isBefore(state.period) else { throw CoreBudgetEngineError.dateBeforeBudgetPeriod }
        rolloverIfNeeded(to: period, in: &updatedState)

        let percentages = [
            updatedState.essentials.allocationPercentage,
            updatedState.wants.allocationPercentage,
            updatedState.finance.allocationPercentage
        ]
        guard percentages.allSatisfy({ $0.isFinite && (0...100).contains($0) }) else {
            throw CoreBudgetEngineError.invalidState
        }

        let totalPercentage = percentages.reduce(0, +)
        guard totalPercentage <= 100.000_001 else {
            throw CoreBudgetEngineError.invalidCategoryAllocation(
                totalPercentage: totalPercentage
            )
        }

        let shares = incomeShares(
            amount: incomeAmount,
            percentages: percentages
        )
        let essentialsAmount = shares.categoryAmounts[0]
        let wantsAmount = shares.categoryAmounts[1]
        let financeAmount = shares.categoryAmounts[2] + shares.remainderAmount

        updatedState.essentials.availableAmount = try adjustingCategoryBalance(
            by: essentialsAmount,
            currentAmount: updatedState.essentials.availableAmount
        )
        updatedState.wants.availableAmount = try adjustingCategoryBalance(
            by: wantsAmount,
            currentAmount: updatedState.wants.availableAmount
        )
        updatedState.finance.unallocatedAmount = try adding(
            financeAmount,
            to: updatedState.finance.unallocatedAmount
        )

        updatedState.periodIncomeAmount = try adding(
            incomeAmount,
            to: updatedState.periodIncomeAmount
        )
        updatedState.essentials.periodIncomeAmount = try adding(
            essentialsAmount,
            to: updatedState.essentials.periodIncomeAmount
        )
        updatedState.wants.periodIncomeAmount = try adding(
            wantsAmount,
            to: updatedState.wants.periodIncomeAmount
        )

        state = updatedState
        return IncomeDistributionResult(
            incomeAmount: incomeAmount,
            essentialsAmount: essentialsAmount,
            wantsAmount: wantsAmount,
            financeAmount: financeAmount
        )
    }

    @discardableResult
    func registerExpense(
        category categoryKind: SharedExpenseCategoryKind,
        cardID: UUID,
        amount: Double,
        for period: BudgetPeriod,
        scheduled: Bool = false,
        in state: inout AppBudgetState
    ) throws -> ExpenseRegistrationResult {
        guard let expenseAmount = normalizedPositiveAmount(amount) else {
            throw CoreBudgetEngineError.invalidAmount
        }

        var updatedState = state
        try validateBalances(in: updatedState)
        guard !period.isBefore(state.period) else { throw CoreBudgetEngineError.dateBeforeBudgetPeriod }
        rolloverIfNeeded(to: period, in: &updatedState)

        var category = categoryKind == .essentials
            ? updatedState.essentials
            : updatedState.wants
        guard let cardIndex = category.cards.firstIndex(where: { $0.id == cardID }) else {
            throw CoreBudgetEngineError.cardNotFound
        }
        guard category.cards[cardIndex].isVisible || scheduled, !category.cards[cardIndex].isArchived else {
            throw CoreBudgetEngineError.cardIsHidden
        }

        let categoryPoolAmount = expenseAmount
        category.availableAmount = try adjustingCategoryBalance(
            by: -categoryPoolAmount,
            currentAmount: category.availableAmount
        )
        category.cards[cardIndex].periodSpentAmount = try adding(
            expenseAmount,
            to: category.cards[cardIndex].periodSpentAmount
        )

        switch categoryKind {
        case .essentials:
            updatedState.essentials = category
        case .wants:
            updatedState.wants = category
        }
        try ExpenseOverrunCoverageService().cover(category: categoryKind, in: &updatedState)
        state = updatedState

        return ExpenseRegistrationResult(
            category: categoryKind,
            cardID: cardID,
            amount: expenseAmount,
            categoryPoolAmount: categoryPoolAmount
        )
    }

    /// Начинает новый отчётный месяц, сохраняя все реальные денежные остатки.
    @discardableResult
    func rolloverIfNeeded(
        to period: BudgetPeriod,
        in state: inout AppBudgetState
    ) -> Bool {
        guard state.period.isBefore(period) else { return false }

        let closingAmount = state.domesticRemainingAmount
        let previousPeriod = state.period
        archiveCurrentPeriod(closingAmount: closingAmount, in: &state)
        state.periodOpeningAmount = closingAmount
        state.period = period
        state.periodIncomeAmount = 0
        state.essentials.periodOpeningAmount = state.essentials.availableAmount
        state.wants.periodOpeningAmount = state.wants.availableAmount
        state.essentials.periodCoverageAmount = 0
        state.wants.periodCoverageAmount = 0
        state.essentials.periodIncomeAmount = 0
        state.wants.periodIncomeAmount = 0
        resetCardExpenses(in: &state.essentials)
        resetCardExpenses(in: &state.wants)
        // Inactive months carry balances and card settings, not last month's spending or coverage.
        archiveSkippedPeriods(after: previousPeriod, before: period, carriedAmount: closingAmount, in: &state)
        return true
    }

    private func archiveCurrentPeriod(
        closingAmount: Double,
        in state: inout AppBudgetState
    ) {
        let snapshot = BudgetMonthlySnapshot(
            period: state.period,
            openingAmount: state.periodOpeningAmount,
            incomeAmount: state.periodIncomeAmount,
            expenseAmount: state.periodSpentAmount,
            closingAmount: closingAmount,
            foreignHoldings: state.finance.foreignHoldings,
            details: BudgetMonthDetails(state: state)
        )
        upsert(snapshot, in: &state)
    }

    private func archiveSkippedPeriods(
        after start: BudgetPeriod,
        before end: BudgetPeriod,
        carriedAmount: Double,
        in state: inout AppBudgetState
    ) {
        var index = periodIndex(start) + 1
        let endIndex = periodIndex(end)
        guard index < endIndex else { return }
        let details = BudgetMonthDetails(state: state, inactiveMonth: true)
        while index < endIndex {
            let snapshot = BudgetMonthlySnapshot(
                period: period(from: index),
                openingAmount: carriedAmount,
                incomeAmount: 0,
                expenseAmount: 0,
                closingAmount: carriedAmount,
                foreignHoldings: state.finance.foreignHoldings,
                details: details
            )
            upsert(snapshot, in: &state)
            index += 1
        }
    }

    private func upsert(
        _ snapshot: BudgetMonthlySnapshot,
        in state: inout AppBudgetState
    ) {
        state.monthlySnapshots.removeAll { $0.period == snapshot.period }
        state.monthlySnapshots.append(snapshot)
        state.monthlySnapshots.sort {
            periodIndex($0.period) < periodIndex($1.period)
        }
    }

    private func periodIndex(_ period: BudgetPeriod) -> Int {
        period.year * 12 + period.month - 1
    }

    private func period(from index: Int) -> BudgetPeriod {
        BudgetPeriod(year: index / 12, month: index % 12 + 1)
    }

    private func incomeShares(
        amount: Double,
        percentages: [Double]
    ) -> (categoryAmounts: [Double], remainderAmount: Double) {
        let totalCents = Int64((amount * 100).rounded())
        let rawShares = percentages.map {
            Double(totalCents) * $0 / 100
        }
        var categoryCents = rawShares.map { Int64(floor($0)) }
        let totalPercentage = percentages.reduce(0, +)
        let targetCategoryCents = min(
            totalCents,
            Int64((Double(totalCents) * totalPercentage / 100).rounded())
        )
        var centsLeft = targetCategoryCents - categoryCents.reduce(0, +)
        let remainderOrder = rawShares.indices.sorted { lhs, rhs in
            let lhsRemainder = rawShares[lhs] - floor(rawShares[lhs])
            let rhsRemainder = rawShares[rhs] - floor(rawShares[rhs])
            if lhsRemainder == rhsRemainder { return lhs < rhs }
            return lhsRemainder > rhsRemainder
        }

        var orderIndex = 0
        while centsLeft > 0 {
            categoryCents[remainderOrder[orderIndex]] += 1
            centsLeft -= 1
            orderIndex = (orderIndex + 1) % remainderOrder.count
        }

        return (
            categoryAmounts: categoryCents.map { Double($0) / 100 },
            remainderAmount: Double(totalCents - targetCategoryCents) / 100
        )
    }

    private func normalizedPositiveAmount(_ amount: Double) -> Double? {
        guard BudgetInputLimit.isValid(amount),
              amount > 0,
              amount * 100 <= Double(Int64(1) << 52) else {
            return nil
        }
        let cents = Int64((amount * 100).rounded())
        return cents > 0 ? Double(cents) / 100 : nil
    }

    private func adding(_ amount: Double, to currentAmount: Double) throws -> Double {
        let result = currentAmount + amount
        guard result.isFinite, result >= 0 else {
            throw CoreBudgetEngineError.invalidState
        }
        return CoreBudgetValue.amount(result)
    }

    private func adjustingCategoryBalance(
        by amount: Double,
        currentAmount: Double
    ) throws -> Double {
        let result = currentAmount + amount
        guard result.isFinite,
              abs(result * 100) <= Double(Int64(1) << 52) else {
            throw CoreBudgetEngineError.invalidState
        }
        return CoreBudgetValue.signedAmount(result)
    }

    private func validateBalances(in state: AppBudgetState) throws {
        guard state.hasValidInvariants else {
            throw CoreBudgetEngineError.invalidState
        }
    }

    private func resetCardExpenses(in category: inout SharedCategoryBudgetState) {
        for index in category.cards.indices {
            category.cards[index].periodSpentAmount = 0
        }
    }
}
