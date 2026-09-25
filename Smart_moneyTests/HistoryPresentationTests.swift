import XCTest
import SwiftUI
@testable import Smart_money

@MainActor
final class HistoryPresentationTests: XCTestCase {
    func testExpenseFormValidatesAmountWithoutRequiringBudgetCoverage() {
        let id = UUID()
        let edit = EditSubcategoryTarget(subcategoryID: id, categoryType: .essentials,
            categoryTitle: "Основные", subcategoryName: "Питание", isSystem: true,
            isRequired: true, minimumRequirementIsLocked: false, fundingMode: .automatic,
            budgetBehavior: .sharedPool, moneyBehavior: .expenseTracker, currencyCode: "UAH")
        let target = ExpenseTarget(categoryType: .essentials, subcategoryID: id,
            subcategoryName: "Питание", currencyCode: "UAH", budgetBehavior: .sharedPool,
            moneyBehavior: .expenseTracker, systemKey: .food, editTarget: edit)
        for balance in [100.0, 0, -100] {
            for (input, expected) in [("", false), ("0", false), ("0,01", true),
                ("200", true), ("1000000000", true), ("1000000001", false)] {
                let form = ExpenseSheetView(target: target, currencyCode: "UAH",
                    currentCardAmount: balance, historyEntries: [], managementDestination: EmptyView(),
                    expenseInput: .constant(input), onPay: { _ in }, onHide: {}, onCancel: {})
                XCTAssertEqual(form.canPay, expected, "Input: \(input); balance: \(balance)")
            }
        }
    }

    func testCurrencyOperationsStayInCardHistoryButNotInGeneralStatistics() throws {
        for currencyCode in ["USD", "UAH"] {
            var state = makeTestBudgetState()
            let currency = FinanceAccountState(kind: .currencySavings, name: "Валюта", iconName: "banknote",
                balanceAmount: 100, currencyCode: currencyCode)
            state.finance.accounts = [currency]
            let budget = AppBudgetViewModel(store: BudgetTestStore(state: state))
            let statistics = HistoryAndStatisticsViewModel(appBudgetViewModel: budget)
            let now = Date()
            try budget.performFinanceOperation(.depositCurrency(accountID: currency.id, amount: 50), for: state.period, createdAt: now)
            try budget.performFinanceOperation(.withdrawCurrency(accountID: currency.id, amount: 20), for: state.period, createdAt: now)
            XCTAssertEqual(statistics.summary.operationCount, 0)
            XCTAssertEqual(statistics.summary.transferOperationsCount, 0)
            XCTAssertEqual(statistics.summary.totalIncome, 0)
            XCTAssertEqual(statistics.summary.totalExpense, 0)
            XCTAssertTrue(statistics.historySections.isEmpty)
            XCTAssertEqual(budget.state?.domesticRemainingAmount, state.domesticRemainingAmount)
            XCTAssertEqual(budget.historyEvents.count, 2)
            XCTAssertEqual(CardHistoryService().rows(from: budget.historyEntries, cardID: currency.id, now: now).count, 2)
            let direct = BudgetStatisticsService().buildSummary(from: budget.historyEvents)
            XCTAssertEqual(direct.operationCount, 0)
            XCTAssertEqual(direct.transferOperationsCount, 0)
            let saved = try JSONDecoder().decode(AppBudgetState.self, from: JSONEncoder().encode(XCTUnwrap(budget.state)))
            let restored = AppBudgetViewModel(store: BudgetTestStore(state: saved))
            XCTAssertTrue(HistoryAndStatisticsViewModel(appBudgetViewModel: restored).historySections.isEmpty)
            XCTAssertEqual(CardHistoryService().rows(from: restored.historyEntries, cardID: currency.id, now: now).count, 2)
            try restored.undoHistoryEntry(id: XCTUnwrap(restored.historyEntries.first).id, now: now)
            XCTAssertEqual(restored.state?.finance.accounts.first?.balanceAmount, 150)
        }
    }

