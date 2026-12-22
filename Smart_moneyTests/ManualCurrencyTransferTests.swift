import XCTest
@testable import Smart_money

@MainActor
final class ManualCurrencyTransferTests: XCTestCase {
    func testLegacyBalanceNeedsRateAndRevaluationDoesNotCreateIncome() throws {
        var state = makeTestBudgetState()
        state.essentials.availableAmount = 100_000
        let account = FinanceAccountState(kind: .currencySavings, name: "Currency", iconName: "banknote",
                                          balanceAmount: 2_000, currencyCode: "USD")
        state.finance.accounts = [account]
        let decoded = try JSONDecoder().decode(AppBudgetState.self, from: JSONEncoder().encode(state))
        XCTAssertTrue(decoded.hasValidInvariants)
        let store = BudgetTestStore(state: decoded)
        let model = AppBudgetViewModel(store: store)
        let report = HistoryAndStatisticsViewModel(appBudgetViewModel: model)
        XCTAssertEqual(model.accountRequiringRate?.id, account.id)
        for rate in [0, -1, Double.nan, .infinity, 0.0000001] {
            XCTAssertThrowsError(try model.selectAccountCurrency(accountID: account.id, currency: .eur, exchangeRate: rate))
            XCTAssertEqual(model.state, state)
        }
        try model.selectAccountCurrency(accountID: account.id, currency: .usd, exchangeRate: 42.5)
        XCTAssertNil(model.accountRequiringRate)
        XCTAssertNil(AppBudgetViewModel(store: store).accountRequiringRate)
        let dashboard = DashboardMonthTimeline(state: try XCTUnwrap(model.state))
        XCTAssertEqual(dashboard.currentSummary.balanceAmount, 185_000)
        XCTAssertEqual(dashboard.currentSummary.foreignHoldings.first?.amount, 2_000)
        XCTAssertEqual(report.balanceSummary, dashboard.currentSummary)
        try model.selectAccountCurrency(accountID: account.id, currency: .usd, exchangeRate: 43)
        XCTAssertEqual(report.balanceSummary?.balanceAmount, 186_000)
        XCTAssertEqual(model.state?.domesticRemainingAmount, 100_000)
        XCTAssertEqual(model.state?.essentials, state.essentials)
        XCTAssertEqual(model.state?.wants, state.wants)
        XCTAssertEqual(report.summary.totalIncome, 0)
        XCTAssertEqual(report.summary.totalExpense, 0)
        XCTAssertTrue(model.historyEntries.isEmpty)
        try model.performFinanceOperation(.withdrawCurrency(accountID: account.id, amount: 2_000), for: state.period)
        XCTAssertEqual(report.balanceSummary?.balanceAmount, 100_000)
        XCTAssertTrue(report.balanceSummary?.foreignHoldings.isEmpty == true)
        try model.undoHistoryEntry(id: XCTUnwrap(model.historyEntries.first?.id))
        XCTAssertEqual(report.balanceSummary?.balanceAmount, 186_000)
    }

