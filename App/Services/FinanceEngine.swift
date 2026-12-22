import Foundation

enum FinanceEngineError: Error, Equatable {
    case invalidState
    case invalidAmount
    case invalidExchangeRate
    case accountNotFound
    case incompatibleAccount
    case insufficientFunds
    case targetExceeded
    case invalidCoverage
}

enum GoalWithdrawalDestination: Equatable {
    case expenseCategories
    case savings
}

enum SavingsWithdrawalDestination: Equatable {
    case expenseCategories
    case financeAccounts
    case expense(category: SharedExpenseCategoryKind, cardID: UUID)
}

struct FinanceAllocationResult: Equatable {
    let accountAmounts: [UUID: Double]
    let essentialsAmount: Double
    let wantsAmount: Double
}

enum FinanceOperation {
    case depositEmergencyFund(accountID: UUID, amount: Double)
    case withdrawEmergencyFund(accountID: UUID, amount: Double)
    case redistribute(accountID: UUID, amount: Double)
    case depositCurrency(accountID: UUID, amount: Double)
    case withdrawCurrency(accountID: UUID, amount: Double)
    case sellCurrency(accountID: UUID, amount: Double, exchangeRate: Double)
    case depositGoal(accountID: UUID, amount: Double)
    case withdrawGoal(accountID: UUID, amount: Double, destination: GoalWithdrawalDestination)
    case depositSavings(accountID: UUID, amount: Double)
    case withdrawSavings(accountID: UUID, amount: Double, destination: SavingsWithdrawalDestination)
}

struct FinanceOperationResult: Equatable {
    let accountID: UUID
    /// Изменения остатков со знаком; отрицательное значение — списание.
    let accountAmount: Double
    let currencyCode: String
    let exchangeRate: Double?
    let distributedAmount: Double
}

/// Денежные правила финансовых счетов без зависимости от Subcategory,
/// старого allocation engine, UI, файлов и истории. Изменения атомарны.
struct FinanceEngine {
    /// Завершает цель и удаляет её финансовый счёт. Накопленная сумма
    /// считается использованной на цель и поэтому не перераспределяется.
    @discardableResult
    func completeGoal(
        accountID: UUID,
        in state: inout AppBudgetState
    ) throws -> FinanceAccountState {
        try validate(state)
        var updated = state
        let index = try typedAccountIndex(accountID, kind: .goal, in: updated)
        let completedGoal = updated.finance.accounts.remove(at: index)
        try validate(updated)
        state = updated
        return completedGoal
    }

    /// Распределяет только уже зачисленную финансовую долю дохода.
    /// Остаток распределяется полностью; отложить его можно только в предпросмотре онбординга.
    @discardableResult
    func distributeAvailableIncome(in state: inout AppBudgetState, finalizesRemainder: Bool = true) throws -> FinanceAllocationResult {
        try validate(state)
        var updated = state
        var available = try cents(updated.finance.unallocatedAmount)
        let original = updated.finance.accounts
        var balances = try original.map { try cents($0.balanceAmount) }
        let eligible = original.indices.filter { original[$0].participatesInIncomeDistribution }

        // Подушка всегда первая, независимо от приоритета остальных счетов.
        for index in eligible where original[index].kind == .emergencyFund {
            let target = try cap(original[index])
            let amount = min(available, max(0, target - balances[index]))
            balances[index] += amount
            available -= amount
        }
        // После подушки все незавершённые цели равноправны независимо
        // от порядка создания и прежних процентных весов.
        try allocateEqually(
            &available,
            indices: eligible.filter { original[$0].kind == .goal },
            accounts: original,
            balances: &balances
        )

        // Накопления — единственный безлимитный получатель остатка внутри
        // финансов. В категории не остаётся скрытого свободного капитала.
        if let index = original.indices.first(where: { original[$0].kind == .savings }),
           available > 0 {
            balances[index] = try adding(available, to: balances[index])
            available = 0
        }

        var accountAmounts: [UUID: Double] = [:]
        for index in original.indices {
            updated.finance.accounts[index].balanceAmount = money(balances[index])
            let delta = balances[index] - (try cents(original[index].balanceAmount))
            if delta > 0 { accountAmounts[original[index].id] = money(delta) }
        }
        updated.finance.unallocatedAmount = money(available)
        let beforeEssentials = updated.essentials.availableAmount
        let beforeWants = updated.wants.availableAmount
        if finalizesRemainder {
            try distributeRemainder(in: &updated)
        }
        for account in updated.finance.accounts {
            let previous = original.first { $0.id == account.id }?.balanceAmount ?? 0
            if account.balanceAmount > previous {
                accountAmounts[account.id] = money(try cents(account.balanceAmount) - cents(previous))
            }
        }
        try validate(updated)
        state = updated
        return FinanceAllocationResult(accountAmounts: accountAmounts,
            essentialsAmount: updated.essentials.availableAmount - beforeEssentials,
            wantsAmount: updated.wants.availableAmount - beforeWants)
    }