    func testCurrencyEntriesDoNotHideRealIncomeExpenseOrInternalTransfer() throws {
        var state = makeTestBudgetState()
        let currency = FinanceAccountState(kind: .currencySavings, name: "Валюта", iconName: "banknote", currencyCode: "USD")
        let savings = FinanceAccountState(kind: .savings, name: "Накопления", iconName: "banknote")
        state.finance.accounts = [currency, savings]
        let budget = AppBudgetViewModel(store: BudgetTestStore(state: state))
        let now = Date()
        try budget.performFinanceOperation(.depositSavings(accountID: savings.id, amount: 100), for: state.period, createdAt: now)
        try budget.performFinanceOperation(.withdrawSavings(accountID: savings.id, amount: 50, destination: .expenseCategories), for: state.period, createdAt: now)
        try budget.registerExpense(category: .essentials, cardID: state.essentials.cards[0].id, amount: 10, for: state.period, createdAt: now)
        let before = BudgetStatisticsService().buildSummary(from: budget.historyEvents)
        try budget.performFinanceOperation(.depositCurrency(accountID: currency.id, amount: 500), for: state.period, createdAt: now)
        let statistics = HistoryAndStatisticsViewModel(appBudgetViewModel: budget)
        XCTAssertEqual(statistics.summary.totalIncome, 100)
        XCTAssertEqual(statistics.summary.totalExpense, 10)
        XCTAssertEqual(statistics.summary.operationCount, before.operationCount)
        XCTAssertEqual(statistics.summary.transferOperationsCount, before.transferOperationsCount)
        XCTAssertEqual(statistics.historySections.flatMap(\.events).count, 3)
        statistics.periodMode = .year
        XCTAssertEqual(statistics.summary.operationCount, 3)
        statistics.periodMode = .allTime
        XCTAssertEqual(statistics.summary.operationCount, 3)
    }

    func testMonthsWithoutHistoryRemainSelectableAfterRolloverAndReload() throws {
        let calendar = Calendar.current
        let now = Date()
        let start = try XCTUnwrap(calendar.date(byAdding: .month, value: -14, to: now))
        var state = makeTestBudgetState()
        state.period = BudgetPeriod(date: start)
        state.periodOpeningAmount = 500
        state.essentials.availableAmount = 500
        state.essentials.periodOpeningAmount = 500
        let budget = AppBudgetViewModel(store: BudgetTestStore(state: state))
        try budget.rolloverIfNeeded(to: BudgetPeriod(date: now))
        let encoded = try JSONEncoder().encode(XCTUnwrap(budget.state))
        let saved = try JSONDecoder().decode(AppBudgetState.self, from: encoded)
        let reloaded = AppBudgetViewModel(store: BudgetTestStore(state: saved))
        let statistics = HistoryAndStatisticsViewModel(appBudgetViewModel: reloaded)
        XCTAssertEqual(statistics.availableMonths.count, 15)
        XCTAssertEqual(statistics.availableMonths.last, HistoryMonthOption(year: state.period.year, month: state.period.month))
        XCTAssertEqual(Set(statistics.availableYears), Set(statistics.availableMonths.map(\.year)))
        for month in statistics.availableMonths {
            statistics.selectCalendarMonth(month)
            XCTAssertEqual(statistics.selectedMonth, month)
            XCTAssertTrue(statistics.historySections.isEmpty)
            XCTAssertEqual(statistics.summary.totalIncome, 0)
            XCTAssertEqual(statistics.summary.totalExpense, 0)
        }
        XCTAssertEqual(reloaded.state, saved)
        XCTAssertTrue(saved.monthlySnapshots.allSatisfy { $0.openingAmount == 500 && $0.closingAmount == 500 })
    }

    func testDeletingOnlyTransactionDoesNotRemoveBudgetStartMonth() throws {
        let calendar = Calendar.current
        let now = Date()
        let start = try XCTUnwrap(calendar.date(byAdding: .month, value: -2, to: now))
        var state = makeTestBudgetState()
        state.period = BudgetPeriod(date: start)
        state.essentials.availableAmount = 100
        let budget = AppBudgetViewModel(store: BudgetTestStore(state: state))
        try budget.rolloverIfNeeded(to: BudgetPeriod(date: now))
        let statistics = HistoryAndStatisticsViewModel(appBudgetViewModel: budget)
        let firstMonth = try XCTUnwrap(statistics.availableMonths.last)
        let card = try XCTUnwrap(state.essentials.cards.first)
        try budget.registerExpense(category: .essentials, cardID: card.id, amount: 20, for: BudgetPeriod(date: now), createdAt: now)
        XCTAssertEqual(statistics.summary.totalExpense, 20)
        try budget.undoHistoryEntry(id: XCTUnwrap(budget.historyEntries.first).id, now: now)
        XCTAssertEqual(statistics.availableMonths.count, 3)
        XCTAssertEqual(statistics.availableMonths.last, firstMonth)
        XCTAssertEqual(statistics.summary.totalExpense, 0)
        XCTAssertTrue(statistics.historySections.isEmpty)
        statistics.selectCalendarMonth(firstMonth)
        XCTAssertEqual(statistics.selectedMonth, firstMonth)
    }

