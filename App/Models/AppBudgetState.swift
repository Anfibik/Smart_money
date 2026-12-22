import Foundation

/// Состояние чистой установки нового ядра. Жильё — только визуальный ориентир.
struct AppBudgetState: Codable, Hashable {
    static let currentSchemaVersion = 7

    let schemaVersion: Int
    var currencyCode: String
    var period: BudgetPeriod
    /// Общий баланс на начало текущего месяца во внутренней валюте.
    var periodOpeningAmount: Double
    var periodIncomeAmount: Double
    var essentials: SharedCategoryBudgetState
    var wants: SharedCategoryBudgetState
    var finance: FinanceBudgetState
    var monthlySnapshots: [BudgetMonthlySnapshot]
    var history: [AppBudgetHistoryEntry]
    var initialIncome: InitialBudgetIncome?
    /// Visual order only; never changes financial allocation priorities.
    var cardDisplayOrder: [ExpenseCategoryType: [UUID]] = [:]
    var scheduledExpenses: [ScheduledExpense] = []

    init(
        schemaVersion: Int = AppBudgetState.currentSchemaVersion,
        currencyCode: String,
        period: BudgetPeriod,
        periodOpeningAmount: Double = 0,
        periodIncomeAmount: Double = 0,
        essentials: SharedCategoryBudgetState,
        wants: SharedCategoryBudgetState,
        finance: FinanceBudgetState,
        monthlySnapshots: [BudgetMonthlySnapshot] = [],
        history: [AppBudgetHistoryEntry] = []
    ) {
        self.schemaVersion = max(1, schemaVersion)
        self.currencyCode = CoreBudgetValue.currencyCode(currencyCode)
        self.period = period
        self.periodOpeningAmount = CoreBudgetValue.signedAmount(periodOpeningAmount)
        self.periodIncomeAmount = CoreBudgetValue.amount(periodIncomeAmount)
        self.essentials = Self.category(essentials, forcedKind: .essentials)
        self.wants = Self.category(wants, forcedKind: .wants)
        self.finance = finance
        self.monthlySnapshots = monthlySnapshots
        self.history = history
    }

    private enum CodingKeys: String, CodingKey {
        case schemaVersion
        case currencyCode
        case period
        case periodOpeningAmount
        case periodIncomeAmount
        case essentials
        case wants
        case finance
        case monthlySnapshots
        case history
        case initialIncome
        case cardDisplayOrder
        case scheduledExpenses
    }

