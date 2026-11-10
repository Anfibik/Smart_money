import Foundation

/// Преобразует состояние нового ядра в структуры, которые пока использует
/// существующий SwiftUI. Этот слой не хранит деньги и не выполняет расчёты.
enum AppBudgetPresentationAdapter {
    static func settings(from state: AppBudgetState?) -> BudgetSettings {
        guard let state else { return BudgetSettings() }
        return BudgetSettings(
            categories: [
                expenseCategory(state.essentials, type: .essentials),
                expenseCategory(state.wants, type: .wants),
                financeCategory(state.finance)
            ],
            currencyCode: state.currencyCode,
            recommendationTemplates: RecommendedCardTemplate.standard
        )
    }

    static func distribution(from state: AppBudgetState?, financeCategoryID: UUID? = nil) -> BudgetDistribution {
        guard let state else {
            return BudgetDistribution(
                income: 0,
                categoryAllocations: []
            )
        }

        let budgets = state.periodCategoryBudgetAmounts
        return BudgetDistribution(
            income: state.periodIncomeAmount,
            categoryAllocations: [
                sharedAllocation(state.essentials, type: .essentials, budgetAmount: budgets[.essentials, default: 0]),
                sharedAllocation(state.wants, type: .wants, budgetAmount: budgets[.wants, default: 0]),
                financeAllocation(state.finance, state: state, categoryID: financeCategoryID)
            ]
        )
    }

    static func historyEvents(from state: AppBudgetState?, language: AppLanguage = .current) -> [BudgetHistoryEvent] {
        guard let state else { return [] }
        var events = state.history.map { historyEvent($0, state: state, language: language) }
        if let initial = state.initialIncome {
            events.append(BudgetHistoryEvent(
                id: initial.id, createdAt: initial.createdAt, type: .income,
                amount: initial.amount, currencyCode: initial.currencyCode,
                subcategoryNameSnapshot: AppLocalization.text("Initial income", language: language), iconNameSnapshot: "plus.circle.fill",
                incomeCategoryAllocations: initial.allocations.map {
                    BudgetCategoryIncomeAllocation(categoryType: legacyCategoryType($0.category), amount: $0.amount)
                }
            ))
        }
        return events.sorted { $0.createdAt > $1.createdAt }
    }

    static func historyEvent(_ entry: AppBudgetHistoryEntry, state: AppBudgetState? = nil,
                             language: AppLanguage = .current) -> BudgetHistoryEvent {
        let operation = entry.operation
        let presentation = historyPresentation(for: operation, language: language)
        return BudgetHistoryEvent(
            id: entry.id,
            createdAt: entry.createdAt,
            type: presentation.type,
            amount: operation.amount,
            currencyCode: operation.currencyCode,
            categoryType: presentation.categoryType,
            categoryTitleSnapshot: presentation.categoryType?.localizedName(language: language),
            subcategoryID: operation.cardID ?? operation.accountID,
            subcategoryNameSnapshot: historyTitle(for: operation, state: state, language: language),
            iconNameSnapshot: operation.iconName,
            counterpartyNameSnapshot: presentation.counterparty,
            incomeCategoryAllocations: (operation.incomeCategoryAllocations ?? []).map {
                BudgetCategoryIncomeAllocation(
                    categoryType: legacyCategoryType($0.category),
                    amount: $0.amount
                )
            },
            affectsStatistics: presentation.affectsStatistics,
            hasInternalMovements: (operation.kind == .expense
                && (entry.undoDelta.essentialsPeriodCoverageAmount != nil || entry.undoDelta.wantsPeriodCoverageAmount != nil))
                || (operation.kind == .financeExpense && entry.undoDelta.financeBalanceAmounts.contains {
                $0.id != operation.accountID
            }),
            isInformational: operation.kind == .currencyDeposit || operation.kind == .currencyWithdrawal
        )
    }