    func testCalendarRangeUsesSavedBudgetWithoutEventsOrFuturePadding() throws {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(secondsFromGMT: 0)!
        let now = try XCTUnwrap(calendar.date(from: DateComponents(year: 2026, month: 2, day: 10)))
        var state = makeTestBudgetState()
        state.period = BudgetPeriod(year: 2025, month: 12)
        let service = BudgetStatisticsService(calendar: calendar)
        XCTAssertEqual(service.availableMonths(from: [], state: state, now: now), [
            HistoryMonthOption(year: 2026, month: 2),
            HistoryMonthOption(year: 2026, month: 1),
            HistoryMonthOption(year: 2025, month: 12)
        ])
        XCTAssertEqual(service.availableYears(from: [], state: state, now: now), [2026, 2025])
        XCTAssertEqual(service.availableMonths(from: [], now: now), [HistoryMonthOption(year: 2026, month: 2)])
        // A backwards device clock must not hide an already saved reporting month.
        state.monthlySnapshots = [.init(period: state.period, openingAmount: 50, incomeAmount: 0, expenseAmount: 0, closingAmount: 50)]
        state.period = BudgetPeriod(year: 2026, month: 3)
        XCTAssertEqual(service.availableMonths(from: [], state: state, now: now).first, HistoryMonthOption(year: 2026, month: 3))
    }

    func testCardReorderingPersistsWithoutChangingMoneyOrCoreOrder() throws {
        let state = makeTestBudgetState()
        let model = AppBudgetViewModel(store: BudgetTestStore(state: state))
        for category in ExpenseCategoryType.allCases {
            let ids = model.orderedCardIDs(in: category)
            guard ids.count > 1 else { continue }
            try model.moveCard(ids[0], to: ids[1], in: category)
            XCTAssertEqual(Array(model.orderedCardIDs(in: category).prefix(2)), [ids[1], ids[0]])
        }
        let updated = try XCTUnwrap(model.state)
        XCTAssertEqual(updated.essentials, state.essentials)
        XCTAssertEqual(updated.wants, state.wants)
        XCTAssertEqual(updated.finance, state.finance)
        XCTAssertEqual(updated.history, state.history)
        let decoded = try JSONDecoder().decode(AppBudgetState.self, from: JSONEncoder().encode(updated))
        let restored = AppBudgetViewModel(store: BudgetTestStore(state: decoded))
        for category in ExpenseCategoryType.allCases {
            XCTAssertEqual(restored.orderedCardIDs(in: category), model.orderedCardIDs(in: category))
        }
        let before = model.state
        try model.moveCard(state.essentials.cards[0].id, to: UUID(), in: .wants)
        XCTAssertEqual(model.state, before)
    }

    func testCalendarScrollSelectionUpdatesSummaryAndHistoryTogether() throws {
        var state = makeTestBudgetState()
        state.essentials.availableAmount = 1_000
        let budget = AppBudgetViewModel(store: BudgetTestStore(state: state))
        let card = try XCTUnwrap(state.essentials.cards.first)
        let now = Date()
        let earlier = try XCTUnwrap(Calendar.current.date(byAdding: .year, value: -1, to: now))
        for (date, amount) in [(earlier, 100.0), (now, 200.0)] {
            try budget.registerExpense(
                category: .essentials, cardID: card.id, amount: amount,
                for: state.period, createdAt: date
            )
        }
        let statistics = HistoryAndStatisticsViewModel(appBudgetViewModel: budget)
        XCTAssertEqual(statistics.summary.totalExpense, 200)
        let previousYear = Calendar.current.component(.year, from: earlier)
        statistics.selectCalendarYear(previousYear)
        XCTAssertEqual(statistics.selectedMonth?.year, previousYear)
        XCTAssertEqual(statistics.selectedMonth?.month, Calendar.current.component(.month, from: now))
        XCTAssertEqual(statistics.summary.totalExpense, 100)
        XCTAssertEqual(statistics.historySections.flatMap(\.events).count, 1)
        XCTAssertTrue(statistics.historySections.flatMap(\.events).allSatisfy {
            Calendar.current.component(.year, from: $0.createdAt) == previousYear
                && Calendar.current.component(.month, from: $0.createdAt) == statistics.selectedMonth?.month
        })

        let emptyMonth = try XCTUnwrap(statistics.monthsInSelectedYear.last)
        statistics.selectCalendarMonth(emptyMonth)
        if emptyMonth.month != Calendar.current.component(.month, from: earlier) {
            XCTAssertEqual(statistics.summary.totalExpense, 0)
            XCTAssertTrue(statistics.historySections.isEmpty)
        }

        statistics.selectCalendarYear(Calendar.current.component(.year, from: now))
        XCTAssertEqual(statistics.selectedMonth?.month, Calendar.current.component(.month, from: now))
        XCTAssertEqual(statistics.summary.totalExpense, 200)
        let selection = statistics.selectedMonth
        XCTAssertEqual(statistics.historySections.flatMap(\.events).map(\.amount), [200])
        statistics.selectCalendarYear(previousYear - 10)
        XCTAssertEqual(statistics.selectedMonth, selection)
    }

