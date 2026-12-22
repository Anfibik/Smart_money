import Foundation

/// Income already included in the capital entered during onboarding.
/// Kept outside reversible transactions: deleting it must not remove start-up money.
struct InitialBudgetIncome: Codable, Hashable {
    var id = UUID()
    let createdAt: Date
    let amount: Double
    let currencyCode: String
    let allocations: [AppBudgetIncomeAllocation]
}

/// Типы денежных операций нового ядра. Название и иконка сохраняются в записи,
/// поэтому история не меняется после переименования или скрытия карточки.
enum AppBudgetHistoryKind: String, Codable, Hashable {
    case emergencyFundDeposit
    case emergencyFundWithdrawal
    case income
    case expense
    case financeExpense
    case redistribution
    case currencyDeposit
    case currencyWithdrawal
    case currencySale
    case goalDeposit
    case goalWithdrawal
    case goalCompletion
    case savingsDeposit
    /// Оставлен для чтения операций, созданных до разделения направлений.
    case savingsWithdrawal
    case savingsWithdrawalToFinance
    case savingsWithdrawalToExpenses
    case savingsWithdrawalExternal
}

enum AppBudgetIncomeCategory: String, Codable, CaseIterable, Hashable {
    case essentials
    case wants
    case finance
}

struct AppBudgetIncomeAllocation: Codable, Hashable {
    let category: AppBudgetIncomeCategory
    let amount: Double

    init(category: AppBudgetIncomeCategory, amount: Double) {
        self.category = category
        self.amount = (amount * 100).rounded() / 100
    }

    var isValid: Bool {
        amount.isFinite && amount > 0
    }
}

struct AppBudgetHistoryOperation: Codable, Hashable {
    let kind: AppBudgetHistoryKind
    let amount: Double
    let currencyCode: String
    let title: String
    let iconName: String
    let category: SharedExpenseCategoryKind?
    let cardID: UUID?
    let savingsSourceID: UUID?
    let accountID: UUID?
    let exchangeRate: Double?
    let counterAmount: Double?
    let counterCurrencyCode: String?
    /// Фактическое распределение дохода. Optional сохраняет чтение записей,
    /// созданных до появления категорийного снимка.
    let incomeCategoryAllocations: [AppBudgetIncomeAllocation]?

    init(
        kind: AppBudgetHistoryKind,
        amount: Double,
        currencyCode: String,
        title: String,
        iconName: String,
        category: SharedExpenseCategoryKind? = nil,
        cardID: UUID? = nil,
        savingsSourceID: UUID? = nil,
        accountID: UUID? = nil,
        exchangeRate: Double? = nil,
        counterAmount: Double? = nil,
        counterCurrencyCode: String? = nil,
        incomeCategoryAllocations: [AppBudgetIncomeAllocation]? = nil
    ) {
        self.kind = kind
        self.amount = amount
        self.currencyCode = currencyCode
        self.title = title
        self.iconName = iconName
        self.category = category
        self.cardID = cardID
        self.savingsSourceID = savingsSourceID
        self.accountID = accountID
        self.exchangeRate = exchangeRate
        self.counterAmount = counterAmount
        self.counterCurrencyCode = counterCurrencyCode
        self.incomeCategoryAllocations = incomeCategoryAllocations
    }

    var isValid: Bool {
        amount.isFinite
            && amount > 0
            && !currencyCode.isEmpty
            && currencyCode == CoreBudgetValue.currencyCode(currencyCode)
            && !title.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
            && !iconName.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
            && (exchangeRate.map { $0.isFinite && $0 > 0 } ?? true)
            && (counterAmount.map { $0.isFinite && $0 > 0 } ?? true)
            && (counterCurrencyCode.map {
                !$0.isEmpty && $0 == CoreBudgetValue.currencyCode($0)
            } ?? true)
            && referencesAreValid
            && incomeAllocationsAreValid
    }

