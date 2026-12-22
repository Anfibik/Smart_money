import XCTest
@testable import Smart_money

@MainActor
final class FinanceEngineTests: XCTestCase {
    private let engine = FinanceEngine()

    func testEmergencyFundThenGoalsThenSavings() throws {
        let goal = account(.goal, weight: 100, target: 100, priority: .high)
        let cushion = account(.emergencyFund, target: 100)
        let savings = account(.savings)
        var state = makeState([goal, cushion, savings], income: 250)
        try engine.distributeAvailableIncome(in: &state)
        XCTAssertEqual(state.finance.accounts.map(\.balanceAmount), [100, 100, 50])
    }

    func testGoalsReceiveEqualSharesRegardlessOfLegacyWeights() throws {
        var state = makeState([
            account(.goal, weight: 90, target: 1_000),
            account(.goal, weight: 10, target: 1_000)
        ], income: 100)
        try engine.distributeAvailableIncome(in: &state)
        XCTAssertEqual(state.finance.accounts.map(\.balanceAmount), [50, 50])
    }

    func testFullTargetsSendEntireRemainderToExpenseCategories() throws {
        var state = makeState([
            account(.emergencyFund, target: 100, balance: 100),
            account(.goal, weight: 100, target: 50, balance: 50)
        ], income: 100)
        let result = try engine.distributeAvailableIncome(in: &state)
        XCTAssertEqual(result.essentialsAmount, 80)
        XCTAssertEqual(result.wantsAmount, 20)
        XCTAssertEqual(state.finance.accounts.map(\.balanceAmount), [100, 50])
        XCTAssertEqual(state.domesticRemainingAmount, 250)
        XCTAssertEqual(state.finance.unallocatedAmount, 0)
    }

    func testSavingsReceivesFinancialRemainderWithoutCategorySpillover() throws {
        var state = makeState([
            account(.emergencyFund, target: 100, balance: 100),
            account(.goal, target: 50, balance: 50),
            account(.savings)
        ], income: 100)
        try engine.distributeAvailableIncome(in: &state)
        XCTAssertEqual(state.finance.accounts.last?.balanceAmount, 100)
        XCTAssertEqual(state.essentials.availableAmount, 0)
        XCTAssertEqual(state.wants.availableAmount, 0)
    }

    func testRemainderQueueFillsCushionThenSelectedGoalThenCategories() throws {
        var state = makeState([
            account(.emergencyFund, target: 100, balance: 20),
            account(.goal, target: 50, balance: 10)
        ], income: 200)
        try engine.distributeRemainder(in: &state)
        XCTAssertEqual(state.finance.accounts.map(\.balanceAmount), [100, 50])
        XCTAssertEqual(state.essentials.availableAmount, 64)
        XCTAssertEqual(state.wants.availableAmount, 16)
        XCTAssertEqual(state.finance.unallocatedAmount, 0)
    }

    func testMissingGoalSkipsDirectlyToCategoriesAndCurrencyIsNotFunded() throws {
        var state = makeState([
            account(.emergencyFund, target: 100, balance: 100),
            account(.currencySavings, balance: 500)
        ], income: 100)
        try engine.distributeRemainder(in: &state)
        XCTAssertEqual(state.essentials.availableAmount, 80)
        XCTAssertEqual(state.wants.availableAmount, 20)
        XCTAssertEqual(state.finance.accounts.last?.balanceAmount, 500)
        XCTAssertEqual(state.domesticRemainingAmount, 200)
    }

    func testCentsAreFullyDistributedAndInvalidRatioIsAtomic() throws {
        for amount in [0.01, 0.02, 0.03, 1.01, 123.47] {
            var state = makeState([], income: amount)
            try engine.distributeRemainder(in: &state)
            XCTAssertEqual(state.domesticRemainingAmount, amount, accuracy: 0.0001)
            XCTAssertEqual(state.finance.unallocatedAmount, 0)
        }
        var state = makeState([], income: 100)
        state.essentials.allocationPercentage = 0
        state.wants.allocationPercentage = 0
        let before = state
        XCTAssertThrowsError(try engine.distributeRemainder(in: &state))
        XCTAssertEqual(state, before)
    }