    static func systemKey(_ kind: ExpenseCardKind) -> SystemSubcategoryKey? {
        switch kind {
        case .housing: return .housing
        case .food: return .food
        case .health: return .health
        case .hygiene: return .hygiene
        case .transport: return .transport
        case .household: return .household
        case .family: return .children
        case .animals: return .animals
        case .communications: return .communications
        case .shopping: return .shopping
        case .entertainment: return .entertainment
        case .hobby: return .hobby
        case .travel: return .travel
        case .restaurants: return .restaurants
        case .gifts: return .gifts
        case .sport: return .sport
        case .beauty: return .beauty
        case .subscriptions: return .subscriptions
        case .custom: return nil
        }
    }

    static func systemKey(_ kind: FinanceAccountKind) -> SystemSubcategoryKey? {
        switch kind {
        case .emergencyFund: return .emergencyFund
        case .currencySavings: return .currency
        case .goal: return .goal
        case .savings: return .savings
        }
    }

    private static func expenseCategory(
        _ category: SharedCategoryBudgetState,
        type: ExpenseCategoryType
    ) -> ExpenseCategory {
        ExpenseCategory(
            id: category.id,
            type: type,
            percentage: category.allocationPercentage,
            budgetBehavior: .sharedPool,
            housingPlannedAmount: category.housingPlannedAmount,
            subcategories: category.cards.filter { !$0.isArchived }.map { subcategory($0) }
        )
    }

    private static func financeCategory(_ finance: FinanceBudgetState) -> ExpenseCategory {
        ExpenseCategory(
            id: stableFinanceCategoryID,
            type: .savings,
            percentage: finance.allocationPercentage,
            budgetBehavior: .allocatedToCards,
            subcategories: finance.accounts.map { subcategory($0) }
        )
    }

    private static func subcategory(_ card: ExpenseCardState) -> Subcategory {
        Subcategory(
            id: card.id,
            name: card.localizedName(),
            isSystem: card.kind != .custom,
            isRequired: card.isRequired,
            isVisible: card.isVisible,
            systemKey: systemKey(card.kind),
            iconName: card.iconName,
            moneyBehavior: .expenseTracker,
            spentAmount: card.periodSpentAmount,
            familyRole: card.familyRole
        )
    }

    private static func subcategory(_ account: FinanceAccountState) -> Subcategory {
        Subcategory(
            id: account.id,
            name: account.localizedName(),
            isSystem: true,
            isRequired: [.emergencyFund, .currencySavings, .savings].contains(account.kind),
            isVisible: account.isVisible,
            systemKey: systemKey(account.kind),
            iconName: account.iconName,
            financeConfiguration: FinanceCardConfiguration(
                targetAmount: account.targetAmount, fundingRule: account.fundingRule),
            moneyBehavior: .financeAccount,
            balanceCurrencyCode: account.currencyCode
        )
    }

    private static func sharedAllocation(
        _ category: SharedCategoryBudgetState,
        type: ExpenseCategoryType,
        budgetAmount: Double
    ) -> CategoryAllocation {
        let cards = category.cards.filter { !$0.isArchived }.map { card in
            SubcategoryAllocation(
                id: card.id,
                name: card.localizedName(),
                isSystem: card.kind != .custom,
                isRequired: card.isRequired,
                isVisible: card.isVisible,
                systemKey: systemKey(card.kind),
                iconName: card.iconName,
                targetAmount: nil,
                moneyBehavior: .expenseTracker,
                balanceCurrencyCode: nil,
                allocatedAmount: money(card.periodSpentAmount),
                spentAmount: money(card.periodSpentAmount),
                remainingAmount: 0,
                monthlyExpenseAmount: money(card.periodSpentAmount)
            )
        }
        return CategoryAllocation(
            id: category.id,
            type: type,
            percentage: category.allocationPercentage,
            budgetBehavior: .sharedPool,
            allocatedAmount: signedMoney(budgetAmount),
            availableAmount: signedMoney(category.availableAmount),
            spentAmount: money(category.periodSpentAmount),
            remainingAmount: signedMoney(category.remainingAmount),
            monthlyOpeningAmount: signedMoney(category.periodOpeningAmount),
            monthlyIncomeAmount: money(category.periodIncomeAmount),
            monthlyExpenseAmount: money(category.periodSpentAmount),
            subcategoryAllocations: cards,
            housingPlannedAmount: category.housingPlannedAmount
        )
    }

