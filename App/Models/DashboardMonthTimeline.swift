import Foundation

extension AppBudgetState {
    func dashboardArchive(for selectedPeriod: BudgetPeriod?, isExpanded: Bool) -> BudgetMonthlySnapshot? {
        guard isExpanded, let selectedPeriod, selectedPeriod.isBefore(period) else { return nil }
        return monthlySnapshots.last { $0.period == selectedPeriod }
    }
}

struct DashboardMonthSummary: Identifiable, Equatable {
    let period: BudgetPeriod
    let openingAmount: Double
    let incomeAmount: Double
    let expenseAmount: Double
    let domesticAmount: Double
    let foreignHoldings: [ForeignHolding]

    var balanceAmount: Double {
        CoreBudgetValue.signedAmount(foreignHoldings.reduce(domesticAmount) { $0 + $1.convertedAmount })
    }

    var id: BudgetPeriod { period }
}

struct DashboardMonthTimeline {
    let summaries: [DashboardMonthSummary]
    let currentSummary: DashboardMonthSummary

    init(state: AppBudgetState) {
        currentSummary = DashboardMonthSummary(
            period: state.period,
            openingAmount: state.periodOpeningAmount,
            incomeAmount: state.periodIncomeAmount,
            expenseAmount: state.periodSpentAmount,
            domesticAmount: state.domesticRemainingAmount,
            foreignHoldings: state.finance.foreignHoldings
        )
        var archived: [BudgetPeriod: DashboardMonthSummary] = [:]
        for snapshot in state.monthlySnapshots where snapshot.period.isBefore(state.period) {
            archived[snapshot.period] = DashboardMonthSummary(
                period: snapshot.period,
                openingAmount: snapshot.openingAmount,
                incomeAmount: snapshot.incomeAmount,
                expenseAmount: snapshot.expenseAmount,
                domesticAmount: snapshot.closingAmount,
                foreignHoldings: snapshot.foreignHoldings ?? []
            )
        }
        summaries = (Array(archived.values) + [currentSummary])
            .sorted { $0.period.isBefore($1.period) }
    }

    func summary(for period: BudgetPeriod) -> DashboardMonthSummary? {
        summaries.first { $0.period == period }
    }

    func neighbor(of period: BudgetPeriod, offset: Int) -> BudgetPeriod? {
        guard let index = summaries.firstIndex(where: { $0.period == period }),
              summaries.indices.contains(index + offset) else { return nil }
        return summaries[index + offset].period
    }
}
