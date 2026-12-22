import Foundation

struct CardHistoryRow: Identifiable, Equatable {
    let id: UUID
    let createdAt: Date
    let title: String
    let amount: Double
    let currencyCode: String
    var categoryName: String? = nil
    var transfers: [CardHistoryTransfer] = []

    var displayedAmount: Double {
        transfers.isEmpty ? amount : min(0, CoreBudgetValue.signedAmount(amount + transferredAmount))
    }

    var previousOverrunCoverage: Double {
        transfers.isEmpty ? 0 : CoreBudgetValue.amount(max(0, transferredAmount + amount))
    }

    private var transferredAmount: Double { transfers.reduce(0) { $0 + $1.amount } }
}

struct CardHistoryTransfer: Identifiable, Equatable {
    let id: String
    let sourceName: String
    let amount: Double
}

/// Единая история карточки. Для расходных карточек берёт изменение потраченной
/// суммы, для финансовых — изменение собственного баланса карты.
struct CardHistoryService {
    func rows(from entries: [AppBudgetHistoryEntry], cardID: UUID,
              now: Date = Date(), calendar: Calendar = .current,
              language: AppLanguage = .current,
              financeAccounts: [FinanceAccountState] = [], state: AppBudgetState? = nil) -> [CardHistoryRow] {
        guard let month = calendar.dateInterval(of: .month, for: now) else { return [] }
        return cardRows(entries.filter { $0.createdAt >= month.start && $0.createdAt < month.end },
                        cardID: cardID, language: language, financeAccounts: financeAccounts) {
            $0.expenseTitle(in: state, language: language)
        }
    }

    func archivedRows(from entries: [AppBudgetHistoryEntry], cardID: UUID, snapshot: BudgetMonthlySnapshot,
                      language: AppLanguage = .current) -> [CardHistoryRow] {
        guard let details = snapshot.details else { return [] }
        // Keep transactions in their booked period even after a time-zone change.
        return cardRows(entries.filter { $0.undoDelta.periodAfter == snapshot.period },
                        cardID: cardID, language: language, financeAccounts: details.finance.accounts) { operation in
            let cards = operation.category == .essentials ? details.essentials.cards : details.wants.cards
            return operation.expenseTitle(cards: cards, language: language)
        }
    }

    private func cardRows(_ entries: [AppBudgetHistoryEntry], cardID: UUID, language: AppLanguage,
                          financeAccounts: [FinanceAccountState],
                          expenseTitle: (AppBudgetHistoryOperation) -> String) -> [CardHistoryRow] {
        // Completed goals may no longer be in the current account list.
        var accounts = Dictionary(financeAccounts.map { ($0.id, $0) }, uniquingKeysWith: { first, _ in first })
        for entry in entries {
            for removed in entry.undoDelta.removedFinanceAccounts where accounts[removed.account.id] == nil {
                accounts[removed.account.id] = removed.account
            }
        }
        return entries.compactMap { entry in
            if entry.operation.kind == .expense,
               entry.operation.cardID == cardID {
                var result = row(
                    entry: entry,
                    amount: -entry.operation.amount,
                    title: AppLocalization.text("Expense", language: language)
                )
                result.transfers = transfers(for: entry, accounts: accounts, language: language)
                if entry.operation.savingsSourceID == nil, let category = entry.operation.category {
                    result.categoryName = categoryName(category, language: language)
                }
                return result
            }
            guard let delta = entry.undoDelta.financeBalanceAmounts.first(where: { $0.id == cardID }) else {
                return nil
            }
            let amount = delta.afterAmount - delta.beforeAmount
            return row(
                entry: entry,
                amount: amount,
                title: entry.operation.savingsSourceID == cardID
                    ? AppLocalization.format("Expense → %@", expenseTitle(entry.operation), language: language)
                    : title(for: entry.operation.kind, amount: amount, language: language)
            )
        }.sorted { $0.createdAt > $1.createdAt }
    }

