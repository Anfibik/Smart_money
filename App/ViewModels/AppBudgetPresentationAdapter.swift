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

        return BudgetDistribution(
            income: state.periodIncomeAmount,
            categoryAllocations: [
                sharedAllocation(state.essentials, type: .essentials),
                sharedAllocation(state.wants, type: .wants),
                financeAllocation(state.finance, state: state, categoryID: financeCategoryID)
            ]
        )
    }

    static func historyEvents(from state: AppBudgetState?) -> [BudgetHistoryEvent] {
        guard let state else { return [] }
        var events = state.history.map { historyEvent($0) }
        if let initial = state.initialIncome {
            events.append(BudgetHistoryEvent(
                id: initial.id, createdAt: initial.createdAt, type: .income,
                amount: initial.amount, currencyCode: initial.currencyCode,
                subcategoryNameSnapshot: "Доход при старте", iconNameSnapshot: "plus.circle.fill",
                incomeCategoryAllocations: initial.allocations.map {
                    BudgetCategoryIncomeAllocation(categoryType: legacyCategoryType($0.category), amount: $0.amount)
                }
            ))
        }
        return events.sorted { $0.createdAt > $1.createdAt }
    }

    static func historyEvent(_ entry: AppBudgetHistoryEntry) -> BudgetHistoryEvent {
        let operation = entry.operation
        let presentation = historyPresentation(for: operation)
        return BudgetHistoryEvent(
            id: entry.id,
            createdAt: entry.createdAt,
            type: presentation.type,
            amount: operation.amount,
            currencyCode: operation.currencyCode,
            categoryType: presentation.categoryType,
            categoryTitleSnapshot: presentation.categoryType?.title,
            subcategoryID: operation.cardID ?? operation.accountID,
            subcategoryNameSnapshot: operation.title,
            iconNameSnapshot: operation.iconName,
            counterpartyNameSnapshot: presentation.counterparty,
            incomeCategoryAllocations: (operation.incomeCategoryAllocations ?? []).map {
                BudgetCategoryIncomeAllocation(
                    categoryType: legacyCategoryType($0.category),
                    amount: $0.amount
                )
            },
            affectsStatistics: presentation.affectsStatistics,
            hasInternalMovements: operation.kind == .financeExpense && entry.undoDelta.financeBalanceAmounts.contains {
                $0.id != operation.accountID
            },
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

    static func financeKind(_ key: SystemSubcategoryKey) -> FinanceAccountKind? {
        switch key {
        case .emergencyFund: return .emergencyFund
        case .currency: return .currencySavings
        case .goal: return .goal
        case .savings: return .savings
        default: return nil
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
            name: card.name,
            isSystem: card.kind != .custom,
            isRequired: card.isRequired,
            isVisible: card.isVisible,
            systemKey: systemKey(card.kind),
            iconName: card.iconName,
            percentage: 0,
            priority: SubcategoryPriorityLevel.low.rawValue,
            moneyBehavior: .expenseTracker,
            spentAmount: card.periodSpentAmount
        )
    }

    private static func subcategory(_ account: FinanceAccountState) -> Subcategory {
        Subcategory(
            id: account.id,
            name: account.name,
            isSystem: true,
            isRequired: [.emergencyFund, .currencySavings, .savings].contains(account.kind),
            isVisible: account.isVisible,
            systemKey: systemKey(account.kind),
            iconName: account.iconName,
            percentage: account.fundingRule.weight,
            minLimit: account.fundingRule.minimumBalance > 0
                ? account.fundingRule.minimumBalance
                : nil,
            maxLimit: account.targetAmount,
            priority: legacyPriority(account.fundingRule.priority).rawValue,
            fundingMode: account.participatesInIncomeDistribution ? .automatic : .manualOnly,
            moneyBehavior: .financeAccount,
            balanceCurrencyCode: account.currencyCode
        )
    }

    private static func sharedAllocation(
        _ category: SharedCategoryBudgetState,
        type: ExpenseCategoryType
    ) -> CategoryAllocation {
        let cards = category.cards.filter { !$0.isArchived }.map { card in
            SubcategoryAllocation(
                id: card.id,
                name: card.name,
                isSystem: card.kind != .custom,
                isRequired: card.isRequired,
                isVisible: card.isVisible,
                systemKey: systemKey(card.kind),
                iconName: card.iconName,
                basePercentage: 0,
                fixedMinimumPercentage: nil,
                minLimit: nil,
                requiresMinimumAmount: false,
                maxLimit: nil,
                priority: SubcategoryPriorityLevel.low.rawValue,
                fundingMode: .automatic,
                moneyBehavior: .expenseTracker,
                balanceCurrencyCode: nil,
                percentage: 0,
                allocatedAmount: money(card.periodSpentAmount),
                spentAmount: money(card.periodSpentAmount),
                remainingAmount: 0,
                deficitAmount: 0,
                monthlyIncomeAmount: 0,
                monthlyIncomeDistributionAmount: 0,
                monthlyOtherIncomingAmount: 0,
                monthlyExpenseAmount: money(card.periodSpentAmount),
                monthlyOtherOutgoingAmount: 0
            )
        }
        return CategoryAllocation(
            id: category.id,
            type: type,
            percentage: category.allocationPercentage,
            budgetBehavior: .sharedPool,
            reserveSystemKey: nil,
            allocatedAmount: money(category.periodTrackedAmount),
            availableAmount: signedMoney(category.availableAmount),
            reservedAmount: 0,
            spentAmount: money(category.periodSpentAmount),
            remainingAmount: signedMoney(category.remainingAmount),
            monthlyOpeningAmount: signedMoney(category.periodOpeningAmount),
            monthlyIncomeAmount: money(category.periodIncomeAmount),
            monthlyExpenseAmount: money(category.periodSpentAmount),
            monthlyOtherOutgoingAmount: 0,
            subcategoryAllocations: cards,
            deficitAmount: 0,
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
                name: account.name,
                isSystem: true,
                isRequired: [.emergencyFund, .currencySavings, .savings].contains(account.kind),
                isVisible: account.isVisible,
                systemKey: systemKey(account.kind),
                iconName: account.iconName,
                basePercentage: account.fundingRule.weight,
                fixedMinimumPercentage: nil,
                minLimit: account.fundingRule.minimumBalance > 0
                    ? account.fundingRule.minimumBalance
                    : nil,
                requiresMinimumAmount: false,
                maxLimit: account.targetAmount,
                priority: legacyPriority(account.fundingRule.priority).rawValue,
                fundingMode: account.participatesInIncomeDistribution ? .automatic : .manualOnly,
                moneyBehavior: .financeAccount,
                balanceCurrencyCode: account.currencyCode,
                percentage: account.fundingRule.weight,
                allocatedAmount: money(account.balanceAmount + expense),
                spentAmount: money(expense),
                remainingAmount: money(account.balanceAmount),
                deficitAmount: money(max(0, account.fundingRule.minimumBalance - account.balanceAmount)),
                monthlyIncomeAmount: 0,
                monthlyIncomeDistributionAmount: 0,
                monthlyOtherIncomingAmount: 0,
                monthlyExpenseAmount: money(expense),
                monthlyOtherOutgoingAmount: 0
            )
        }
        let expense = expensesByAccount.values.reduce(0, +)
        let remaining = finance.domesticBalanceAmount(baseCurrencyCode: state.currencyCode)
        return CategoryAllocation(
            id: categoryID ?? stableFinanceCategoryID,
            type: .savings,
            percentage: finance.allocationPercentage,
            budgetBehavior: .allocatedToCards,
            reserveSystemKey: nil,
            allocatedAmount: money(remaining + expense),
            availableAmount: money(remaining),
            reservedAmount: 0,
            spentAmount: money(expense),
            remainingAmount: money(remaining),
            monthlyOpeningAmount: 0,
            monthlyIncomeAmount: financeIncome(in: state),
            monthlyExpenseAmount: money(expense),
            monthlyOtherOutgoingAmount: 0,
            subcategoryAllocations: cards,
            deficitAmount: money(cards.reduce(0) { $0 + $1.deficitAmount })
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

    private static func historyPresentation(
        for operation: AppBudgetHistoryOperation
    ) -> (
        type: BudgetHistoryEventType,
        categoryType: ExpenseCategoryType?,
        counterparty: String?,
        affectsStatistics: Bool
    ) {
        switch operation.kind {
        case .emergencyFundDeposit:
            return (.income, .savings, "Ручное пополнение подушки", true)
        case .emergencyFundWithdrawal:
            return (.categoryReallocation, .savings, "Основные", false)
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
            return (.categoryReallocation, .savings, "Распределено по бюджету", false)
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
            return (.income, .savings, "Ручное пополнение цели", true)
        case .goalCompletion:
            return (.expense, .savings, "Цель выполнена", true)
        case .savingsDeposit:
            return (.income, .savings, "Ручное пополнение накоплений", true)
        case .goalWithdrawal, .savingsWithdrawal:
            return (.categoryReallocation, .savings, "Извлечение", false)
        case .savingsWithdrawalToFinance:
            return (.categoryReallocation, .savings, "Финансы", false)
        case .savingsWithdrawalToExpenses:
            return (.categoryReallocation, .savings, "Основные и Желаемые", false)
        case .savingsWithdrawalExternal:
            return (.expense, .savings, "Внешнее", true)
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

    private static func legacyPriority(
        _ priority: FinanceFundingPriority
    ) -> SubcategoryPriorityLevel {
        switch priority {
        case .low: return .low
        case .medium: return .medium
        case .high: return .high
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
        case .unsupportedSchema, .unrecoverable: budgetStatus = .unrecoverable
        }
        return StorageRecoveryReport(budgetState: budgetStatus, history: .loaded)
    }

    func addIncome(_ value: Double) {
        do { try addIncome(value, for: BudgetPeriod(date: Date())) } catch { showOperationError(error) }
    }

    func addExpense(
        categoryType: ExpenseCategoryType,
        subcategoryID: UUID,
        amount: Double,
        fundingStrategy: ExpenseFundingStrategy = .categoryFirst
    ) {
        _ = payExpense(
            categoryType: categoryType,
            subcategoryID: subcategoryID,
            amount: amount,
            fundingStrategy: fundingStrategy
        )
    }

    func addExpenseWithAutomaticForcedCoverage(
        categoryType: ExpenseCategoryType,
        subcategoryID: UUID,
        amount: Double,
        fundingStrategy: ExpenseFundingStrategy = .categoryFirst
    ) -> Bool {
        payExpense(
            categoryType: categoryType,
            subcategoryID: subcategoryID,
            amount: amount,
            fundingStrategy: fundingStrategy
        )
    }

    func addExpenseWithManualForcedCoverage(
        categoryType: ExpenseCategoryType,
        subcategoryID: UUID,
        amount: Double,
        allocations: [UUID: Double],
        fundingStrategy: ExpenseFundingStrategy = .categoryFirst
    ) -> Bool {
        payExpense(
            categoryType: categoryType,
            subcategoryID: subcategoryID,
            amount: amount,
            fundingStrategy: fundingStrategy
        )
    }

    func expenseCoverageRequirement(
        categoryType: ExpenseCategoryType,
        subcategoryID: UUID,
        amount: Double
    ) -> CategoryCoverageRequirement? {
        nil
    }

    func expenseFundingPreview(
        categoryType: ExpenseCategoryType,
        subcategoryID: UUID,
        amount: Double,
        fundingStrategy: ExpenseFundingStrategy = .categoryFirst
    ) -> ExpenseFundingPreview? {
        guard amount > 0, state != nil else { return nil }
        if sharedKind(categoryType) != nil {
            return ExpenseFundingPreview(
                amount: amount,
                immediateLines: [
                    ExpenseFundingLine(
                        subcategoryID: nil,
                        title: "Бюджет «\(categoryType.title)»",
                        iconName: "square.stack.3d.up.fill",
                        amount: amount,
                        kind: .categoryPool
                    )
                ],
                confirmationLines: [],
                uncoveredAmount: 0
            )
        }

        return nil
    }

    func availableRecommendedCards(
        for categoryType: ExpenseCategoryType
    ) -> [RecommendedCardTemplate] {
        guard state != nil else { return [] }
        switch categoryType {
        case .essentials, .wants:
            guard let kind = sharedKind(categoryType) else { return [] }
            return expenseCards(in: kind, visible: false).compactMap { card in
                guard let key = AppBudgetPresentationAdapter.systemKey(card.kind) else {
                    return nil
                }
                return recommendation(key, name: card.name, iconName: card.iconName)
            }
        case .savings:
            return []
        }
    }

    @discardableResult
    func addRecommendedSubcategory(systemKey: SystemSubcategoryKey) -> Bool {
        // Финансы имеют закрытый каталог: цели создаются только через форму
        // с обязательными названием и суммой, остальные карты системные.
        if systemKey == .goal || systemKey == .savings {
            return false
        }
        guard var updated = state else { return false }
        if let shared = sharedKind(for: systemKey) {
            var category = shared == .essentials ? updated.essentials : updated.wants
            guard let index = category.cards.firstIndex(where: {
                               AppBudgetPresentationAdapter.systemKey($0.kind) == systemKey
            }) else { return false }
            guard !category.cards[index].isVisible else { return false }
            category.cards[index].isVisible = true
            if shared == .essentials { updated.essentials = category } else { updated.wants = category }
        } else if let financeKind = AppBudgetPresentationAdapter.financeKind(systemKey) {
            if let index = updated.finance.accounts.firstIndex(where: { $0.kind == financeKind }) {
                guard !updated.finance.accounts[index].isVisible else { return false }
                updated.finance.accounts[index].isVisible = true
            } else {
                let definition = SystemCardCatalog.standard.definition(for: systemKey)
                updated.finance.accounts.append(
                    FinanceAccountState(
                        kind: financeKind,
                        name: definition.name,
                        iconName: definition.iconName,
                        fundingRule: FinanceFundingRule(
                            weight: definition.defaultPercentage,
                            minimumBalance: definition.defaultMinLimit,
                            priority: financePriority(definition.defaultPriority),
                            isAutomatic: definition.fundingMode == .automatic
                        )
                    )
                )
            }
        } else {
            return false
        }
        do {
            try commitPresentationState(updated)
            return true
        } catch {
            return false
        }
    }

    func newSubcategoryCoverageRequirement(
        categoryType: ExpenseCategoryType,
        minLimit: Double
    ) -> CategoryCoverageRequirement? {
        nil
    }

    @discardableResult
    func addCustomSubcategory(
        categoryType: ExpenseCategoryType,
        name: String,
        iconName: String,
        percentage: Double,
        minLimit: Double,
        maxLimit: Double,
        priority: SubcategoryPriorityLevel,
        requiresMinimumAmount: Bool = false
    ) -> Result<UUID, AddSubcategoryError> {
        addCustomPresentationCard(
            categoryType: categoryType,
            name: name,
            iconName: iconName,
            percentage: percentage,
            minLimit: minLimit,
            maxLimit: maxLimit,
            priority: priority
        )
    }

    func addCustomSubcategoryWithAutomaticForcedCoverage(
        categoryType: ExpenseCategoryType,
        name: String,
        iconName: String,
        percentage: Double,
        minLimit: Double,
        maxLimit: Double,
        priority: SubcategoryPriorityLevel,
        requiresMinimumAmount: Bool = false
    ) -> Result<UUID, AddSubcategoryError> {
        addCustomSubcategory(
            categoryType: categoryType,
            name: name,
            iconName: iconName,
            percentage: percentage,
            minLimit: minLimit,
            maxLimit: maxLimit,
            priority: priority,
            requiresMinimumAmount: requiresMinimumAmount
        )
    }

    func addCustomSubcategoryWithManualForcedCoverage(
        categoryType: ExpenseCategoryType,
        name: String,
        iconName: String,
        percentage: Double,
        minLimit: Double,
        maxLimit: Double,
        priority: SubcategoryPriorityLevel,
        allocations: [UUID: Double],
        requiresMinimumAmount: Bool = false
    ) -> Result<UUID, AddSubcategoryError> {
        addCustomSubcategory(
            categoryType: categoryType,
            name: name,
            iconName: iconName,
            percentage: percentage,
            minLimit: minLimit,
            maxLimit: maxLimit,
            priority: priority,
            requiresMinimumAmount: requiresMinimumAmount
        )
    }

    func updateSubcategory(
        categoryType: ExpenseCategoryType,
        subcategoryID: UUID,
        name: String,
        iconName: String,
        percentage: Double,
        minLimit: Double,
        maxLimit: Double,
        priority: SubcategoryPriorityLevel,
        requiresMinimumAmount: Bool = false
    ) {
        guard var updated = state else { return }
        if let shared = sharedKind(categoryType) {
            var category = shared == .essentials ? updated.essentials : updated.wants
            guard let index = category.cards.firstIndex(where: { $0.id == subcategoryID }) else { return }
            if category.cards[index].kind == .custom {
                category.cards[index].name = CoreBudgetValue.nonEmpty(name, fallback: category.cards[index].name)
                category.cards[index].iconName = CoreBudgetValue.nonEmpty(iconName, fallback: category.cards[index].iconName)
            }
            if shared == .essentials { updated.essentials = category } else { updated.wants = category }
        } else {
            return
        }
        do { try commitPresentationState(updated) } catch { showOperationError(error) }
    }

    func deleteSubcategory(categoryType: ExpenseCategoryType, subcategoryID: UUID) {
        guard var updated = state else { return }
        if let shared = sharedKind(categoryType) {
            var category = shared == .essentials ? updated.essentials : updated.wants
            guard let index = category.cards.firstIndex(where: { $0.id == subcategoryID }),
                  !category.cards[index].isRequired else { return }
            if category.cards[index].kind == .custom {
                if category.cards[index].periodSpentAmount > 0 {
                    category.cards[index].isVisible = false
                } else {
                    category.cards[index].isVisible = false
                    category.cards[index].isArchived = true
                }
            } else {
                category.cards[index].isVisible = false
            }
            if shared == .essentials { updated.essentials = category } else { updated.wants = category }
        } else {
            return
        }
        do { try commitPresentationState(updated) } catch { showOperationError(error) }
    }

    private func payExpense(
        categoryType: ExpenseCategoryType,
        subcategoryID: UUID,
        amount: Double,
        fundingStrategy: ExpenseFundingStrategy = .categoryFirst
    ) -> Bool {
        guard let shared = sharedKind(categoryType) else { return false }
        do {
            try registerExpense(category: shared, cardID: subcategoryID, amount: amount,
                                for: BudgetPeriod(date: Date()))
            return true
        } catch {
            return false
        }
    }

    private func addCustomPresentationCard(
        categoryType: ExpenseCategoryType,
        name: String,
        iconName: String,
        percentage: Double,
        minLimit: Double,
        maxLimit: Double,
        priority: SubcategoryPriorityLevel
    ) -> Result<UUID, AddSubcategoryError> {
        let normalizedName = name.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !normalizedName.isEmpty, var updated = state else {
            return .failure(.invalidParameters)
        }
        let id = UUID()
        if categoryType == .essentials {
            return .failure(.categoryIsFixed)
        } else if categoryType == .wants {
            updated.wants.cards.append(
                ExpenseCardState(
                    id: id,
                    kind: .custom,
                    name: normalizedName,
                    iconName: iconName
                )
            )
        } else {
            return .failure(.categoryIsFixed)
        }
        do {
            try commitPresentationState(updated)
            return .success(id)
        } catch {
            return .failure(.invariantViolation)
        }
    }

    private func recommendation(
        _ key: SystemSubcategoryKey,
        name: String? = nil,
        iconName: String? = nil
    ) -> RecommendedCardTemplate {
        let definition = SystemCardCatalog.standard.definition(for: key)
        return RecommendedCardTemplate(
            systemKey: key,
            categoryType: definition.categoryType,
            name: name ?? definition.name,
            iconName: iconName ?? definition.iconName,
            description: definition.description,
            percentage: definition.defaultPercentage,
            minLimit: definition.defaultMinLimit > 0 ? definition.defaultMinLimit : nil,
            maxLimit: nil,
            priority: definition.defaultPriority.rawValue,
            fundingMode: definition.fundingMode,
            moneyBehavior: definition.categoryType.defaultCardMoneyBehavior(systemKey: key),
            balanceCurrencyCode: key == .currency ? ForeignCurrencyType.usd.rawValue : nil
        )
    }

    private func sharedKind(_ type: ExpenseCategoryType) -> SharedExpenseCategoryKind? {
        switch type {
        case .essentials: return .essentials
        case .wants: return .wants
        case .savings: return nil
        }
    }

    private func sharedKind(for key: SystemSubcategoryKey) -> SharedExpenseCategoryKind? {
        switch SystemCardCatalog.standard.definition(for: key).categoryType {
        case .essentials: return .essentials
        case .wants: return .wants
        case .savings: return nil
        }
    }

    private func financePriority(
        _ priority: SubcategoryPriorityLevel
    ) -> FinanceFundingPriority {
        switch priority {
        case .low: return .low
        case .medium: return .medium
        case .high: return .high
        }
    }
}