    func testMonthEndFreezesCurrencyAndRateIncludingSkippedMonthsAndYearEnd() throws {
        var state = makeTestBudgetState()
        state.period = BudgetPeriod(year: 2024, month: 12)
        state.essentials.availableAmount = 100
        let account = FinanceAccountState(kind: .currencySavings, name: "Currency", iconName: "banknote",
                                          balanceAmount: 10, currencyCode: "USD", exchangeRate: 40)
        state.finance.accounts = [account]
        let model = AppBudgetViewModel(store: BudgetTestStore(state: state))
        let february = try XCTUnwrap(Calendar.current.date(from: DateComponents(year: 2025, month: 2, day: 1)))
        try model.selectAccountCurrency(accountID: account.id, currency: .eur, exchangeRate: 45, now: february)
        try model.performFinanceOperation(.depositCurrency(accountID: account.id, amount: 10),
                                          for: BudgetPeriod(date: february), createdAt: february)
        let saved = try JSONEncoder().encode(XCTUnwrap(model.state))
        let restored = try JSONDecoder().decode(AppBudgetState.self, from: saved)
        XCTAssertTrue(restored.hasValidInvariants)
        XCTAssertEqual(restored.periodOpeningAmount, 100)
        XCTAssertEqual(restored.monthlySnapshots.count, 2)
        let timeline = DashboardMonthTimeline(state: restored)
        XCTAssertEqual(timeline.summaries.map(\.balanceAmount), [500, 500, 1_000])
        for snapshot in restored.monthlySnapshots {
            let holding = try XCTUnwrap(snapshot.foreignHoldings?.first)
            XCTAssertEqual(holding.currencyCode, "USD")
            XCTAssertEqual(holding.amount, 10)
            XCTAssertEqual(holding.rate, 40)
            let details = try XCTUnwrap(snapshot.details)
            XCTAssertEqual(details.finance.accounts.first, account)
            let cards = AppBudgetPresentationAdapter.distribution(details: details, income: snapshot.incomeAmount)
                .categoryAllocations.first { $0.type == .savings }?.subcategoryAllocations
            XCTAssertEqual(cards?.first?.balanceCurrencyCode, "USD")
            XCTAssertEqual(cards?.first?.remainingAmount, 10)
            XCTAssertTrue(CardHistoryService().archivedRows(from: restored.history, cardID: account.id,
                                                            snapshot: snapshot).isEmpty)
        }
        let report = HistoryAndStatisticsViewModel(appBudgetViewModel: model)
        report.selectCalendarMonth(.init(year: 2025, month: 1))
        XCTAssertEqual(report.balanceSummary?.balanceAmount, 500)
        report.periodMode = .year
        report.selectedYear = 2024
        XCTAssertEqual(report.balanceSummary?.balanceAmount, 500)
        report.selectedYear = 2025
        XCTAssertEqual(report.balanceSummary?.balanceAmount, 1_000)
        XCTAssertEqual(report.balanceSummary?.foreignHoldings.first?.currencyCode, "EUR")
    }

    func testRateParsingDoesNotConfuseGroupingWithSmallRates() {
        XCTAssertEqual(ForeignHolding.parseRate("0.025"), 0.025)
        XCTAssertEqual(ForeignHolding.parseRate("0,025"), 0.025)
        XCTAssertEqual(ForeignHolding.parseRate("42,512345"), 42.512345)
        XCTAssertEqual(ForeignHolding.convert(1, at: 1.005), 1.01)
        XCTAssertEqual(ForeignHolding.convert(123.45, at: 0.025), 3.09)
        for text in ["", "0", "-2", "1.2.3", "2,1234567", "abc", "1e3"] {
            XCTAssertNil(ForeignHolding.parseRate(text))
        }
    }

    func testForeignCurrencyCatalogContainsSupportedCommonCurrencies() {
        XCTAssertEqual(
            Smart_money.ForeignCurrencyType.allCases.map(\.rawValue),
            ["USD", "EUR", "GBP", "CHF", "PLN", "CAD", "JPY", "CNY", "RUB"]
        )
        XCTAssertEqual(Smart_money.AppCurrencyFormatter.symbol(for: "GBP"), "£")
        XCTAssertEqual(Smart_money.AppCurrencyFormatter.symbol(for: "PLN"), "zł")
        XCTAssertEqual(Smart_money.AppCurrencyFormatter.symbol(for: "RUB"), "₽")
        XCTAssertEqual(
            Smart_money.AppCurrencyFormatter.string(3_925, currencyCode: "CAD", locale: Locale(identifier: "uk_UA"))
                .replacingOccurrences(of: "\u{00A0}", with: " ")
                .replacingOccurrences(of: "\u{202F}", with: " "),
            "3 925,00 C$"
        )
    }

    func testCoreCurrencyDepositPreservesCurrencyAndBalance() throws {
        let currencyCardID = UUID()
        let currencyCard = Smart_money.Subcategory(
            id: currencyCardID,
            name: "Валюта",
            isSystem: true,
            systemKey: .currency,
            balanceCurrencyCode: Smart_money.ForeignCurrencyType.usd.rawValue
        )
        let viewModel = makeViewModel(
            income: 0,
            categories: [
                Smart_money.ExpenseCategory(
                    type: .savings,
                    percentage: 0,
                    subcategories: [currencyCard]
                )
            ]
        )
        try viewModel.selectAccountCurrency(accountID: currencyCardID, currency: .usd, exchangeRate: 42.5)
        try viewModel.performFinanceOperation(.depositCurrency(accountID: currencyCardID, amount: 250), for: BudgetPeriod(date: Date()))


        let allocation = try allocation(in: viewModel, subcategoryID: currencyCardID)
        XCTAssertEqual(allocation.balanceCurrencyCode, "USD")
        XCTAssertEqual(allocation.remainingAmount, 250, accuracy: 0.0001)
    }