    private var incomeAllocationsAreValid: Bool {
        guard kind == .income else { return incomeCategoryAllocations == nil }
        guard let incomeCategoryAllocations else { return true }
        return !incomeCategoryAllocations.isEmpty
            && incomeCategoryAllocations.allSatisfy(\.isValid)
            && Set(incomeCategoryAllocations.map(\.category)).count == incomeCategoryAllocations.count
            && incomeCategoryAllocations.reduce(0) { $0 + $1.amount } <= amount + 0.01
    }

    private var referencesAreValid: Bool {
        guard savingsSourceID == nil || kind == .expense else { return false }
        switch kind {
        case .income:
            return category == nil && cardID == nil && accountID == nil
        case .expense:
            return category != nil && cardID != nil && accountID == nil
        case .financeExpense, .redistribution, .currencyDeposit, .currencySale,
             .emergencyFundDeposit, .emergencyFundWithdrawal, .currencyWithdrawal,
             .goalDeposit, .goalWithdrawal, .goalCompletion,
             .savingsDeposit, .savingsWithdrawal,
             .savingsWithdrawalToFinance, .savingsWithdrawalToExpenses,
             .savingsWithdrawalExternal:
            return category == nil && cardID == nil && accountID != nil
        }
    }
}

/// Одно изменившееся денежное значение. Пара значений нужна не только для
/// отмены, но и для защиты от применения дельты к уже изменённому состоянию.
struct BudgetAmountDelta: Codable, Hashable {
    let beforeAmount: Double
    let afterAmount: Double

    var isValid: Bool {
        beforeAmount.isFinite && beforeAmount >= 0
            && afterAmount.isFinite && afterAmount >= 0
            && beforeAmount != afterAmount
    }

    var isSignedValid: Bool {
        beforeAmount.isFinite
            && afterAmount.isFinite
            && beforeAmount != afterAmount
    }
}

struct IdentifiedBudgetAmountDelta: Codable, Hashable {
    let id: UUID
    let beforeAmount: Double
    let afterAmount: Double

    var isValid: Bool {
        BudgetAmountDelta(
            beforeAmount: beforeAmount,
            afterAmount: afterAmount
        ).isValid
    }
}

struct BudgetMonthlySnapshotsDelta: Codable, Hashable {
    let before: [BudgetMonthlySnapshot]
    let after: [BudgetMonthlySnapshot]

    var isValid: Bool {
        before != after
            && Self.isValid(before)
            && Self.isValid(after)
    }

    private static func isValid(_ snapshots: [BudgetMonthlySnapshot]) -> Bool {
        snapshots.allSatisfy(\.isValid)
            && Set(snapshots.map(\.id)).count == snapshots.count
    }
}

struct RemovedFinanceAccountDelta: Codable, Hashable {
    let index: Int
    let account: FinanceAccountState

    var isValid: Bool {
        index >= 0 && account.balanceAmount.isFinite && account.balanceAmount >= 0
    }
}

/// Компактная обратимая дельта. Настройки и каталоги карточек не дублируются.
struct AppBudgetOperationDelta: Codable, Hashable {
    let periodBefore: BudgetPeriod
    let periodAfter: BudgetPeriod
    let periodOpeningAmount: BudgetAmountDelta?
    let periodIncomeAmount: BudgetAmountDelta?
    let essentialsAvailableAmount: BudgetAmountDelta?
    let essentialsPeriodCoverageAmount: BudgetAmountDelta?
    let essentialsPeriodOpeningAmount: BudgetAmountDelta?
    let essentialsPeriodIncomeAmount: BudgetAmountDelta?
    let wantsAvailableAmount: BudgetAmountDelta?
    let wantsPeriodCoverageAmount: BudgetAmountDelta?
    let wantsPeriodOpeningAmount: BudgetAmountDelta?
    let wantsPeriodIncomeAmount: BudgetAmountDelta?
    let financeUnallocatedAmount: BudgetAmountDelta?
    let monthlySnapshots: BudgetMonthlySnapshotsDelta?
    let cardSpentAmounts: [IdentifiedBudgetAmountDelta]
    let financeBalanceAmounts: [IdentifiedBudgetAmountDelta]
    let removedFinanceAccounts: [RemovedFinanceAccountDelta]
    let financeAccountIDsAfterRemoval: [UUID]?