    private static func financeAllocation(
        _ finance: FinanceBudgetState,
        state: AppBudgetState,
        categoryID: UUID?
    ) -> CategoryAllocation {
        let expensesByAccount = currentFinanceExpensesByAccount(state)
        let cards = finance.accounts.map { account in
            let expense = expensesByAccount[account.id, default: 0]
            return SubcategoryAllocation(
                id: account.id,
                name: account.localizedName(),
                isSystem: true,
                isRequired: [.emergencyFund, .currencySavings, .savings].contains(account.kind),
                isVisible: account.isVisible,
                systemKey: systemKey(account.kind),
                iconName: account.iconName,
                targetAmount: account.targetAmount,
                moneyBehavior: .financeAccount,
                balanceCurrencyCode: account.currencyCode,
                allocatedAmount: money(account.balanceAmount + expense),
                spentAmount: money(expense),
                remainingAmount: money(account.balanceAmount),
                monthlyExpenseAmount: money(expense)
            )
        }
        let expense = expensesByAccount.values.reduce(0, +)
        let remaining = finance.domesticBalanceAmount(baseCurrencyCode: state.currencyCode)
        return CategoryAllocation(
            id: categoryID ?? stableFinanceCategoryID,
            type: .savings,
            percentage: finance.allocationPercentage,
            budgetBehavior: .allocatedToCards,
            allocatedAmount: money(remaining + expense),
            availableAmount: money(remaining),
            spentAmount: money(expense),
            remainingAmount: money(remaining),
            monthlyOpeningAmount: 0,
            monthlyIncomeAmount: financeIncome(in: state),
            monthlyExpenseAmount: money(expense),
            subcategoryAllocations: cards
        )
    }

    private static func currentFinanceExpensesByAccount(
        _ state: AppBudgetState
    ) -> [UUID: Double] {
        state.history.reduce(into: [:]) { result, entry in
            guard entry.operation.kind == .financeExpense,
                  let accountID = entry.operation.accountID,
                  BudgetPeriod(date: entry.createdAt) == state.period else { return }
            result[accountID, default: 0] += entry.operation.amount
        }
    }

    private static func financeIncome(in state: AppBudgetState) -> Double {
        let initial = state.initialIncome.flatMap { income in
            BudgetPeriod(date: income.createdAt) == state.period
                ? income.allocations.first(where: { $0.category == .finance })?.amount : nil
        } ?? 0
        return state.history.reduce(initial) { total, entry in
            guard entry.operation.kind == .income,
                  BudgetPeriod(date: entry.createdAt) == state.period else { return total }
            let amount = entry.operation.incomeCategoryAllocations?
                .first(where: { $0.category == .finance })?.amount ?? 0
            return total + amount
        }
    }

    /// System titles follow the selected language even in older journals.
    /// User-entered snapshots remain historical: do not replace them with a
    /// card's current name after a rename or translate by matching its text.
    private static func historyTitle(for operation: AppBudgetHistoryOperation,
                                     state: AppBudgetState?, language: AppLanguage) -> String {
        switch operation.kind {
        case .income:
            return AppLocalization.text("Income", language: language)
        case .expense:
            if let card = state?.essentials.cards.first(where: { $0.id == operation.cardID })
                ?? state?.wants.cards.first(where: { $0.id == operation.cardID }), card.kind != .custom {
                return card.localizedName(language: language)
            }
        case .emergencyFundDeposit, .emergencyFundWithdrawal:
            return SystemSubcategoryKey.emergencyFund.localizedName(language: language)
        case .currencyDeposit, .currencyWithdrawal, .currencySale:
            return SystemSubcategoryKey.currency.localizedName(language: language)
        case .savingsDeposit, .savingsWithdrawal, .savingsWithdrawalToFinance,
             .savingsWithdrawalToExpenses, .savingsWithdrawalExternal:
            return SystemSubcategoryKey.savings.localizedName(language: language)
        case .goalDeposit, .goalWithdrawal, .goalCompletion:
            return operation.title
        case .financeExpense, .redistribution:
            if let account = state?.finance.accounts.first(where: { $0.id == operation.accountID }), account.kind != .goal {
                return account.localizedName(language: language)
            }
        }
        return operation.title
    }

