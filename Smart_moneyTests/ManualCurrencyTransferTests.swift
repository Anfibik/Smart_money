import XCTest
@testable import Smart_money

@MainActor
final class ManualCurrencyTransferTests: XCTestCase {
    func testForeignCurrencyCatalogContainsSupportedCommonCurrencies() {
        XCTAssertEqual(
            Smart_money.ForeignCurrencyType.allCases.map(\.rawValue),
            ["USD", "EUR", "GBP", "CHF", "PLN", "CAD", "JPY", "CNY", "RUB"]
        )
        XCTAssertEqual(Smart_money.AppCurrencyFormatter.symbol(for: "GBP"), "£")
        XCTAssertEqual(Smart_money.AppCurrencyFormatter.symbol(for: "PLN"), "zł")
        XCTAssertEqual(Smart_money.AppCurrencyFormatter.symbol(for: "RUB"), "₽")
        XCTAssertEqual(
            Smart_money.AppCurrencyFormatter.string(3_925, currencyCode: "CAD"),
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
            percentage: 0,
            fundingMode: .manualOnly,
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
            percentage: 100,
            priority: Smart_money.SubcategoryPriorityLevel.medium.rawValue
        )
        let currencyCard = Smart_money.Subcategory(
            id: currencyCardID,
            name: "Валюта",
            isSystem: true,
            systemKey: .currency,
            percentage: 0,
            fundingMode: .manualOnly,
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
        try viewModel.performFinanceOperation(.depositCurrency(accountID: currencyCardID, amount: 100), for: BudgetPeriod(date: Date()))
        let historyCountBeforeExpense = viewModel.historyEvents.count

        XCTAssertNil(viewModel.expenseFundingPreview(categoryType: .savings,
            subcategoryID: goalCardID, amount: 50))

        viewModel.addExpense(
            categoryType: .savings,
            subcategoryID: goalCardID,
            amount: 50,
            fundingStrategy: .categoryFirst
        )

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
        XCTAssertEqual(rows.first?.title, "Извлечение")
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
        try vm.selectAccountCurrency(accountID: account.id, currency: .eur)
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
        try vm.selectAccountCurrency(accountID: account.id, currency: .gbp)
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