    init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        self.init(
            schemaVersion: try container.decode(Int.self, forKey: .schemaVersion),
            currencyCode: try container.decode(String.self, forKey: .currencyCode),
            period: try container.decode(BudgetPeriod.self, forKey: .period),
            periodOpeningAmount: try container.decodeIfPresent(Double.self, forKey: .periodOpeningAmount) ?? 0,
            periodIncomeAmount: try container.decode(Double.self, forKey: .periodIncomeAmount),
            essentials: try container.decode(SharedCategoryBudgetState.self, forKey: .essentials),
            wants: try container.decode(SharedCategoryBudgetState.self, forKey: .wants),
            finance: try container.decode(FinanceBudgetState.self, forKey: .finance),
            monthlySnapshots: try container.decodeIfPresent([BudgetMonthlySnapshot].self, forKey: .monthlySnapshots) ?? [],
            history: try container.decode([AppBudgetHistoryEntry].self, forKey: .history)
        )
        cardDisplayOrder = try container.decodeIfPresent([ExpenseCategoryType: [UUID]].self, forKey: .cardDisplayOrder) ?? [:]
        initialIncome = try container.decodeIfPresent(InitialBudgetIncome.self, forKey: .initialIncome)
        scheduledExpenses = try container.decodeIfPresent([ScheduledExpense].self, forKey: .scheduledExpenses) ?? []
    }

    var sharedCategories: [SharedCategoryBudgetState] {
        [essentials, wants]
    }

    var periodSpentAmount: Double {
        essentials.periodSpentAmount
            + wants.periodSpentAmount
            + periodExternalFinanceExpenseAmount
    }

    /// Деньги, которые действительно покинули приложение через финансовые
    /// карты. Внутренние переводы между бюджетами сюда не входят.
    var periodExternalFinanceExpenseAmount: Double {
        history.reduce(0) { total, entry in
            guard BudgetPeriod(date: entry.createdAt) == period else {
                return total
            }
            switch entry.operation.kind {
            case .financeExpense, .savingsWithdrawalExternal, .goalCompletion:
                return total + entry.operation.amount
            default:
                return total
            }
        }
    }

    var totalAllocationPercentage: Double {
        essentials.allocationPercentage
            + wants.allocationPercentage
            + finance.allocationPercentage
    }

    var hasValidAllocationPlan: Bool {
        totalAllocationPercentage.isFinite
            && totalAllocationPercentage <= 100.000_001
    }

    var domesticRemainingAmount: Double {
        essentials.availableAmount
            + wants.availableAmount
            + finance.domesticBalanceAmount(baseCurrencyCode: currencyCode)
    }

    /// Funding another category reduces cash, not the donor's monthly budget.
    /// Deriving outgoing coverage from the journal also repairs the display
    /// for already saved operations, without changing balances or file format.
    var periodCategoryBudgetAmounts: [SharedExpenseCategoryKind: Double] {
        periodCategoryFunding.budgets
    }

    var periodCategoryFunding: (budgets: [SharedExpenseCategoryKind: Double], fromSavings: [SharedExpenseCategoryKind: Double]) {
        var provided: [SharedExpenseCategoryKind: Double] = [:]
        var fromSavings: [SharedExpenseCategoryKind: Double] = [:]
        for entry in history where entry.operation.kind == .expense && entry.undoDelta.periodAfter == period {
            guard let recipient = entry.operation.category else { continue }
            if entry.operation.savingsSourceID != nil {
                fromSavings[recipient, default: 0] += entry.operation.amount
                continue
            }
            let donor: SharedExpenseCategoryKind = recipient == .essentials ? .wants : .essentials
            let change = donor == .essentials
                ? entry.undoDelta.essentialsAvailableAmount : entry.undoDelta.wantsAvailableAmount
            guard let change, change.beforeAmount > change.afterAmount else { continue }
            provided[donor, default: 0] += change.beforeAmount - change.afterAmount
        }
        return ([
            .essentials: CoreBudgetValue.signedAmount(essentials.periodTrackedAmount + provided[.essentials, default: 0]),
            .wants: CoreBudgetValue.signedAmount(wants.periodTrackedAmount + provided[.wants, default: 0])
        ], fromSavings)
    }

    var hasValidInvariants: Bool {
        guard schemaVersion == Self.currentSchemaVersion,
              !currencyCode.isEmpty,
              currencyCode == CoreBudgetValue.currencyCode(currencyCode),
              period.year >= 1,
              (1...12).contains(period.month),
              periodOpeningAmount.isFinite,
              periodIncomeAmount.isFinite,
              periodIncomeAmount >= 0,
              essentials.kind == .essentials,
              wants.kind == .wants,
              essentials.cards.map(\.kind) == ExpenseCardKind.essentialsCatalog,
              wants.cards.allSatisfy({ $0.kind.category == .wants || $0.kind == .custom }),
              wants.housingPlannedAmount == 0,
              Self.isValid(essentials),
              Self.isValid(wants),
              Self.isValid(finance) else {
            return false
        }

        let cardIDs = sharedCategories.flatMap(\.cards).map(\.id)
        if !scheduledExpenses.isEmpty {
            let activeIDs = Set(sharedCategories.flatMap(\.cards).filter { !$0.isArchived }.map(\.id))
            guard Set(scheduledExpenses.map(\.id)).count == scheduledExpenses.count,
                  scheduledExpenses.allSatisfy({ activeIDs.contains($0.cardID) && $0.isValid }) else { return false }
        }
        let accountIDs = finance.accounts.map(\.id)
        let historyIDs = history.map(\.id)
        let snapshotPeriods = monthlySnapshots.map(\.period.key)
        let standardWantsKinds = wants.cards
            .map(\.kind)
            .filter { $0 != .custom }
        let wantsCatalogPositions = standardWantsKinds.compactMap {
            ExpenseCardKind.wantsCatalog.firstIndex(of: $0)
        }
        return Set(cardIDs).count == cardIDs.count
            && Set(accountIDs).count == accountIDs.count
            && Set(historyIDs).count == historyIDs.count
            && monthlySnapshots.allSatisfy(\.isValid)
            && Set(snapshotPeriods).count == snapshotPeriods.count
            && monthlySnapshots.allSatisfy {
                Self.periodIndex($0.period) < Self.periodIndex(period)
            }
            && zip(monthlySnapshots, monthlySnapshots.dropFirst()).allSatisfy {
                Self.periodIndex($0.period) < Self.periodIndex($1.period)
            }
            && Set(standardWantsKinds).count == standardWantsKinds.count
            && wantsCatalogPositions == wantsCatalogPositions.sorted()
            && history.allSatisfy(\.isValid)
    }

    private static func category(
        _ category: SharedCategoryBudgetState,
        forcedKind: SharedExpenseCategoryKind
    ) -> SharedCategoryBudgetState {
        SharedCategoryBudgetState(
            id: category.id,
            kind: forcedKind,
            allocationPercentage: category.allocationPercentage,
            availableAmount: category.availableAmount,
            periodCoverageAmount: category.periodCoverageAmount,
            periodOpeningAmount: category.periodOpeningAmount,
            periodIncomeAmount: category.periodIncomeAmount,
            cards: category.cards,
            housingPlannedAmount: category.housingPlannedAmount
        )
    }

    static func isValid(_ category: SharedCategoryBudgetState) -> Bool {
        guard category.allocationPercentage.isFinite,
              (0...100).contains(category.allocationPercentage),
              category.availableAmount.isFinite,
              category.periodCoverageAmount.isFinite,
              category.periodCoverageAmount >= 0,
              category.periodCoverageAmount * 100 <= Double(Int64(1) << 52),
              category.periodOpeningAmount.isFinite,
              category.periodIncomeAmount.isFinite,
              category.periodIncomeAmount >= 0,
              category.cards.allSatisfy({ card in
                  card.periodSpentAmount.isFinite
                      && card.periodSpentAmount >= 0
                      && !card.name.isEmpty
                      && !card.iconName.isEmpty
                      && (!card.isArchived || (card.kind == .custom && !card.isVisible))
                      && card.isRequired == card.kind.isAlwaysVisible
                      && (!card.isRequired || card.isVisible)
                      && (!card.kind.isAlwaysVisible
                          || (card.isRequired && card.isVisible))
              }) else {
            return false
        }

        return category.housingPlannedAmount.isFinite && category.housingPlannedAmount >= 0
    }

    static func isValid(_ finance: FinanceBudgetState) -> Bool {
        finance.allocationPercentage.isFinite
            && (0...100).contains(finance.allocationPercentage)
            && finance.unallocatedAmount.isFinite
            && finance.unallocatedAmount >= 0
            && finance.accounts.allSatisfy { account in
                account.balanceAmount.isFinite
                    && account.balanceAmount >= 0
                    && (account.exchangeRate.map(ForeignHolding.validRate) ?? true)
                    && !account.name.isEmpty
                    && !account.iconName.isEmpty
                    && (account.targetAmount?.isFinite ?? true)
                    && (account.targetAmount.map { $0 >= 0 } ?? true)
                    && account.fundingRule.weight.isFinite
                    && (0...100).contains(account.fundingRule.weight)
                    && account.fundingRule.minimumBalance.isFinite
                    && account.fundingRule.minimumBalance >= 0
                    && (!Self.mandatoryFinanceKinds.contains(account.kind) || account.isVisible)
                    && (account.kind.usesForeignCurrency
                        ? !(account.currencyCode ?? "").isEmpty
                        : account.currencyCode == nil)
            }
    }

    private static let mandatoryFinanceKinds: Set<FinanceAccountKind> = [
        .emergencyFund, .currencySavings, .savings
    ]

    private static func periodIndex(_ period: BudgetPeriod) -> Int {
        period.year * 12 + period.month - 1
    }
}