    func testSaleDistributesProceedsAndUndoRestoresBothCurrencies() throws {
        var state = makeTestBudgetState()
        let currency = FinanceAccountState(kind: .currencySavings, name: "Валюта", iconName: "dollarsign",
            balanceAmount: 100, currencyCode: "USD")
        state.finance.accounts = [currency]
        let viewModel = AppBudgetViewModel(store: BudgetTestStore(state: state))
        try viewModel.performFinanceOperation(.sellCurrency(accountID: currency.id,
            amount: 10, exchangeRate: 41.5), for: state.period)
        XCTAssertEqual(viewModel.state?.finance.accounts[0].balanceAmount, 90)
        XCTAssertEqual(viewModel.state?.domesticRemainingAmount ?? -1, 415, accuracy: 0.0001)
        let event = try XCTUnwrap(viewModel.historyEvents.first)
        XCTAssertEqual(event.type, .currencyConversion)
        XCTAssertEqual(event.amount, 10)
        XCTAssertEqual(event.currencyCode, "USD")
        XCTAssertTrue(event.counterpartyNameSnapshot?.contains("415") == true)
        try viewModel.undoHistoryEntry(id: event.id)
        XCTAssertEqual(viewModel.state, state)
    }

    func testManualCurrencyCardCannotFundAnotherCardExpense() throws {
        let goalCardID = UUID()
        let currencyCardID = UUID()
        let goalCard = Smart_money.Subcategory(
            id: goalCardID,
            name: "Цель",
            isSystem: true,
            systemKey: .goal,
            financeConfiguration: FinanceCardConfiguration(fundingRule: FinanceFundingRule(weight: 100))
        )
        let currencyCard = Smart_money.Subcategory(
            id: currencyCardID,
            name: "Валюта",
            isSystem: true,
            systemKey: .currency,
            balanceCurrencyCode: Smart_money.ForeignCurrencyType.usd.rawValue
        )
        let viewModel = makeViewModel(
            income: 0,
            categories: [
                Smart_money.ExpenseCategory(
                    type: .savings,
                    percentage: 100,
                    subcategories: [goalCard, currencyCard]
                )
            ]
        )
        try viewModel.selectAccountCurrency(accountID: currencyCardID, currency: .usd, exchangeRate: 42.5)
        try viewModel.performFinanceOperation(.depositCurrency(accountID: currencyCardID, amount: 100), for: BudgetPeriod(date: Date()))
        let historyCountBeforeExpense = viewModel.historyEvents.count

        XCTAssertThrowsError(try viewModel.registerExpense(
            category: .essentials,
            cardID: goalCardID,
            amount: 50, for: BudgetPeriod(date: Date())))

        XCTAssertEqual(viewModel.historyEvents.count, historyCountBeforeExpense)
        XCTAssertEqual(
            try allocation(in: viewModel, subcategoryID: currencyCardID).remainingAmount,
            100,
            accuracy: 0.0001
        )
        XCTAssertEqual(
            try allocation(in: viewModel, subcategoryID: goalCardID).spentAmount,
            0,
            accuracy: 0.0001
        )
    }

    func testWithdrawalOnlyReducesCurrencyBalanceAndCanBeUndone() throws {
        var state = makeTestBudgetState()
        let account = FinanceAccountState(kind: .currencySavings, name: "Валюта", iconName: "dollarsign",
            balanceAmount: 100, currencyCode: "USD")
        state.finance.accounts = [account]
        let vm = AppBudgetViewModel(store: BudgetTestStore(state: state))
        try vm.performFinanceOperation(.withdrawCurrency(accountID: account.id, amount: 40), for: state.period)
        XCTAssertEqual(vm.state?.finance.accounts.first?.balanceAmount, 60)
        XCTAssertEqual(vm.state?.essentials, state.essentials)
        XCTAssertEqual(vm.state?.wants, state.wants)
        XCTAssertEqual(vm.state?.domesticRemainingAmount, state.domesticRemainingAmount)
        XCTAssertEqual(vm.historyEvents.first?.type, .currencyWithdrawal)
        XCTAssertFalse(try XCTUnwrap(vm.historyEvents.first).affectsStatistics)
        XCTAssertEqual(vm.state?.periodSpentAmount, 0)
        let rows = CardHistoryService().rows(from: vm.historyEntries, cardID: account.id)
        XCTAssertEqual(rows.first?.amount, -40)
        XCTAssertEqual(rows.first?.currencyCode, "USD")
        XCTAssertEqual(rows.first?.title, AppLocalization.text("Withdrawal"))
        try vm.undoHistoryEntry(id: XCTUnwrap(vm.historyEntries.first?.id))
        XCTAssertEqual(vm.state, state)
    }