    @discardableResult
    func perform(_ operation: FinanceOperation, in state: inout AppBudgetState) throws -> FinanceOperationResult {
        try validate(state)
        var updated = state
        let result: FinanceOperationResult
        switch operation {
        case let .depositEmergencyFund(id, amount):
            let index = try accountIndex(id, foreign: false, in: updated)
            guard updated.finance.accounts[index].kind == .emergencyFund else {
                throw FinanceEngineError.incompatibleAccount
            }
            let value = try positiveCents(amount)
            updated.finance.accounts[index].balanceAmount = money(try adding(value, to: cents(updated.finance.accounts[index].balanceAmount)))
            try recordExternalIncome(value, in: &updated)
            result = movement(index: index, delta: value, distributed: 0, in: updated)
        case let .withdrawEmergencyFund(id, amount):
            let index = try accountIndex(id, foreign: false, in: updated)
            guard updated.finance.accounts[index].kind == .emergencyFund else {
                throw FinanceEngineError.incompatibleAccount
            }
            let value = try positiveCents(amount)
            try debitAccount(value, index: index, in: &updated)
            updated.essentials.availableAmount = try creditCategoryBalance(
                value,
                currentAmount: updated.essentials.availableAmount
            )
            result = movement(index: index, delta: -value, distributed: value, in: updated)
        case let .redistribute(id, amount):
            let index = try accountIndex(id, foreign: false, in: updated)
            let value = try positiveCents(amount)
            try debitAccount(value, index: index, in: &updated)
            updated.finance.unallocatedAmount = money(value)
            try distributeRemainder(in: &updated, excludingAccountID: id)
            result = movement(index: index, delta: -value, distributed: value, in: updated)
        case let .depositCurrency(id, amount):
            let index = try accountIndex(id, foreign: true, in: updated)
            guard let rate = updated.finance.accounts[index].exchangeRate,
                  ForeignHolding.validRate(rate) else { throw FinanceEngineError.invalidExchangeRate }
            let value = try positiveCents(amount)
            updated.finance.accounts[index].balanceAmount = money(try adding(value, to: cents(updated.finance.accounts[index].balanceAmount)))
            result = movement(index: index, delta: value, distributed: 0, in: updated)
        case let .withdrawCurrency(id, amount):
            let index = try accountIndex(id, foreign: true, in: updated)
            let value = try positiveCents(amount)
            try debitAccount(value, index: index, in: &updated)
            result = movement(index: index, delta: -value, distributed: 0, in: updated)
        case let .sellCurrency(id, amount, rate):
            try validateRate(rate)
            let index = try accountIndex(id, foreign: true, in: updated)
            let foreign = try positiveCents(amount)
            let base = try positiveCents(money(foreign) * rate)
            try debitAccount(foreign, index: index, in: &updated)
            updated.finance.unallocatedAmount = money(try adding(base, to: cents(updated.finance.unallocatedAmount)))
            try distributeRemainder(in: &updated)
            result = movement(index: index, delta: -foreign, distributed: base, rate: rate, in: updated)
        case let .depositGoal(id, amount):
            let index = try typedAccountIndex(id, kind: .goal, in: updated)
            let value = try positiveCents(amount)
            let current = try cents(updated.finance.accounts[index].balanceAmount)
            let target = try cap(updated.finance.accounts[index])
            guard value <= target - current else { throw FinanceEngineError.targetExceeded }
            updated.finance.accounts[index].balanceAmount = money(try adding(value, to: current))
            try recordExternalIncome(value, in: &updated)
            result = movement(index: index, delta: value, distributed: 0, in: updated)
        case let .withdrawGoal(id, amount, destination):
            let index = try typedAccountIndex(id, kind: .goal, in: updated)
            let value = try positiveCents(amount)
            try debitAccount(value, index: index, in: &updated)
            switch destination {
            case .expenseCategories:
                try distributeToExpenseCategories(value, in: &updated)
            case .savings:
                guard let savingsIndex = updated.finance.accounts.firstIndex(where: { $0.kind == .savings }) else {
                    throw FinanceEngineError.accountNotFound
                }
                updated.finance.accounts[savingsIndex].balanceAmount = money(
                    try adding(value, to: cents(updated.finance.accounts[savingsIndex].balanceAmount))
                )
            }
            result = movement(index: index, delta: -value, distributed: value, in: updated)
        case let .depositSavings(id, amount):
            let index = try typedAccountIndex(id, kind: .savings, in: updated)
            let value = try positiveCents(amount)
            updated.finance.accounts[index].balanceAmount = money(
                try adding(value, to: cents(updated.finance.accounts[index].balanceAmount))
            )
            try recordExternalIncome(value, in: &updated)
            result = movement(index: index, delta: value, distributed: 0, in: updated)
        case let .withdrawSavings(id, amount, destination):
            let index = try typedAccountIndex(id, kind: .savings, in: updated)
            let value = try positiveCents(amount)
            let distributed: Int64
            switch destination {
            case .expenseCategories:
                try debitAccount(value, index: index, in: &updated)
                try distributeToExpenseCategories(value, in: &updated)
                distributed = value
            case let .expense(kind, cardID):
                var category = kind == .essentials ? updated.essentials : updated.wants
                guard let card = category.cards.firstIndex(where: {
                    $0.id == cardID && $0.isVisible && !$0.isArchived
                }) else { throw FinanceEngineError.accountNotFound }
                try debitAccount(value, index: index, in: &updated)
                // The credit and expense cancel in available funds. Keep any previous overrun intact.
                category.cards[card].periodSpentAmount = money(
                    try adding(value, to: cents(category.cards[card].periodSpentAmount))
                )
                if kind == .essentials {
                    updated.essentials = category
                } else {
                    updated.wants = category
                }
                distributed = 0
            case .financeAccounts:
                guard try cents(updated.finance.unallocatedAmount) == 0 else {
                    throw FinanceEngineError.invalidState
                }
                let balanceBefore = try cents(updated.finance.accounts[index].balanceAmount)
                try debitAccount(value, index: index, in: &updated)
                updated.finance.unallocatedAmount = money(value)
                try distributeAvailableIncome(in: &updated, finalizesRemainder: false)
                let balanceAfter = try cents(updated.finance.accounts[index].balanceAmount)
                distributed = max(0, balanceBefore - balanceAfter)
            }
            result = movement(
                index: index,
                delta: destination == .financeAccounts ? -distributed : -value,
                distributed: distributed,
                in: updated
            )
        }
        try validate(updated)
        state = updated
        return result
    }