    init?(before: AppBudgetState, after: AppBudgetState) {
        guard before.schemaVersion == after.schemaVersion,
              before.currencyCode == after.currencyCode,
              before.essentials.id == after.essentials.id,
              before.wants.id == after.wants.id,
              Self.sameIDs(before.essentials.cards, after.essentials.cards),
              Self.sameIDs(before.wants.cards, after.wants.cards) else {
            return nil
        }

        let afterFinanceIDs = after.finance.accounts.map(\.id)
        let afterFinanceIDSet = Set(afterFinanceIDs)
        removedFinanceAccounts = before.finance.accounts.enumerated().compactMap {
            afterFinanceIDSet.contains($0.element.id)
                ? nil
                : RemovedFinanceAccountDelta(index: $0.offset, account: $0.element)
        }
        let removedFinanceIDs = Set(removedFinanceAccounts.map { $0.account.id })
        guard afterFinanceIDs == before.finance.accounts
            .map(\.id)
            .filter({ !removedFinanceIDs.contains($0) }) else {
            return nil
        }
        financeAccountIDsAfterRemoval = removedFinanceAccounts.isEmpty
            ? nil
            : afterFinanceIDs

        periodBefore = before.period
        periodAfter = after.period
        periodOpeningAmount = Self.change(
            before.periodOpeningAmount,
            after.periodOpeningAmount
        )
        periodIncomeAmount = Self.change(before.periodIncomeAmount, after.periodIncomeAmount)
        essentialsAvailableAmount = Self.change(
            before.essentials.availableAmount,
            after.essentials.availableAmount
        )
        essentialsPeriodCoverageAmount = Self.change(before.essentials.periodCoverageAmount, after.essentials.periodCoverageAmount)
        essentialsPeriodOpeningAmount = Self.change(
            before.essentials.periodOpeningAmount,
            after.essentials.periodOpeningAmount
        )
        essentialsPeriodIncomeAmount = Self.change(
            before.essentials.periodIncomeAmount,
            after.essentials.periodIncomeAmount
        )
        wantsAvailableAmount = Self.change(
            before.wants.availableAmount,
            after.wants.availableAmount
        )
        wantsPeriodCoverageAmount = Self.change(before.wants.periodCoverageAmount, after.wants.periodCoverageAmount)
        wantsPeriodOpeningAmount = Self.change(
            before.wants.periodOpeningAmount,
            after.wants.periodOpeningAmount
        )
        wantsPeriodIncomeAmount = Self.change(
            before.wants.periodIncomeAmount,
            after.wants.periodIncomeAmount
        )
        financeUnallocatedAmount = Self.change(
            before.finance.unallocatedAmount,
            after.finance.unallocatedAmount
        )
        monthlySnapshots = before.monthlySnapshots == after.monthlySnapshots
            ? nil
            : BudgetMonthlySnapshotsDelta(
                before: before.monthlySnapshots,
                after: after.monthlySnapshots
            )
        cardSpentAmounts = Self.changes(
            before.essentials.cards + before.wants.cards,
            after.essentials.cards + after.wants.cards,
            amount: \.periodSpentAmount
        )
        financeBalanceAmounts = Self.changesByID(
            before.finance.accounts,
            after.finance.accounts,
            amount: \.balanceAmount
        )

        guard isValid, !isEmpty else { return nil }
    }

    private enum CodingKeys: String, CodingKey {
        case periodBefore
        case periodAfter
        case periodOpeningAmount
        case periodIncomeAmount
        case essentialsAvailableAmount
        case essentialsPeriodCoverageAmount
        case essentialsPeriodOpeningAmount
        case essentialsPeriodIncomeAmount
        case wantsAvailableAmount
        case wantsPeriodCoverageAmount
        case wantsPeriodOpeningAmount
        case wantsPeriodIncomeAmount
        case financeUnallocatedAmount
        case monthlySnapshots
        case cardSpentAmounts
        case financeBalanceAmounts
        case removedFinanceAccounts
        case financeAccountIDsAfterRemoval
    }

