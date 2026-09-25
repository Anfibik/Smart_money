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
              now: Date = Date(), calendar: Calendar = .current) -> [CardHistoryRow] {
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
                    title: "Расход"
                )
            }
            guard let delta = entry.undoDelta.financeBalanceAmounts.first(where: { $0.id == cardID }) else {
                return nil
            }
            let amount = delta.afterAmount - delta.beforeAmount
            return row(
                entry: entry,
                amount: amount,
                title: title(for: entry.operation.kind, amount: amount)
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

    private func title(for kind: AppBudgetHistoryKind, amount: Double) -> String {
        switch kind {
        case .emergencyFundDeposit, .currencyDeposit:
            return "Ручное пополнение"
        case .emergencyFundWithdrawal:
            return "Извлечение в Основные"
        case .currencyWithdrawal:
            return "Извлечение"
        case .currencySale:
            return "Продажа валюты"
        case .goalDeposit, .savingsDeposit:
            return "Ручное пополнение"
        case .goalWithdrawal:
            return amount < 0 ? "Извлечение" : "Пополнение из цели"
        case .goalCompletion:
            return "Цель выполнена"
        case .savingsWithdrawal:
            return amount < 0 ? "Извлечение" : "Пополнение из накоплений"
        case .savingsWithdrawalToFinance:
            return amount < 0 ? "Извлечение → Финансы" : "Пополнение из Накоплений"
        case .savingsWithdrawalToExpenses:
            return "Извлечение → Основные и Желаемые"
        case .savingsWithdrawalExternal:
            return "Извлечение → Внешнее"
        case .redistribution:
            return amount < 0 ? "Перевод из карточки" : "Перевод в карточку"
        case .financeExpense, .expense:
            return "Расход"
        case .income:
            return "Автоматическое пополнение"
        }
    }
}
