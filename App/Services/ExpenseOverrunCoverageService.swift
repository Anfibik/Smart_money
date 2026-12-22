import Foundation

/// Covers only the actual shortfall, not a previously covered budget overrun.
/// The caller works on a copy and journals this as part of the expense.
struct ExpenseOverrunCoverageService {
    func cover(category: SharedExpenseCategoryKind, in state: inout AppBudgetState) throws {
        let cash = category == .essentials ? state.essentials.availableAmount : state.wants.availableAmount
        guard cash < 0 else { return }
        var needed = CoreBudgetValue.amount(-cash)
        let initialNeed = needed

        withdraw(from: .savings, needed: &needed, in: &state)

        // A donor must have a positive displayed remainder. Coverage already
        // assigned to its own spending cannot circulate back as fresh budget.
        if needed > 0 {
            if category == .essentials {
                let amount = min(needed, max(0, state.wants.remainingAmount))
                state.wants.availableAmount = CoreBudgetValue.signedAmount(state.wants.availableAmount - amount)
                needed = CoreBudgetValue.amount(needed - amount)
            } else {
                let amount = min(needed, max(0, state.essentials.remainingAmount))
                state.essentials.availableAmount = CoreBudgetValue.signedAmount(state.essentials.availableAmount - amount)
                needed = CoreBudgetValue.amount(needed - amount)
            }
        }

        // Goals retain their stored order; no goal is completed or removed.
        withdraw(from: .goal, needed: &needed, in: &state)
        withdraw(from: .emergencyFund, needed: &needed, in: &state)

        let covered = CoreBudgetValue.amount(initialNeed - needed)
        guard covered > 0 else { return }
        if category == .essentials {
            state.essentials.availableAmount = CoreBudgetValue.signedAmount(state.essentials.availableAmount + covered)
            state.essentials.periodCoverageAmount = try credit(covered, to: state.essentials.periodCoverageAmount)
        } else {
            state.wants.availableAmount = CoreBudgetValue.signedAmount(state.wants.availableAmount + covered)
            state.wants.periodCoverageAmount = try credit(covered, to: state.wants.periodCoverageAmount)
        }
    }

    private func withdraw(from kind: FinanceAccountKind, needed: inout Double, in state: inout AppBudgetState) {
        for index in state.finance.accounts.indices where state.finance.accounts[index].kind == kind && needed > 0 {
            let amount = min(needed, state.finance.accounts[index].balanceAmount)
            state.finance.accounts[index].balanceAmount = CoreBudgetValue.amount(state.finance.accounts[index].balanceAmount - amount)
            needed = CoreBudgetValue.amount(needed - amount)
        }
    }

    private func credit(_ amount: Double, to balance: Double) throws -> Double {
        let result = balance + amount
        guard result.isFinite, result * 100 <= Double(Int64(1) << 52) else {
            throw CoreBudgetEngineError.invalidState
        }
        return CoreBudgetValue.amount(result)
    }
}