    func testManualRedistributionDoesNotRefillSourceAccount() throws {
        let goal = account(.goal, target: 100, balance: 100)
        var state = makeState([goal])
        try engine.perform(.redistribute(accountID: goal.id, amount: 50), in: &state)
        XCTAssertEqual(state.finance.accounts[0].balanceAmount, 50)
        XCTAssertEqual(state.essentials.availableAmount, 40)
        XCTAssertEqual(state.wants.availableAmount, 10)
        let before = state
        XCTAssertThrowsError(try engine.perform(.redistribute(accountID: goal.id, amount: 51), in: &state))
        XCTAssertEqual(state, before)
    }

    func testCurrencyDepositAndSalePreserveSeparateUnits() throws {
        let currency = account(.currencySavings)
        var state = makeState([currency])
        XCTAssertThrowsError(try engine.perform(.depositCurrency(accountID: currency.id, amount: 250), in: &state))
        state.finance.accounts[0].exchangeRate = 42
        try engine.perform(.depositCurrency(accountID: currency.id, amount: 250), in: &state)
        XCTAssertEqual(state.domesticRemainingAmount, 0)
        XCTAssertEqual(state.periodIncomeAmount, 0)
        let sale = try engine.perform(.sellCurrency(accountID: currency.id, amount: 10, exchangeRate: 42.123), in: &state)
        XCTAssertEqual(sale.distributedAmount, 421.23)
        XCTAssertEqual(state.finance.accounts[0].balanceAmount, 240)
        XCTAssertEqual(state.domesticRemainingAmount, 421.23, accuracy: 0.0001)
        XCTAssertEqual(state.finance.unallocatedAmount, 0)
        let before = state
        XCTAssertThrowsError(try engine.perform(.sellCurrency(accountID: currency.id, amount: 241, exchangeRate: 42), in: &state))
        XCTAssertThrowsError(try engine.perform(.sellCurrency(accountID: currency.id, amount: 1, exchangeRate: -1), in: &state))
        XCTAssertEqual(state, before)
    }

    func testManualDepositsToDomesticFinanceCardsCountAsMonthlyIncome() throws {
        let cushion = account(.emergencyFund, target: 1_000)
        let goal = account(.goal, target: 1_000)
        let savings = account(.savings)
        var state = makeState([cushion, goal, savings])

        try engine.perform(
            .depositEmergencyFund(accountID: cushion.id, amount: 10),
            in: &state
        )
        try engine.perform(
            .depositGoal(accountID: goal.id, amount: 20),
            in: &state
        )
        try engine.perform(
            .depositSavings(accountID: savings.id, amount: 30),
            in: &state
        )

        XCTAssertEqual(state.periodIncomeAmount, 60)
        XCTAssertEqual(state.finance.accounts.map(\.balanceAmount), [10, 20, 30])
        XCTAssertEqual(state.domesticRemainingAmount, 60)
    }

    func testIncomeFillsGoalsEquallyThenSendsEveryRemainderToSavings() throws {
        let cushion = account(.emergencyFund, target: 100, balance: 100)
        let firstGoal = account(.goal, target: 50)
        let secondGoal = account(.goal, target: 100)
        let savings = account(.savings, balance: 10)
        var state = makeState([cushion, firstGoal, secondGoal, savings], income: 200)

        try engine.distributeAvailableIncome(in: &state)

        XCTAssertEqual(state.finance.accounts.map(\.balanceAmount), [100, 50, 100, 60])
        XCTAssertEqual(state.finance.unallocatedAmount, 0)
        XCTAssertEqual(state.essentials.availableAmount, 0)
        XCTAssertEqual(state.wants.availableAmount, 0)
    }