    /// Не создаёт отдельного счёта: вся сумма закрывается в рамках одной операции.
    @discardableResult
    func distributeRemainder(in state: inout AppBudgetState,
                             excludingAccountID: UUID? = nil) throws -> Double {
        try validate(state)
        var updated = state
        var remaining = try cents(updated.finance.unallocatedAmount)
        let originalAmount = remaining
        for index in updated.finance.accounts.indices {
            let account = updated.finance.accounts[index]
            guard account.kind == .emergencyFund, account.id != excludingAccountID,
                  account.participatesInIncomeDistribution else { continue }
            let value = min(remaining, max(0, try cap(account) - cents(account.balanceAmount)))
            updated.finance.accounts[index].balanceAmount = money(try adding(value, to: cents(account.balanceAmount)))
            remaining -= value
        }
        var balances = try updated.finance.accounts.map { try cents($0.balanceAmount) }
        try allocateEqually(
            &remaining,
            indices: updated.finance.accounts.indices.filter {
                updated.finance.accounts[$0].kind == .goal
                    && updated.finance.accounts[$0].id != excludingAccountID
                    && updated.finance.accounts[$0].participatesInIncomeDistribution
            },
            accounts: updated.finance.accounts,
            balances: &balances
        )
        for index in updated.finance.accounts.indices {
            updated.finance.accounts[index].balanceAmount = money(balances[index])
        }
        if let savingsIndex = updated.finance.accounts.firstIndex(where: {
            $0.kind == .savings && $0.id != excludingAccountID
        }), remaining > 0 {
            updated.finance.accounts[savingsIndex].balanceAmount = money(
                try adding(remaining, to: cents(updated.finance.accounts[savingsIndex].balanceAmount))
            )
            remaining = 0
        }
        if remaining > 0 {
            let essentials = updated.essentials.allocationPercentage
            let wants = updated.wants.allocationPercentage
            guard essentials + wants > 0 else { throw FinanceEngineError.invalidState }
            let essentialsCents = min(remaining, Int64((Double(remaining) * essentials / (essentials + wants)).rounded()))
            updated.essentials.availableAmount = try creditCategoryBalance(
                essentialsCents,
                currentAmount: updated.essentials.availableAmount
            )
            updated.wants.availableAmount = try creditCategoryBalance(
                remaining - essentialsCents,
                currentAmount: updated.wants.availableAmount
            )
        }
        updated.finance.unallocatedAmount = 0
        try validate(updated)
        state = updated
        return money(originalAmount)
    }

