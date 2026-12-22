import Foundation

final class BudgetStatisticsService {
    private let calendar: Calendar

    init(calendar: Calendar = .current) {
        self.calendar = calendar
    }

    func availableMonths(
        from events: [BudgetHistoryEvent],
        state: AppBudgetState? = nil,
        now: Date = Date()
    ) -> [HistoryMonthOption] {
        // A budget exists even without transactions (including zero-income
        // onboarding). Archived periods preserve its start after rollover.
        let savedPeriods = state.map { [$0.period] + $0.monthlySnapshots.map(\.period) } ?? []
        let savedDates = savedPeriods.compactMap {
            calendar.date(from: DateComponents(year: $0.year, month: $0.month, day: 1))
        }
        let latestMonthDate = max(startOfMonth(for: now), savedDates.max() ?? startOfMonth(for: now))
        let earliestDate = (events.map(\.createdAt) + savedDates).min() ?? now
        var cursor = min(startOfMonth(for: earliestDate), latestMonthDate)
        var result: [HistoryMonthOption] = []

        while cursor <= latestMonthDate {
            let components = calendar.dateComponents([.year, .month], from: cursor)
            result.append(
                HistoryMonthOption(
                    year: components.year ?? 0,
                    month: components.month ?? 1
                )
            )

            guard let next = calendar.date(byAdding: .month, value: 1, to: cursor) else { break }
            cursor = next
        }

        return result.sorted { lhs, rhs in
            if lhs.year == rhs.year {
                return lhs.month > rhs.month
            }
            return lhs.year > rhs.year
        }
    }

    func availableYears(from events: [BudgetHistoryEvent], state: AppBudgetState? = nil, now: Date = Date()) -> [Int] {
        Array(Set(availableMonths(from: events, state: state, now: now).map(\.year))).sorted(by: >)
    }

    func eventsForSelectedPeriod(
        from events: [BudgetHistoryEvent],
        mode: HistoryPeriodMode,
        selectedMonth: HistoryMonthOption?,
        selectedYear: Int?,
        now: Date = Date()
    ) -> [BudgetHistoryEvent] {
        let filtered: [BudgetHistoryEvent]

        switch mode {
        case .month:
            guard let selectedMonth,
                  let monthStart = selectedMonth.startDate(calendar: calendar),
                  let monthEnd = calendar.date(byAdding: .month, value: 1, to: monthStart) else {
                filtered = []
                break
            }
            filtered = events.filter { $0.createdAt >= monthStart && $0.createdAt < monthEnd }

        case .year:
            let year = selectedYear ?? calendar.component(.year, from: now)
            guard let yearStart = calendar.date(from: DateComponents(year: year, month: 1, day: 1)),
                  let yearEnd = calendar.date(byAdding: .year, value: 1, to: yearStart) else {
                filtered = []
                break
            }
            filtered = events.filter { $0.createdAt >= yearStart && $0.createdAt < yearEnd }

        case .allTime:
            filtered = events
        }

        return filtered.sorted { $0.createdAt > $1.createdAt }
    }

    func buildSummary(from periodEvents: [BudgetHistoryEvent]) -> BudgetStatisticsSummary {
        let reportEvents = periodEvents.filter { $0.isInformational != true }
        let statisticEvents = reportEvents.filter(\.affectsStatistics)
        let incomeEvents = statisticEvents.filter { $0.type == .income }
        let expenseEvents = statisticEvents.filter { $0.type == .expense }
        let totalIncome = roundToCents(incomeEvents.reduce(0) { $0 + $1.amount })
        let totalExpense = roundToCents(expenseEvents.reduce(0) { $0 + $1.amount })
        return BudgetStatisticsSummary(
            totalIncome: totalIncome,
            totalExpense: totalExpense,
            netResult: roundToCents(totalIncome - totalExpense),
            operationCount: reportEvents.count,
            incomeOperationsCount: incomeEvents.count,
            expenseOperationsCount: expenseEvents.count,
            transferOperationsCount: reportEvents.filter { $0.type.isTransfer }.count
        )
    }

    private func startOfMonth(for date: Date) -> Date {
        let components = calendar.dateComponents([.year, .month], from: date)
        return calendar.date(from: components) ?? date
    }

    private func roundToCents(_ value: Double) -> Double {
        (value * 100).rounded() / 100
    }
}