    func testGoalDepositHonorsTargetAtomicallyAndWithdrawalHasBothDestinations() throws {
        let goal = account(.goal, target: 100, balance: 40)
        let savings = account(.savings, balance: 10)
        var state = makeState([goal, savings])

        try engine.perform(.depositGoal(accountID: goal.id, amount: 60), in: &state)
        let completed = state
        XCTAssertThrowsError(try engine.perform(.depositGoal(accountID: goal.id, amount: 0.01), in: &state)) {
            XCTAssertEqual($0 as? FinanceEngineError, .targetExceeded)
        }
        XCTAssertEqual(state, completed)

        try engine.perform(.withdrawGoal(accountID: goal.id, amount: 20, destination: .savings), in: &state)
        XCTAssertEqual(state.finance.accounts.map(\.balanceAmount), [80, 30])
        try engine.perform(.withdrawGoal(accountID: goal.id, amount: 50, destination: .expenseCategories), in: &state)
        XCTAssertEqual(state.finance.accounts[0].balanceAmount, 30)
        XCTAssertEqual(state.essentials.availableAmount, 40)
        XCTAssertEqual(state.wants.availableAmount, 10)
    }

    func testCompletingGoalEarlyRemovesOnlyGoalAndConsumesItsBalance() throws {
        let goal = account(.goal, target: 100, balance: 40)
        let savings = account(.savings, balance: 10)
        var state = makeState([goal, savings])
        let totalBefore = state.domesticRemainingAmount

        let completed = try engine.completeGoal(accountID: goal.id, in: &state)

        XCTAssertEqual(completed, goal)
        XCTAssertEqual(state.finance.accounts, [savings])
        XCTAssertEqual(state.domesticRemainingAmount, totalBefore - goal.balanceAmount)
        XCTAssertTrue(state.hasValidInvariants)
    }

    func testFinanceTransferReducesNegativeExpenseCategoryBalances() throws {
        let goal = account(.goal, target: 100, balance: 100)
        var state = makeState([goal])
        state.essentials.availableAmount = -100
        state.wants.availableAmount = -25

        try engine.perform(
            .withdrawGoal(
                accountID: goal.id,
                amount: 100,
                destination: .expenseCategories
            ),
            in: &state
        )

        XCTAssertEqual(state.finance.accounts[0].balanceAmount, 0)
        XCTAssertEqual(state.essentials.availableAmount, -20)
        XCTAssertEqual(state.wants.availableAmount, -5)
        XCTAssertEqual(state.domesticRemainingAmount, -25)
        XCTAssertTrue(state.hasValidInvariants)
    }

    func testSavingsWithdrawalCanPayOneCardOrFundExpenseCategories() throws {
        let savings = account(.savings, balance: 100)
        var state = makeState([savings])

        let target = SavingsWithdrawalDestination.expense(category: .essentials, cardID: state.essentials.cards[0].id)
        try engine.perform(.withdrawSavings(accountID: savings.id, amount: 25, destination: target), in: &state)
        XCTAssertEqual(state.essentials.cards[0].periodSpentAmount, 25)
        XCTAssertEqual(state.finance.accounts[0].balanceAmount, 75)
        XCTAssertEqual(state.essentials.availableAmount, 0)
        XCTAssertEqual(state.wants.availableAmount, 0)

        try engine.perform(.withdrawSavings(accountID: savings.id, amount: 25, destination: .expenseCategories), in: &state)
        XCTAssertEqual(state.finance.accounts[0].balanceAmount, 50)
        XCTAssertEqual(state.essentials.availableAmount, 20)
        XCTAssertEqual(state.wants.availableAmount, 5)
        let before = state
        XCTAssertThrowsError(try engine.perform(.withdrawSavings(accountID: savings.id, amount: 51, destination: target), in: &state))
        XCTAssertEqual(state, before)
    }