    func testCurrencyOverdraftAndInvalidAmountLeaveStateUnchanged() throws {
        var state = makeTestBudgetState()
        let account = FinanceAccountState(kind: .currencySavings, name: "Валюта", iconName: "dollarsign",
            balanceAmount: 100, currencyCode: "USD")
        state.finance.accounts = [account]
        let vm = AppBudgetViewModel(store: BudgetTestStore(state: state))
        for amount in [100.01, 0, -1, Double.nan, Double.infinity] {
            XCTAssertThrowsError(try vm.performFinanceOperation(.withdrawCurrency(accountID: account.id, amount: amount), for: state.period))
            XCTAssertEqual(vm.state, state)
        }
        try vm.performFinanceOperation(.withdrawCurrency(accountID: account.id, amount: 100), for: state.period)
        XCTAssertEqual(vm.state?.finance.accounts.first?.balanceAmount, 0)
    }

    func testCurrencySelectionChangesOnlyLabelAtAnyBalance() throws {
        var state = makeTestBudgetState()
        let account = FinanceAccountState(kind: .currencySavings, name: "Валюта", iconName: "dollarsign",
            balanceAmount: 100, currencyCode: "USD")
        state.finance.accounts = [account]
        let store = BudgetTestStore(state: state)
        let vm = AppBudgetViewModel(store: store)
        try vm.selectAccountCurrency(accountID: account.id, currency: .eur, exchangeRate: 45)
        let updated = try XCTUnwrap(vm.state)
        XCTAssertEqual(updated.finance.accounts.first?.currencyCode, "EUR")
        XCTAssertEqual(updated.finance.accounts.first?.balanceAmount, 100)
        XCTAssertEqual(updated.essentials, state.essentials)
        XCTAssertEqual(updated.wants, state.wants)
        XCTAssertEqual(updated.finance.unallocatedAmount, state.finance.unallocatedAmount)
        XCTAssertEqual(updated.history, state.history)
        XCTAssertEqual(AppBudgetViewModel(store: store).state, updated)

        try vm.performFinanceOperation(.withdrawCurrency(accountID: account.id, amount: 40), for: state.period)
        let rows = CardHistoryService().rows(from: vm.historyEntries, cardID: account.id)
        XCTAssertEqual(rows.first?.currencyCode, "EUR")
        try vm.selectAccountCurrency(accountID: account.id, currency: .gbp, exchangeRate: 50)
        XCTAssertEqual(vm.state?.finance.accounts.first?.balanceAmount, 60)
        try vm.undoHistoryEntry(id: XCTUnwrap(vm.historyEntries.first?.id))
        XCTAssertEqual(vm.state?.finance.accounts.first?.currencyCode, "GBP")
        XCTAssertEqual(vm.state?.finance.accounts.first?.balanceAmount, 100)
        try vm.performFinanceOperation(.depositCurrency(accountID: account.id, amount: 50), for: state.period)
        XCTAssertEqual(vm.state?.finance.accounts.first?.balanceAmount, 150)
        XCTAssertEqual(vm.historyEntries.first?.operation.currencyCode, "GBP")
    }

    private func makeViewModel(
        income: Double,
        categories: [Smart_money.ExpenseCategory]
    ) -> Smart_money.AppBudgetViewModel {
        var state = try! OnboardingBudgetStateFactory().makeUnfundedState(
            settings: BudgetSettings(categories: BudgetSettings.defaultCategories
                .filter { $0.type != .savings }
                .map { category in
                    var updated = category
                    updated.percentage = 0
                    return updated
                } + categories), for: BudgetPeriod(date: Date())
        )
        state.essentials.availableAmount = income
        return AppBudgetViewModel(store: BudgetTestStore(state: state))
    }

    private func allocation(
        in viewModel: Smart_money.AppBudgetViewModel,
        subcategoryID: UUID
    ) throws -> Smart_money.SubcategoryAllocation {
        try XCTUnwrap(
            viewModel.distribution.categoryAllocations
                .flatMap(\.subcategoryAllocations)
                .first(where: { $0.id == subcategoryID })
        )
    }
}