    init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        periodBefore = try container.decode(BudgetPeriod.self, forKey: .periodBefore)
        periodAfter = try container.decode(BudgetPeriod.self, forKey: .periodAfter)
        periodOpeningAmount = try container.decodeIfPresent(BudgetAmountDelta.self, forKey: .periodOpeningAmount)
        periodIncomeAmount = try container.decodeIfPresent(BudgetAmountDelta.self, forKey: .periodIncomeAmount)
        essentialsAvailableAmount = try container.decodeIfPresent(BudgetAmountDelta.self, forKey: .essentialsAvailableAmount)
        essentialsPeriodCoverageAmount = try container.decodeIfPresent(BudgetAmountDelta.self, forKey: .essentialsPeriodCoverageAmount)
        essentialsPeriodOpeningAmount = try container.decodeIfPresent(BudgetAmountDelta.self, forKey: .essentialsPeriodOpeningAmount)
        essentialsPeriodIncomeAmount = try container.decodeIfPresent(BudgetAmountDelta.self, forKey: .essentialsPeriodIncomeAmount)
        wantsAvailableAmount = try container.decodeIfPresent(BudgetAmountDelta.self, forKey: .wantsAvailableAmount)
        wantsPeriodCoverageAmount = try container.decodeIfPresent(BudgetAmountDelta.self, forKey: .wantsPeriodCoverageAmount)
        wantsPeriodOpeningAmount = try container.decodeIfPresent(BudgetAmountDelta.self, forKey: .wantsPeriodOpeningAmount)
        wantsPeriodIncomeAmount = try container.decodeIfPresent(BudgetAmountDelta.self, forKey: .wantsPeriodIncomeAmount)
        financeUnallocatedAmount = try container.decodeIfPresent(BudgetAmountDelta.self, forKey: .financeUnallocatedAmount)
        monthlySnapshots = try container.decodeIfPresent(BudgetMonthlySnapshotsDelta.self, forKey: .monthlySnapshots)
        cardSpentAmounts = try container.decode([IdentifiedBudgetAmountDelta].self, forKey: .cardSpentAmounts)
        financeBalanceAmounts = try container.decode([IdentifiedBudgetAmountDelta].self, forKey: .financeBalanceAmounts)
        removedFinanceAccounts = try container.decodeIfPresent(
            [RemovedFinanceAccountDelta].self,
            forKey: .removedFinanceAccounts
        ) ?? []
        financeAccountIDsAfterRemoval = try container.decodeIfPresent(
            [UUID].self,
            forKey: .financeAccountIDsAfterRemoval
        )
    }

    var isEmpty: Bool {
        periodBefore == periodAfter
            && periodOpeningAmount == nil
            && periodIncomeAmount == nil
            && essentialsAvailableAmount == nil
            && essentialsPeriodCoverageAmount == nil
            && essentialsPeriodOpeningAmount == nil
            && essentialsPeriodIncomeAmount == nil
            && wantsAvailableAmount == nil
            && wantsPeriodCoverageAmount == nil
            && wantsPeriodOpeningAmount == nil
            && wantsPeriodIncomeAmount == nil
            && financeUnallocatedAmount == nil
            && monthlySnapshots == nil
            && cardSpentAmounts.isEmpty
            && financeBalanceAmounts.isEmpty
            && removedFinanceAccounts.isEmpty
    }

    var isValid: Bool {
        periodBefore.year >= 1
            && periodAfter.year >= 1
            && (1...12).contains(periodBefore.month)
            && (1...12).contains(periodAfter.month)
            && Self.validSigned(periodOpeningAmount)
            && Self.valid(periodIncomeAmount)
            && Self.validSigned(essentialsAvailableAmount)
            && Self.valid(essentialsPeriodCoverageAmount)
            && Self.validSigned(essentialsPeriodOpeningAmount)
            && Self.valid(essentialsPeriodIncomeAmount)
            && Self.validSigned(wantsAvailableAmount)
            && Self.valid(wantsPeriodCoverageAmount)
            && Self.validSigned(wantsPeriodOpeningAmount)
            && Self.valid(wantsPeriodIncomeAmount)
            && Self.valid(financeUnallocatedAmount)
            && (monthlySnapshots?.isValid ?? true)
            && cardSpentAmounts.allSatisfy(\.isValid)
            && financeBalanceAmounts.allSatisfy(\.isValid)
            && removedFinanceAccounts.allSatisfy(\.isValid)
            && Set(cardSpentAmounts.map(\.id)).count == cardSpentAmounts.count
            && Set(financeBalanceAmounts.map(\.id)).count == financeBalanceAmounts.count
            && Set(removedFinanceAccounts.map { $0.account.id }).count
                == removedFinanceAccounts.count
            && Set(removedFinanceAccounts.map(\.index)).count
                == removedFinanceAccounts.count
            && (removedFinanceAccounts.isEmpty
                ? financeAccountIDsAfterRemoval == nil
                : financeAccountIDsAfterRemoval != nil)
    }

    func undo(in state: inout AppBudgetState) throws {
        guard state.period == periodAfter else {
            throw AppBudgetHistoryError.stateChanged
        }

        var updated = state
        try Self.restore(periodOpeningAmount, value: &updated.periodOpeningAmount)
        try Self.restore(periodIncomeAmount, value: &updated.periodIncomeAmount)
        try Self.restore(
            essentialsAvailableAmount,
            value: &updated.essentials.availableAmount
        )
        try Self.restore(essentialsPeriodCoverageAmount, value: &updated.essentials.periodCoverageAmount)
        try Self.restore(
            essentialsPeriodOpeningAmount,
            value: &updated.essentials.periodOpeningAmount
        )
        try Self.restore(
            essentialsPeriodIncomeAmount,
            value: &updated.essentials.periodIncomeAmount
        )
        try Self.restore(wantsAvailableAmount, value: &updated.wants.availableAmount)
        try Self.restore(wantsPeriodCoverageAmount, value: &updated.wants.periodCoverageAmount)
        try Self.restore(
            wantsPeriodOpeningAmount,
            value: &updated.wants.periodOpeningAmount
        )
        try Self.restore(
            wantsPeriodIncomeAmount,
            value: &updated.wants.periodIncomeAmount
        )
        try Self.restore(
            financeUnallocatedAmount,
            value: &updated.finance.unallocatedAmount
        )
        if let monthlySnapshots {
            guard updated.monthlySnapshots == monthlySnapshots.after else {
                throw AppBudgetHistoryError.stateChanged
            }
            updated.monthlySnapshots = monthlySnapshots.before
        }

        for change in cardSpentAmounts {
            if let index = updated.essentials.cards.firstIndex(where: { $0.id == change.id }) {
                try Self.restore(change, value: &updated.essentials.cards[index].periodSpentAmount)
            } else if let index = updated.wants.cards.firstIndex(where: { $0.id == change.id }) {
                try Self.restore(change, value: &updated.wants.cards[index].periodSpentAmount)
            } else {
                throw AppBudgetHistoryError.stateChanged
            }
        }
        for change in financeBalanceAmounts {
            guard let index = updated.finance.accounts.firstIndex(where: { $0.id == change.id }) else {
                throw AppBudgetHistoryError.stateChanged
            }
            try Self.restore(change, value: &updated.finance.accounts[index].balanceAmount)
        }
        if let financeAccountIDsAfterRemoval {
            let currentIDs = updated.finance.accounts.map(\.id)
            let originalIDs = Set(financeAccountIDsAfterRemoval)
            let removedIDs = Set(removedFinanceAccounts.map { $0.account.id })
            // Creating a new goal is not a monetary operation. Keep new accounts
            // and their settings, while requiring all original survivors in order.
            // Never restore an account twice or overwrite a conflicting identity.
            guard Set(currentIDs).count == currentIDs.count,
                  removedIDs.isDisjoint(with: currentIDs),
                  currentIDs.filter({ originalIDs.contains($0) }) == financeAccountIDsAfterRemoval else {
                throw AppBudgetHistoryError.stateChanged
            }
            for removal in removedFinanceAccounts.sorted(by: { $0.index < $1.index }) {
                guard removal.index <= updated.finance.accounts.count else {
                    throw AppBudgetHistoryError.stateChanged
                }
                updated.finance.accounts.insert(removal.account, at: removal.index)
            }
        }

        updated.period = periodBefore
        state = updated
    }

    private static func change(_ before: Double, _ after: Double) -> BudgetAmountDelta? {
        guard before != after else { return nil }
        return BudgetAmountDelta(beforeAmount: before, afterAmount: after)
    }

    private static func sameIDs<T: Identifiable>(_ before: [T], _ after: [T]) -> Bool where T.ID == UUID {
        before.map(\.id) == after.map(\.id)
    }

    private static func changes<T: Identifiable>(
        _ before: [T],
        _ after: [T],
        amount: KeyPath<T, Double>
    ) -> [IdentifiedBudgetAmountDelta] where T.ID == UUID {
        zip(before, after).compactMap { old, new in
            let oldAmount = old[keyPath: amount]
            let newAmount = new[keyPath: amount]
            guard oldAmount != newAmount else { return nil }
            return IdentifiedBudgetAmountDelta(
                id: old.id,
                beforeAmount: oldAmount,
                afterAmount: newAmount
            )
        }
    }

    private static func changesByID<T: Identifiable>(
        _ before: [T],
        _ after: [T],
        amount: KeyPath<T, Double>
    ) -> [IdentifiedBudgetAmountDelta] where T.ID == UUID {
        let afterByID = Dictionary(uniqueKeysWithValues: after.map { ($0.id, $0) })
        return before.compactMap { old in
            guard let new = afterByID[old.id] else { return nil }
            let oldAmount = old[keyPath: amount]
            let newAmount = new[keyPath: amount]
            guard oldAmount != newAmount else { return nil }
            return IdentifiedBudgetAmountDelta(
                id: old.id,
                beforeAmount: oldAmount,
                afterAmount: newAmount
            )
        }
    }

    private static func valid(_ change: BudgetAmountDelta?) -> Bool {
        change?.isValid ?? true
    }

    private static func validSigned(_ change: BudgetAmountDelta?) -> Bool {
        change?.isSignedValid ?? true
    }

    private static func restore(_ change: BudgetAmountDelta?, value: inout Double) throws {
        guard let change else { return }
        guard value == change.afterAmount else {
            throw AppBudgetHistoryError.stateChanged
        }
        value = change.beforeAmount
    }

    private static func restore(_ change: IdentifiedBudgetAmountDelta, value: inout Double) throws {
        guard value == change.afterAmount else {
            throw AppBudgetHistoryError.stateChanged
        }
        value = change.beforeAmount
    }
}

struct AppBudgetHistoryEntry: Identifiable, Codable, Hashable {
    let id: UUID
    let createdAt: Date
    let operation: AppBudgetHistoryOperation
    let undoDelta: AppBudgetOperationDelta

    init(
        id: UUID = UUID(),
        createdAt: Date,
        operation: AppBudgetHistoryOperation,
        undoDelta: AppBudgetOperationDelta
    ) {
        self.id = id
        self.createdAt = createdAt
        self.operation = operation
        self.undoDelta = undoDelta
    }

    var isValid: Bool {
        createdAt.timeIntervalSinceReferenceDate.isFinite
            && operation.isValid
            && undoDelta.isValid
            && !undoDelta.isEmpty
    }
}