    private func transfers(for entry: AppBudgetHistoryEntry, accounts: [UUID: FinanceAccountState],
                           language: AppLanguage) -> [CardHistoryTransfer] {
        guard let recipient = entry.operation.category else { return [] }
        if let id = entry.operation.savingsSourceID {
            return [CardHistoryTransfer(id: id.uuidString,
                sourceName: SystemSubcategoryKey.savings.localizedName(language: language),
                amount: entry.operation.amount)]
        }
        let donor: SharedExpenseCategoryKind = recipient == .essentials ? .wants : .essentials
        let donorChange = donor == .essentials
            ? entry.undoDelta.essentialsAvailableAmount : entry.undoDelta.wantsAvailableAmount
        var categoryTransfers: [CardHistoryTransfer] = []
        if let donorChange, donorChange.beforeAmount > donorChange.afterAmount {
            categoryTransfers.append(CardHistoryTransfer(id: donor.rawValue,
                sourceName: categoryName(donor, language: language),
                amount: CoreBudgetValue.amount(donorChange.beforeAmount - donorChange.afterAmount)))
        }
        let financeTransfers = entry.undoDelta.financeBalanceAmounts.compactMap { change -> CardHistoryTransfer? in
            guard change.beforeAmount > change.afterAmount else { return nil }
            return CardHistoryTransfer(id: change.id.uuidString,
                sourceName: accounts[change.id]?.localizedName(language: language)
                    ?? AppLocalization.text("Financial card", language: language),
                amount: CoreBudgetValue.amount(change.beforeAmount - change.afterAmount))
        }
        // Keep the funding priority, not the screen's account order.
        let savingsIDs = Set(accounts.values.filter { $0.kind == .savings }.map { $0.id.uuidString })
        let emergencyIDs = Set(accounts.values.filter { $0.kind == .emergencyFund }.map { $0.id.uuidString })
        return financeTransfers.filter { savingsIDs.contains($0.id) }
            + categoryTransfers
            + financeTransfers.filter { !savingsIDs.contains($0.id) && !emergencyIDs.contains($0.id) }
            + financeTransfers.filter { emergencyIDs.contains($0.id) }
    }

    private func categoryName(_ category: SharedExpenseCategoryKind, language: AppLanguage) -> String {
        (category == .essentials ? ExpenseCategoryType.essentials : .wants).localizedName(language: language)
    }

    private func row(
        entry: AppBudgetHistoryEntry,
        amount: Double,
        title: String
    ) -> CardHistoryRow {
        CardHistoryRow(
            id: entry.id,
            createdAt: entry.createdAt,
            title: title,
            amount: (amount * 100).rounded() / 100,
            currencyCode: entry.operation.currencyCode
        )
    }

    private func title(for kind: AppBudgetHistoryKind, amount: Double, language: AppLanguage) -> String {
        switch kind {
        case .emergencyFundDeposit, .currencyDeposit:
            return AppLocalization.text("Manual deposit", language: language)
        case .emergencyFundWithdrawal:
            return AppLocalization.text("Withdrawal to Needs", language: language)
        case .currencyWithdrawal:
            return AppLocalization.text("Withdrawal", language: language)
        case .currencySale:
            return AppLocalization.text("Currency sale", language: language)
        case .goalDeposit, .savingsDeposit:
            return AppLocalization.text("Manual deposit", language: language)
        case .goalWithdrawal:
            return amount < 0 ? AppLocalization.text("Withdrawal", language: language) : AppLocalization.text("Deposit from goal", language: language)
        case .goalCompletion:
            return AppLocalization.text("Goal completed", language: language)
        case .savingsWithdrawal:
            return amount < 0 ? AppLocalization.text("Withdrawal", language: language) : AppLocalization.text("Deposit from savings", language: language)
        case .savingsWithdrawalToFinance:
            return amount < 0 ? AppLocalization.text("Withdrawal → Finances", language: language) : AppLocalization.text("Deposit from Savings", language: language)
        case .savingsWithdrawalToExpenses:
            return AppLocalization.text("Withdrawal → Needs and Wants", language: language)
        case .savingsWithdrawalExternal:
            return AppLocalization.text("Withdrawal → External", language: language)
        case .redistribution:
            return amount < 0 ? AppLocalization.text("Transfer from card", language: language) : AppLocalization.text("Transfer to card", language: language)
        case .expense:
            return AppLocalization.text("Internal transfer", language: language)
        case .financeExpense:
            return AppLocalization.text("Expense", language: language)
        case .income:
            return AppLocalization.text("Automatic deposit", language: language)
        }
    }
}
