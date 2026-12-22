import Foundation

/// Whole-unit rounding is only used when initially forming the budget.
/// Largest remainders preserve the total; foreign currencies are never mixed in.
enum InitialFormationMoneyRounder {
    static func roundState(_ state: inout AppBudgetState) {
        let domesticIndices = state.finance.accounts.indices.filter {
            !state.finance.accounts[$0].kind.usesForeignCurrency
        }
        let financeAmount = domesticIndices.reduce(state.finance.unallocatedAmount) {
            $0 + state.finance.accounts[$1].balanceAmount
        }
        let totals = rounded([
            state.essentials.availableAmount, state.wants.availableAmount,
            financeAmount
        ])
        state.essentials.availableAmount = totals[0]
        state.wants.availableAmount = totals[1]
        let financeAmounts = rounded(
            domesticIndices.map { state.finance.accounts[$0].balanceAmount }
                + [state.finance.unallocatedAmount],
            total: totals[2]
        )
        for (position, index) in domesticIndices.enumerated() {
            state.finance.accounts[index].balanceAmount = financeAmounts[position]
        }
        state.finance.unallocatedAmount = financeAmounts.last ?? 0
        for index in state.finance.accounts.indices where state.finance.accounts[index].kind.usesForeignCurrency {
            state.finance.accounts[index].balanceAmount.round()
        }
    }

    private static func rounded(_ amounts: [Double], total: Double? = nil) -> [Double] {
        var result = amounts.map { floor(max(0, $0)) }
        let target = total ?? amounts.reduce(0, +).rounded()
        let count = max(0, Int((target - result.reduce(0, +)).rounded()))
        let indices = amounts.indices.sorted {
            let left = amounts[$0] - result[$0]
            let right = amounts[$1] - result[$1]
            return abs(left - right) > 0.0001 ? left > right : $0 < $1
        }
        for index in indices.prefix(count) { result[index] += 1 }
        return result
    }
}