    func testSavingsExpensePreservesDebtAndDoesNotUseOtherFunding() throws {
        let savings = account(.savings, balance: 100.53)
        var state = makeState([savings, account(.emergencyFund, target: 500, balance: 200)])
        state.essentials.availableAmount = -50
        state.essentials.periodCoverageAmount = 100
        state.essentials.cards[0].periodSpentAmount = 300
        let before = state
        let target = SavingsWithdrawalDestination.expense(category: .essentials, cardID: state.essentials.cards[0].id)
        try engine.perform(.withdrawSavings(accountID: savings.id, amount: 100.53, destination: target), in: &state)
        XCTAssertEqual(state.essentials.remainingAmount, -150)
        XCTAssertEqual(state.essentials.availableAmount, -50)
        XCTAssertEqual(state.essentials.periodSpentAmount, 400.53)
        XCTAssertEqual(state.finance.accounts[0].balanceAmount, 0)
        XCTAssertEqual(state.finance.accounts[1], before.finance.accounts[1])
        XCTAssertEqual(state.wants, before.wants)
    }

    func testSavingsExpenseRejectsHiddenArchivedAndWrongCategoryCards() {
        let savings = account(.savings, balance: 100)
        var state = makeState([savings])
        let hidden = ExpenseCardState(kind: .custom, name: "Hidden", iconName: "book", isVisible: false)
        var archived = ExpenseCardState(kind: .custom, name: "Archived", iconName: "pencil", isVisible: false)
        archived.isArchived = true
        state.wants.cards = [hidden, archived]
        let before = state
        for id in [hidden.id, archived.id, state.essentials.cards[0].id, UUID()] {
            XCTAssertThrowsError(try engine.perform(.withdrawSavings(accountID: savings.id, amount: 30,
                destination: .expense(category: .wants, cardID: id)), in: &state))
            XCTAssertEqual(state, before)
        }
    }

    func testSavingsWithdrawalToFinanceMovesOnlyAmountOtherCardsCanAccept() throws {
        let cushion = account(.emergencyFund, target: 50, balance: 40)
        let goal = account(.goal, target: 20, balance: 20)
        let currency = account(.currencySavings, balance: 500)
        let savings = account(.savings, balance: 100)
        var state = makeState([cushion, goal, currency, savings])

        let result = try engine.perform(
            .withdrawSavings(accountID: savings.id, amount: 50, destination: .financeAccounts),
            in: &state
        )

        XCTAssertEqual(state.finance.accounts.map(\.balanceAmount), [50, 20, 500, 90])
        XCTAssertEqual(result.accountAmount, -10)
        XCTAssertEqual(result.distributedAmount, 10)
        XCTAssertEqual(state.finance.unallocatedAmount, 0)

        let unchanged = state
        let second = try engine.perform(
            .withdrawSavings(accountID: savings.id, amount: 50, destination: .financeAccounts),
            in: &state
        )
        XCTAssertEqual(second.accountAmount, 0)
        XCTAssertEqual(second.distributedAmount, 0)
        XCTAssertEqual(state, unchanged)
    }

    private func account(_ kind: FinanceAccountKind, weight: Double = 0, minimum: Double = 0,
                         target: Double? = nil, priority: FinanceFundingPriority = .medium,
                         balance: Double = 0) -> FinanceAccountState {
        FinanceAccountState(kind: kind, name: kind.rawValue, iconName: "banknote",
            balanceAmount: balance, targetAmount: target,
            fundingRule: FinanceFundingRule(weight: weight, minimumBalance: minimum, priority: priority))
    }

    private func makeState(_ accounts: [FinanceAccountState], income: Double = 0) -> AppBudgetState {
        var state = makeTestBudgetState()
        state.essentials.allocationPercentage = 60
        state.wants.allocationPercentage = 15
        state.finance = FinanceBudgetState(allocationPercentage: 25, unallocatedAmount: income, accounts: accounts)
        return state
    }
}