    private static func historyPresentation(
        for operation: AppBudgetHistoryOperation, language: AppLanguage
    ) -> (
        type: BudgetHistoryEventType,
        categoryType: ExpenseCategoryType?,
        counterparty: String?,
        affectsStatistics: Bool
    ) {
        switch operation.kind {
        case .emergencyFundDeposit:
            return (.income, .savings, AppLocalization.text("Manual emergency fund deposit", language: language), true)
        case .emergencyFundWithdrawal:
            return (.categoryReallocation, .savings, AppLocalization.text("Needs", language: language), false)
        case .income:
            return (.income, nil, nil, true)
        case .expense:
            return (
                .expense,
                operation.category == .essentials ? .essentials : .wants,
                nil,
                true
            )
        case .financeExpense:
            return (.expense, .savings, nil, true)
        case .redistribution:
            return (.categoryReallocation, .savings, AppLocalization.text("Allocated across the budget", language: language), false)
        case .currencyDeposit:
            return (.manualCardDeposit, .savings, nil, false)
        case .currencyWithdrawal:
            return (.currencyWithdrawal, .savings, nil, false)
        case .currencySale:
            let received = operation.counterAmount.map {
                AppCurrencyFormatter.string(
                    $0,
                    currencyCode: operation.counterCurrencyCode ?? operation.currencyCode
                )
            }
            return (.currencyConversion, .savings, received, false)
        case .goalDeposit:
            return (.income, .savings, AppLocalization.text("Manual goal deposit", language: language), true)
        case .goalCompletion:
            return (.expense, .savings, AppLocalization.text("Goal completed", language: language), true)
        case .savingsDeposit:
            return (.income, .savings, AppLocalization.text("Manual savings deposit", language: language), true)
        case .goalWithdrawal, .savingsWithdrawal:
            return (.categoryReallocation, .savings, AppLocalization.text("Withdrawal", language: language), false)
        case .savingsWithdrawalToFinance:
            return (.categoryReallocation, .savings, AppLocalization.text("Finances", language: language), false)
        case .savingsWithdrawalToExpenses:
            return (.categoryReallocation, .savings, AppLocalization.text("Needs and Wants", language: language), false)
        case .savingsWithdrawalExternal:
            return (.expense, .savings, AppLocalization.text("External", language: language), true)
        }
    }

    private static func legacyCategoryType(
        _ category: AppBudgetIncomeCategory
    ) -> ExpenseCategoryType {
        switch category {
        case .essentials: return .essentials
        case .wants: return .wants
        case .finance: return .savings
        }
    }

    private static var stableFinanceCategoryID: UUID {
        UUID(uuidString: "00000000-0000-0000-0000-000000000003")!
    }

    private static func money(_ value: Double) -> Double {
        CoreBudgetValue.amount(value)
    }

    private static func signedMoney(_ value: Double) -> Double {
        CoreBudgetValue.signedAmount(value)
    }

}

extension AppBudgetViewModel {
    var settings: BudgetSettings {
        AppBudgetPresentationAdapter.settings(from: state)
    }

    var distribution: BudgetDistribution {
        AppBudgetPresentationAdapter.distribution(from: state)
    }

    var historyEvents: [BudgetHistoryEvent] {
        AppBudgetPresentationAdapter.historyEvents(from: state)
    }

    var lastIncomeAmount: Double {
        state?.history.reversed().first(where: { $0.operation.kind == .income })?
            .operation.amount ?? state?.initialIncome?.amount ?? 0
    }


    var storageRecoveryReport: StorageRecoveryReport {
        let budgetStatus: StorageStartupState
        switch loadStatus {
        case .missing: budgetStatus = .missing
        case .loaded: budgetStatus = .loaded
        case .recoveredFromBackup: budgetStatus = .recoveredFromBackup
        case .unsupportedSchema, .unrecoverable, .resetIncomplete: budgetStatus = .unrecoverable
        }
        return StorageRecoveryReport(budgetState: budgetStatus, history: .loaded)
    }

}