    func testFinanceCannotRegisterExpenseThroughSharedCardAPI() throws {
        let viewModel = makeViewModel()
        let before = try XCTUnwrap(viewModel.state)
        let targetID = try XCTUnwrap(before.finance.accounts.first?.id)
        XCTAssertFalse(viewModel.addExpenseWithAutomaticForcedCoverage(
            categoryType: .savings, subcategoryID: targetID, amount: 100
        ))
        XCTAssertFalse(viewModel.addExpenseWithManualForcedCoverage(
            categoryType: .savings, subcategoryID: targetID, amount: 100, allocations: [:]
        ))
        viewModel.addExpense(categoryType: .savings, subcategoryID: targetID, amount: 100)
        XCTAssertEqual(viewModel.state, before)
        XCTAssertTrue(viewModel.historyEntries.isEmpty)
    }

    func testSharedPoolExpenseHasNoInternalCardFundingIndicator() throws {
        var state = makeTestBudgetState()
        state.essentials.availableAmount = 1_000
        let viewModel = AppBudgetViewModel(store: BudgetTestStore(state: state))
        let cardID = try XCTUnwrap(state.essentials.cards.first?.id)
        XCTAssertTrue(viewModel.addExpenseWithAutomaticForcedCoverage(
            categoryType: .essentials, subcategoryID: cardID, amount: 500
        ))
        let entries = BudgetHistoryPresentation.entries(from: viewModel.historyEvents)
        XCTAssertEqual(entries.count, 1)
        XCTAssertFalse(try XCTUnwrap(entries.first).hasInternalMovements)
    }

    func testExpenseCardHistoryContainsOnlyCurrentMonthOperationsForThatCard() throws {
        var state = makeTestBudgetState()
        state.essentials.availableAmount = 1_000
        let viewModel = AppBudgetViewModel(store: BudgetTestStore(state: state))
        let first = try XCTUnwrap(state.essentials.cards.first)
        let second = try XCTUnwrap(state.essentials.cards.dropFirst().first)
        let now = Date()
        let previousMonth = Calendar.current.date(byAdding: .month, value: -1, to: now)!

        try viewModel.registerExpense(
            category: .essentials,
            cardID: first.id,
            amount: 100,
            for: state.period,
            createdAt: previousMonth
        )
        try viewModel.registerExpense(
            category: .essentials,
            cardID: second.id,
            amount: 200,
            for: state.period,
            createdAt: now
        )
        try viewModel.registerExpense(
            category: .essentials,
            cardID: first.id,
            amount: 300,
            for: state.period,
            createdAt: now
        )

        let rows = CardHistoryService().rows(
            from: viewModel.historyEntries,
            cardID: first.id,
            now: now
        )
        XCTAssertEqual(rows.count, 1)
        XCTAssertEqual(rows.first?.title, "Расход")
        XCTAssertEqual(rows.first?.amount, -300)
        XCTAssertEqual(rows.first?.currencyCode, "UAH")
    }

    func testStandaloneTransferIsNotMergedWithNearbyExpense() {
        let now = Date()
        let transfer = BudgetHistoryEvent(createdAt: now.addingTimeInterval(-0.1),
            type: .categoryReallocation, amount: 250, currencyCode: "UAH",
            categoryType: .savings, subcategoryNameSnapshot: "Цель")
        let expense = BudgetHistoryEvent(createdAt: now, type: .expense, amount: 500,
            currencyCode: "UAH", categoryType: .savings, subcategoryNameSnapshot: "Цель")
        let entries = BudgetHistoryPresentation.entries(from: [transfer, expense])
        XCTAssertEqual(entries.map { $0.event.id }, [expense.id, transfer.id])
        XCTAssertTrue(entries.allSatisfy { !$0.hasInternalMovements })
    }

    private func makeViewModel() -> AppBudgetViewModel {
        var state = makeTestBudgetState()
        state.finance.accounts = [
            FinanceAccountState(kind: .goal, name: "Цель", iconName: "star", balanceAmount: 500),
            FinanceAccountState(kind: .savings, name: "Накопления", iconName: "banknote",
                balanceAmount: 500, fundingRule: FinanceFundingRule(minimumBalance: 100))
        ]
        return AppBudgetViewModel(store: BudgetTestStore(state: state))
    }
}