    private struct Candidate {
        let index: Int
        let weight: Double
        let capacity: Int64
    }

    private func allocateEqually(
        _ amount: inout Int64,
        indices: [Int],
        accounts: [FinanceAccountState],
        balances: inout [Int64]
    ) throws {
        while amount > 0 {
            let candidates = try indices.compactMap { index -> Candidate? in
                let capacity = max(0, try cap(accounts[index]) - balances[index])
                return capacity > 0 ? Candidate(index: index, weight: 1, capacity: capacity) : nil
            }
            guard !candidates.isEmpty else { return }
            let before = amount
            allocate(&amount, candidates: candidates, balances: &balances)
            if before == amount { return }
        }
    }

    private func allocate(_ amount: inout Int64, candidates: [Candidate], balances: inout [Int64]) {
        guard amount > 0, !candidates.isEmpty else { return }
        let totalWeight = candidates.reduce(0.0) { $0 + $1.weight }
        let raw = candidates.map { Double(amount) * ($0.weight / totalWeight) }
        var remainder = amount
        var shares = zip(candidates, raw).map { candidate, share in
            let value = min(candidate.capacity, Int64(floor(share)), remainder)
            remainder -= value
            return value
        }
        let order = candidates.indices.sorted {
            let left = raw[$0] - floor(raw[$0])
            let right = raw[$1] - floor(raw[$1])
            return left == right ? $0 < $1 : left > right
        }
        for index in order where remainder > 0 && shares[index] < candidates[index].capacity {
            shares[index] += 1
            remainder -= 1
        }
        for index in candidates.indices { balances[candidates[index].index] += shares[index] }
        amount = remainder
    }

    private func debitAccount(_ amount: Int64, index: Int, in state: inout AppBudgetState) throws {
        let balance = try cents(state.finance.accounts[index].balanceAmount)
        guard balance >= amount else { throw FinanceEngineError.insufficientFunds }
        state.finance.accounts[index].balanceAmount = money(balance - amount)
    }

    private func recordExternalIncome(
        _ amount: Int64,
        in state: inout AppBudgetState
    ) throws {
        state.periodIncomeAmount = money(
            try adding(amount, to: cents(state.periodIncomeAmount))
        )
    }

    private func accountIndex(_ id: UUID, foreign: Bool, in state: AppBudgetState) throws -> Int {
        guard let index = state.finance.accounts.firstIndex(where: { $0.id == id }) else {
            throw FinanceEngineError.accountNotFound
        }
        let account = state.finance.accounts[index]
        guard foreign ? account.kind.usesForeignCurrency : account.participatesInIncomeDistribution else {
            throw FinanceEngineError.incompatibleAccount
        }
        // Скрытие — только отображение, как и в действующем финансовом ядре.
        return index
    }

