import Foundation

struct CardHistoryRow: Identifiable, Equatable {
    let id: UUID
    let createdAt: Date
    let title: String
    let amount: Double
    let currencyCode: String
}

/// Единая история карточки. Для расходных карточек берёт изменение потраченной
/// суммы, для финансовых — изменение собственного баланса карты.
struct CardHistoryService {
    func rows(from entries: [AppBudgetHistoryEntry], cardID: UUID,
              now: Date = Date(), calendar: Calendar = .current,
              language: AppLanguage = .current) -> [CardHistoryRow] {
        guard let month = calendar.dateInterval(of: .month, for: now) else { return [] }
        return entries.compactMap { entry in
            guard entry.createdAt >= month.start, entry.createdAt < month.end else {
                return nil
            }
            if entry.operation.kind == .expense,
               entry.operation.cardID == cardID {
                return row(
                    entry: entry,
                    amount: -entry.operation.amount,
                    title: AppLocalization.text("Expense", language: language)
                )
            }
            guard let delta = entry.undoDelta.financeBalanceAmounts.first(where: { $0.id == cardID }) else {
                return nil
            }
            let amount = delta.afterAmount - delta.beforeAmount
            return row(
                entry: entry,
                amount: amount,
                title: title(for: entry.operation.kind, amount: amount, language: language)
            )
        }.sorted { $0.createdAt > $1.createdAt }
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
        case .financeExpense, .expense:
            return AppLocalization.text("Expense", language: language)
        case .income:
            return AppLocalization.text("Automatic deposit", language: language)
        }
    }
}