    private func typedAccountIndex(
        _ id: UUID,
        kind: FinanceAccountKind,
        in state: AppBudgetState
    ) throws -> Int {
        guard let index = state.finance.accounts.firstIndex(where: { $0.id == id }) else {
            throw FinanceEngineError.accountNotFound
        }
        guard state.finance.accounts[index].kind == kind else {
            throw FinanceEngineError.incompatibleAccount
        }
        return index
    }

    private func distributeToExpenseCategories(
        _ amount: Int64,
        in state: inout AppBudgetState
    ) throws {
        let essentials = state.essentials.allocationPercentage
        let wants = state.wants.allocationPercentage
        let total = essentials + wants
        guard total.isFinite, total > 0 else { throw FinanceEngineError.invalidState }
        let essentialsAmount = min(
            amount,
            Int64((Double(amount) * essentials / total).rounded())
        )
        state.essentials.availableAmount = try creditCategoryBalance(
            essentialsAmount,
            currentAmount: state.essentials.availableAmount
        )
        state.wants.availableAmount = try creditCategoryBalance(
            amount - essentialsAmount,
            currentAmount: state.wants.availableAmount
        )
    }

    private func movement(index: Int, delta: Int64, distributed: Int64, rate: Double? = nil, in state: AppBudgetState) -> FinanceOperationResult {
        let account = state.finance.accounts[index]
        return FinanceOperationResult(accountID: account.id, accountAmount: money(delta),
                                      currencyCode: account.currencyCode ?? state.currencyCode,
                                      exchangeRate: rate, distributedAmount: money(distributed))
    }

    // Ограничиваем целые копейки диапазоном точного представления Double.
    private let maximumCents: Int64 = 1 << 52

    private func cents(_ amount: Double) throws -> Int64 {
        let scaled = (amount * 100).rounded()
        guard amount.isFinite, amount >= 0, scaled <= Double(maximumCents) else {
            throw FinanceEngineError.invalidAmount
        }
        return Int64(scaled)
    }

    private func signedCents(_ amount: Double) throws -> Int64 {
        let scaled = (amount * 100).rounded()
        guard amount.isFinite,
              scaled >= -Double(maximumCents),
              scaled <= Double(maximumCents) else {
            throw FinanceEngineError.invalidAmount
        }
        return Int64(scaled)
    }

    private func positiveCents(_ amount: Double) throws -> Int64 {
        guard BudgetInputLimit.isValid(amount) else { throw FinanceEngineError.invalidAmount }
        let value = try cents(amount)
        guard value > 0 else { throw FinanceEngineError.invalidAmount }
        return value
    }

    private func adding(_ amount: Int64, to balance: Int64) throws -> Int64 {
        guard amount <= maximumCents - balance else { throw FinanceEngineError.invalidAmount }
        return balance + amount
    }

    private func creditCategoryBalance(
        _ amount: Int64,
        currentAmount: Double
    ) throws -> Double {
        let current = try signedCents(currentAmount)
        let (result, overflow) = current.addingReportingOverflow(amount)
        guard !overflow,
              result >= -maximumCents,
              result <= maximumCents else {
            throw FinanceEngineError.invalidAmount
        }
        return money(result)
    }

    private func cap(_ account: FinanceAccountState) throws -> Int64 {
        if account.kind == .emergencyFund {
            return try cents(account.targetAmount ?? account.fundingRule.minimumBalance)
        }
        if account.kind == .goal {
            return try cents(account.targetAmount ?? 0)
        }
        return try account.targetAmount.map { try cents($0) } ?? maximumCents
    }

    private func money(_ cents: Int64) -> Double { Double(cents) / 100 }

    private func validateRate(_ rate: Double) throws {
        guard rate.isFinite, rate > 0 else { throw FinanceEngineError.invalidExchangeRate }
    }

    private func validate(_ state: AppBudgetState) throws {
        guard state.hasValidInvariants, state.hasValidAllocationPlan else { throw FinanceEngineError.invalidState }
        _ = try cents(state.finance.unallocatedAmount)
        for account in state.finance.accounts {
            _ = try cents(account.balanceAmount)
            _ = try cents(account.fundingRule.minimumBalance)
            _ = try cap(account)
        }
    }
}
