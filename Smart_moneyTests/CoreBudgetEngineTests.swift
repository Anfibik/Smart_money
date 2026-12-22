import XCTest
@testable import Smart_money

@MainActor
final class CoreBudgetEngineTests: XCTestCase {
    private let engine = Smart_money.CoreBudgetEngine()
    private let september = Smart_money.BudgetPeriod(year: 2026, month: 9)

    func testIncomeCreditsEntireEssentialsPool() throws {
        var fixture = makeState(initialAdditionalPool: 0)

        let result = try engine.distributeIncome(
            120_000,
            for: september,
            in: &fixture.state
        )

        XCTAssertEqual(result.essentialsAmount, 72_000)
        XCTAssertEqual(result.wantsAmount, 18_000)
        XCTAssertEqual(result.financeAmount, 30_000)
        XCTAssertEqual(result.totalDistributedAmount, 120_000)
        XCTAssertEqual(fixture.state.essentials.availableAmount, 72_000)
        XCTAssertEqual(fixture.state.wants.availableAmount, 18_000)
        XCTAssertEqual(fixture.state.finance.unallocatedAmount, 30_000)
        XCTAssertEqual(fixture.state.domesticRemainingAmount, 120_000)
    }

    func testDomesticBalanceTracksIncomeAndExpense() throws {
        var fixture = makeState(
            essentialsAvailable: 10_000,
            wantsAvailable: 5_000,
            financeAvailable: 2_000
        )

        XCTAssertEqual(fixture.state.domesticRemainingAmount, 17_000)

        _ = try engine.distributeIncome(
            1_000,
            for: september,
            in: &fixture.state
        )
        XCTAssertEqual(fixture.state.domesticRemainingAmount, 18_000)

        _ = try engine.registerExpense(
            category: .wants,
            cardID: fixture.shoppingID,
            amount: 750,
            for: september,
            in: &fixture.state
        )
        XCTAssertEqual(fixture.state.domesticRemainingAmount, 17_250)
    }

    func testHousingExpenseUsesOnlySharedPool() throws {
        var fixture = makeState(
            essentialsAvailable: 20_000,
            initialAdditionalPool: 35_000
        )

        let result = try engine.registerExpense(
            category: .essentials,
            cardID: fixture.housingID,
            amount: 40_000,
            for: september,
            in: &fixture.state
        )

        XCTAssertEqual(result.categoryPoolAmount, 40_000)
        XCTAssertEqual(fixture.state.essentials.availableAmount, 15_000)
        XCTAssertEqual(fixture.state.essentials.periodSpentAmount, 40_000)
    }

    func testExpenseKeepsVisibleOverrunAndUsesOtherCategoryCash() throws {
        var fixture = makeState(
            essentialsAvailable: 5_000,
            initialAdditionalPool: 35_000,
            otherCategoryMoney: 100_000
        )

        let result = try engine.registerExpense(
            category: .essentials,
            cardID: fixture.foodID,
            amount: 40_001,
            for: september,
            in: &fixture.state
        )

        XCTAssertEqual(result.categoryPoolAmount, 40_001)
        XCTAssertEqual(fixture.state.essentials.availableAmount, 0)
        XCTAssertEqual(fixture.state.essentials.remainingAmount, -1)
        XCTAssertEqual(fixture.state.essentials.periodCoverageAmount, 1)
        XCTAssertEqual(fixture.state.wants.availableAmount, 99_999)
        XCTAssertEqual(fixture.state.essentials.periodSpentAmount, 40_001)
        XCTAssertEqual(fixture.state.domesticRemainingAmount, 99_999)
        XCTAssertTrue(fixture.state.hasValidInvariants)
    }

    func testIncomePartiallyCoversNegativeCategoryBalance() throws {
        var fixture = makeState(essentialsAvailable: -1_000)

        _ = try engine.distributeIncome(
            1_000,
            for: september,
            in: &fixture.state
        )

        XCTAssertEqual(fixture.state.essentials.availableAmount, -400)
        XCTAssertEqual(fixture.state.wants.availableAmount, 150)
        XCTAssertEqual(fixture.state.finance.unallocatedAmount, 250)
        XCTAssertEqual(fixture.state.domesticRemainingAmount, 0)
    }

    func testExpenseIsRecordedOnlyOnSelectedCard() throws {
        var fixture = makeState(wantsAvailable: 12_000)

        let result = try engine.registerExpense(
            category: .wants,
            cardID: fixture.shoppingID,
            amount: 2_500,
            for: september,
            in: &fixture.state
        )

        XCTAssertEqual(result.categoryPoolAmount, 2_500)
        XCTAssertEqual(fixture.state.wants.availableAmount, 9_500)
        XCTAssertEqual(
            fixture.state.wants.cards.first { $0.id == fixture.shoppingID }?
                .periodSpentAmount,
            2_500
        )
        XCTAssertEqual(fixture.state.essentials.periodSpentAmount, 0)
    }

    func testNextIncomeCreditsPoolWithoutReservingHousing() throws {
        var fixture = makeState(
            essentialsAvailable: 10_000,
            initialAdditionalPool: 35_000
        )
        _ = try engine.registerExpense(
            category: .essentials,
            cardID: fixture.housingID,
            amount: 20_000,
            for: september,
            in: &fixture.state
        )

        _ = try engine.distributeIncome(
            100_000,
            for: september,
            in: &fixture.state
        )

        XCTAssertEqual(fixture.state.essentials.availableAmount, 85_000)
        XCTAssertEqual(fixture.state.essentials.periodSpentAmount, 20_000)
    }

    func testUnallocatedIncomePercentageIsPassedToFinanceForFinalDistribution() throws {
        var fixture = makeState(
            initialAdditionalPool: 35_000,
            essentialsPercentage: 50,
            wantsPercentage: 10,
            financePercentage: 20
        )

        let result = try engine.distributeIncome(
            10_000,
            for: september,
            in: &fixture.state
        )

        XCTAssertEqual(result.essentialsAmount, 5_000)
        XCTAssertEqual(result.wantsAmount, 1_000)
        XCTAssertEqual(result.financeAmount, 4_000)
        XCTAssertEqual(result.totalDistributedAmount, 10_000)
    }

    func testDistributionConservesEveryCentWithoutSequentialRoundingBias() throws {
        var fixture = makeState(
            initialAdditionalPool: 35_000,
            essentialsPercentage: 50,
            wantsPercentage: 25,
            financePercentage: 25
        )

        let result = try engine.distributeIncome(
            0.03,
            for: september,
            in: &fixture.state
        )

        XCTAssertEqual(result.essentialsAmount, 0.01)
        XCTAssertEqual(result.wantsAmount, 0.01)
        XCTAssertEqual(result.financeAmount, 0.01)
        XCTAssertEqual(result.totalDistributedAmount, 0.03, accuracy: 0.000_001)
    }

    func testAllocationAboveOneHundredPercentIsRejectedAtomically() {
        var fixture = makeState(
            essentialsPercentage: 60,
            wantsPercentage: 30,
            financePercentage: 20
        )
        let originalState = fixture.state

        XCTAssertThrowsError(
            try engine.distributeIncome(
                10_000,
                for: september,
                in: &fixture.state
            )
        ) { error in
            XCTAssertEqual(
                error as? Smart_money.CoreBudgetEngineError,
                .invalidCategoryAllocation(totalPercentage: 110)
            )
        }
        XCTAssertEqual(fixture.state, originalState)
    }

    func testMonthRolloverResetsCountersButPreservesMoney() throws {
        var fixture = makeState(
            essentialsAvailable: 20_000,
            wantsAvailable: 10_000,
            initialAdditionalPool: 35_000,
            financeAvailable: 8_000,
            otherCategoryMoney: 4_000
        )
        _ = try engine.registerExpense(
            category: .essentials,
            cardID: fixture.foodID,
            amount: 3_000,
            for: september,
            in: &fixture.state
        )
        _ = try engine.distributeIncome(
            10_000,
            for: september,
            in: &fixture.state
        )
        let remainingBeforeRollover = fixture.state.domesticRemainingAmount
        let essentialsBeforeRollover = fixture.state.essentials.availableAmount
        let wantsBeforeRollover = fixture.state.wants.availableAmount

        XCTAssertTrue(engine.rolloverIfNeeded(
            to: Smart_money.BudgetPeriod(year: 2026, month: 10),
            in: &fixture.state
        ))

        XCTAssertEqual(fixture.state.periodIncomeAmount, 0)
        XCTAssertEqual(
            fixture.state.periodOpeningAmount,
            remainingBeforeRollover
        )
        XCTAssertEqual(fixture.state.essentials.periodIncomeAmount, 0)
        XCTAssertEqual(fixture.state.wants.periodIncomeAmount, 0)
        XCTAssertEqual(
            fixture.state.essentials.periodOpeningAmount,
            essentialsBeforeRollover
        )
        XCTAssertEqual(
            fixture.state.wants.periodOpeningAmount,
            wantsBeforeRollover
        )
        XCTAssertEqual(fixture.state.periodSpentAmount, 0)
        XCTAssertEqual(fixture.state.domesticRemainingAmount, remainingBeforeRollover)

        let snapshot = try XCTUnwrap(fixture.state.monthlySnapshots.first)
        XCTAssertEqual(snapshot.period, september)
        XCTAssertEqual(snapshot.openingAmount, 0)
        XCTAssertEqual(snapshot.incomeAmount, 10_000)
        XCTAssertEqual(snapshot.expenseAmount, 3_000)
        XCTAssertEqual(snapshot.closingAmount, remainingBeforeRollover)
    }

    func testMonthRolloverArchivesSkippedMonthsWithCarriedBalance() throws {
        var fixture = makeState(
            essentialsAvailable: 20_000,
            wantsAvailable: 10_000,
            financeAvailable: 8_000
        )
        let closingAmount = fixture.state.domesticRemainingAmount

        XCTAssertTrue(engine.rolloverIfNeeded(
            to: Smart_money.BudgetPeriod(year: 2026, month: 12),
            in: &fixture.state
        ))

        XCTAssertEqual(
            fixture.state.monthlySnapshots.map(\.period),
            [
                september,
                Smart_money.BudgetPeriod(year: 2026, month: 10),
                Smart_money.BudgetPeriod(year: 2026, month: 11)
            ]
        )
        for snapshot in fixture.state.monthlySnapshots.dropFirst() {
            XCTAssertEqual(snapshot.openingAmount, closingAmount)
            XCTAssertEqual(snapshot.incomeAmount, 0)
            XCTAssertEqual(snapshot.expenseAmount, 0)
            XCTAssertEqual(snapshot.closingAmount, closingAmount)
        }
    }

    func testFoodCanSpendEntirePoolIncludingHousingHint() throws {
        var fixture = makeState(essentialsAvailable: 55_000)
        try engine.registerExpense(category: .essentials, cardID: fixture.foodID,
                                   amount: 55_000, for: september, in: &fixture.state)
        XCTAssertEqual(fixture.state.essentials.availableAmount, 0)
        XCTAssertEqual(fixture.state.essentials.housingPlannedAmount, 35_000)
        XCTAssertEqual(fixture.state.essentials.periodSpentAmount, 55_000)
    }

    private func makeState(
        // Параметры задают один общий остаток, независимо от ориентира жилья.
        essentialsAvailable: Double = 0,
        wantsAvailable: Double = 0,
        initialAdditionalPool: Double = 0,
        financeAvailable: Double = 0,
        otherCategoryMoney: Double = 0,
        essentialsPercentage: Double = 60,
        wantsPercentage: Double = 15,
        financePercentage: Double = 25
    ) -> Fixture {
        let housing = Smart_money.ExpenseCardState(
            kind: .housing,
            name: "Проживание",
            iconName: "house.fill"
        )
        let food = Smart_money.ExpenseCardState(
            kind: .food,
            name: "Питание",
            iconName: "fork.knife"
        )
        let shopping = Smart_money.ExpenseCardState(
            kind: .shopping,
            name: "Шопинг",
            iconName: "cart.fill"
        )
        let remainingEssentials = Smart_money.ExpenseCardKind.essentialsCatalog
            .dropFirst(2)
            .map {
                Smart_money.ExpenseCardState(
                    kind: $0,
                    name: $0.rawValue,
                    iconName: "circle.fill"
                )
            }
        let state = Smart_money.AppBudgetState(
            currencyCode: "UAH",
            period: september,
            essentials: Smart_money.SharedCategoryBudgetState(
                kind: .essentials,
                allocationPercentage: essentialsPercentage,
                availableAmount: essentialsAvailable + initialAdditionalPool,
                cards: [housing, food] + remainingEssentials,
                housingPlannedAmount: 35_000
            ),
            wants: Smart_money.SharedCategoryBudgetState(
                kind: .wants,
                allocationPercentage: wantsPercentage,
                availableAmount: wantsAvailable + otherCategoryMoney,
                cards: [shopping]
            ),
            finance: Smart_money.FinanceBudgetState(
                allocationPercentage: financePercentage,
                unallocatedAmount: financeAvailable
            )
        )
        return Fixture(
            state: state,
            housingID: housing.id,
            foodID: food.id,
            shoppingID: shopping.id
        )
    }
}

private struct Fixture {
    var state: Smart_money.AppBudgetState
    let housingID: UUID
    let foodID: UUID
    let shoppingID: UUID
}

@MainActor
final class AutomaticOverrunCoverageTests: XCTestCase {
    private let engine = CoreBudgetEngine()

    func testScreenshotScenarioKeepsBothOriginalBudgetsRegardlessOfExpenseOrder() throws {
        for essentialsFirst in [false, true] {
            let initial = fixture(essentials: 50_000, wants: 18_000, savings: 10_000, emergency: 222_000)
            let model = AppBudgetViewModel(store: BudgetTestStore(state: initial))
            let operations: [(SharedExpenseCategoryKind, Double)] = essentialsFirst
                ? [(.essentials, 23_000), (.wants, 30_000)] : [(.wants, 30_000), (.essentials, 23_000)]
            for (category, amount) in operations {
                let id = category == .essentials ? initial.essentials.cards[0].id : initial.wants.cards[0].id
                try model.registerExpense(category: category, cardID: id, amount: amount, for: initial.period)
            }
            let state = try XCTUnwrap(model.state)
            let essentials = try XCTUnwrap(model.distribution.categoryAllocations.first { $0.type == .essentials })
            let wants = try XCTUnwrap(model.distribution.categoryAllocations.first { $0.type == .wants })
            XCTAssertEqual(essentials.allocatedAmount, 50_000)
            XCTAssertEqual(essentials.remainingAmount, 25_000)
            XCTAssertEqual(essentials.monthlyExpenseAmount, 23_000)
            XCTAssertEqual(wants.allocatedAmount, 18_000)
            XCTAssertEqual(wants.remainingAmount, -12_000)
            XCTAssertEqual(wants.monthlyExpenseAmount, 30_000)
            XCTAssertEqual(state.wants.availableAmount, 0)
            XCTAssertEqual(state.periodSpentAmount, 53_000)
            XCTAssertEqual(state.domesticRemainingAmount, 247_000)
            XCTAssertEqual(state.finance.accounts[0].balanceAmount, 222_000)
            XCTAssertEqual(state.finance.accounts.last?.balanceAmount, 0)
            XCTAssertEqual(state.history.count, 2)
            let snapshot = try JSONEncoder().encode(state)
            let reloaded = try JSONDecoder().decode(AppBudgetState.self, from: snapshot)
            XCTAssertEqual(reloaded.periodCategoryBudgetAmounts, [.essentials: 50_000, .wants: 18_000])
            XCTAssertEqual(reloaded, state, "Rebuilding displayed budgets must not change the saved money")
        }
    }

    func testWantsBudgetAlsoStaysUnchangedWhenItFundsEssentials() throws {
        let initial = fixture(essentials: 500, wants: 2_000)
        let model = AppBudgetViewModel(store: BudgetTestStore(state: initial))
        try model.registerExpense(category: .essentials, cardID: initial.essentials.cards[0].id,
            amount: 1_000, for: initial.period)
        let wants = try XCTUnwrap(model.distribution.categoryAllocations.first { $0.type == .wants })
        XCTAssertEqual(wants.allocatedAmount, 2_000)
        XCTAssertEqual(wants.remainingAmount, 1_500)
        XCTAssertEqual(wants.monthlyExpenseAmount, 0)
    }

    func testDonorBudgetReflectsOnlyNewIncomeAndCarriesOnlyActualCash() throws {
        let initial = fixture()
        let model = AppBudgetViewModel(store: BudgetTestStore(state: initial))
        try model.registerExpense(category: .wants, cardID: initial.wants.cards[0].id,
            amount: 1_000, for: initial.period)
        XCTAssertEqual(model.state?.periodCategoryBudgetAmounts[.essentials], 2_000)
        let result = try model.addIncome(1_000, for: initial.period)
        var state = try XCTUnwrap(model.state)
        XCTAssertEqual(result.categories.essentialsAmount, 550)
        XCTAssertEqual(state.periodCategoryBudgetAmounts[.essentials], 2_550)
        XCTAssertEqual(state.essentials.availableAmount, 2_050)
        let total = state.domesticRemainingAmount
        let next = state.period.month == 12 ? BudgetPeriod(year: state.period.year + 1, month: 1)
            : BudgetPeriod(year: state.period.year, month: state.period.month + 1)
        engine.rolloverIfNeeded(to: next, in: &state)
        XCTAssertEqual(state.periodCategoryBudgetAmounts[.essentials], 2_050)
        XCTAssertEqual(state.periodCategoryBudgetAmounts[.wants], 200)
        XCTAssertEqual(state.domesticRemainingAmount, total)
    }

    func testUndoRemovesOutgoingCoverageFromBudgetCalculationWithoutChangingItsOriginalAmount() throws {
        let initial = fixture()
        let model = AppBudgetViewModel(store: BudgetTestStore(state: initial))
        let now = Date()
        try model.registerExpense(category: .wants, cardID: initial.wants.cards[0].id,
            amount: 1_000, for: initial.period, createdAt: now)
        XCTAssertEqual(model.state?.periodCategoryBudgetAmounts[.essentials], 2_000)
        XCTAssertEqual(model.state?.essentials.availableAmount, 1_500)
        try model.undoHistoryEntry(id: try XCTUnwrap(model.state?.history.last?.id), now: now)
        XCTAssertEqual(model.state, initial)
        XCTAssertEqual(model.state?.periodCategoryBudgetAmounts[.essentials], 2_000)
    }

    func testBudgetCorrectionUsesTransactionPeriodEvenIfTimestampHasAnotherMonth() throws {
        var initial = fixture()
        initial.period = BudgetPeriod(year: 2026, month: 9)
        let model = AppBudgetViewModel(store: BudgetTestStore(state: initial))
        let timestamp = Calendar.current.date(from: DateComponents(year: 2026, month: 10, day: 1))!
        try model.registerExpense(category: .wants, cardID: initial.wants.cards[0].id,
            amount: 1_000, for: initial.period, createdAt: timestamp)
        XCTAssertEqual(model.state?.periodCategoryBudgetAmounts[.essentials], 2_000)
    }

    private func fixture(essentials: Double = 2_000, wants: Double = 500,
                         savings: Double = 0, goals: [Double] = [], emergency: Double = 0) -> AppBudgetState {
        var state = makeTestBudgetState()
        state.essentials.availableAmount = essentials
        state.wants.availableAmount = wants
        state.wants.cards = [ExpenseCardState(kind: .shopping, name: "Shopping", iconName: "cart")]
        state.finance.accounts = [FinanceAccountState(kind: .emergencyFund, name: "Emergency", iconName: "shield",
            balanceAmount: emergency, targetAmount: 10_000)]
        state.finance.accounts += goals.enumerated().map {
            FinanceAccountState(kind: .goal, name: "Goal \($0.offset)", iconName: "target",
                balanceAmount: $0.element, targetAmount: 10_000)
        }
        state.finance.accounts.append(FinanceAccountState(kind: .savings, name: "Savings", iconName: "banknote", balanceAmount: savings))
        state.periodOpeningAmount = state.domesticRemainingAmount
        return state
    }

    private func spend(_ amount: Double, in state: inout AppBudgetState,
                       category: SharedExpenseCategoryKind = .wants) throws {
        let id = category == .wants ? state.wants.cards[0].id : state.essentials.cards[0].id
        try engine.registerExpense(category: category, cardID: id, amount: amount, for: state.period, in: &state)
    }

    func testOtherCategoryFundsShortfallWithoutIncreasingBudgetOrErasingVisibleOverrun() throws {
        var state = fixture()
        let total = state.domesticRemainingAmount
        try spend(1_000, in: &state)
        XCTAssertEqual(state.wants.remainingAmount, -500)
        XCTAssertEqual(state.wants.availableAmount, 0)
        XCTAssertEqual(state.wants.periodCoverageAmount, 500)
        XCTAssertEqual(state.wants.periodTrackedAmount, 500)
        XCTAssertEqual(state.essentials.remainingAmount, 1_500)
        XCTAssertEqual(state.periodSpentAmount, 1_000)
        XCTAssertEqual(state.periodIncomeAmount, 0)
        XCTAssertEqual(state.domesticRemainingAmount, total - 1_000)
        let category = try XCTUnwrap(AppBudgetPresentationAdapter.distribution(from: state)
            .categoryAllocations.first { $0.type == .wants })
        XCTAssertEqual(category.allocatedAmount, 500)
        XCTAssertEqual(category.remainingAmount, -500)
        XCTAssertEqual(category.monthlyExpenseAmount, 1_000)
    }

    func testFundingUsesSavingsOtherCategoryGoalsAndEmergencyFundInOrder() throws {
        var state = fixture(essentials: 300, savings: 200, goals: [400, 500], emergency: 600)
        let total = state.domesticRemainingAmount
        try spend(2_000, in: &state)
        XCTAssertEqual(state.wants.availableAmount, 0)
        XCTAssertEqual(state.wants.remainingAmount, -1_500)
        XCTAssertEqual(state.wants.periodTrackedAmount, 500)
        XCTAssertEqual(state.essentials.availableAmount, 0)
        // Stored account order deliberately differs from withdrawal priority.
        XCTAssertEqual(state.finance.accounts.map(\.balanceAmount), [500, 0, 0, 0])
        XCTAssertEqual(state.finance.accounts.count, 4)
        XCTAssertEqual(state.domesticRemainingAmount, total - 2_000)
    }

    func testFundingStopsAsSoonAsEachPriorityCanCoverTheExpense() throws {
        let expected: [(Double, Double, [Double])] = [
            (100, 300, [600, 400, 500, 100]),
            (300, 200, [600, 400, 500, 0]),
            (700, 0, [600, 200, 500, 0]),
            (1_000, 0, [600, 0, 400, 0]),
            (1_500, 0, [500, 0, 0, 0])
        ]
        for (shortfall, other, balances) in expected {
            var state = fixture(essentials: 300, savings: 200, goals: [400, 500], emergency: 600)
            try spend(500 + shortfall, in: &state)
            XCTAssertEqual(state.essentials.availableAmount, other)
            XCTAssertEqual(state.finance.accounts.map(\.balanceAmount), balances)
            XCTAssertEqual(state.wants.remainingAmount, -shortfall)
            XCTAssertEqual(state.wants.availableAmount, 0)
        }
    }

    func testEssentialsCanUseWantsAfterSavings() throws {
        var state = fixture(essentials: 500, wants: 400, savings: 100)
        try spend(900, in: &state, category: .essentials)
        XCTAssertEqual(state.essentials.remainingAmount, -400)
        XCTAssertEqual(state.essentials.availableAmount, 0)
        XCTAssertEqual(state.wants.remainingAmount, 100)
        XCTAssertEqual(state.finance.accounts.last?.balanceAmount, 0)
        XCTAssertEqual(state.domesticRemainingAmount, 100)
    }

    func testPartialCoverageLeavesRealDebtAndFullVisibleOverrun() throws {
        var state = fixture(essentials: 200, savings: 100, goals: [300], emergency: 400)
        let before = state.domesticRemainingAmount
        try spend(2_000, in: &state)
        XCTAssertEqual(state.wants.remainingAmount, -1_500)
        XCTAssertEqual(state.wants.availableAmount, -500)
        XCTAssertEqual(state.wants.periodCoverageAmount, 1_000)
        XCTAssertEqual(state.wants.periodTrackedAmount, 500)
        XCTAssertEqual(state.domesticRemainingAmount, -500)
        XCTAssertEqual(state.domesticRemainingAmount, before - 2_000)
        XCTAssertTrue(state.hasValidInvariants)
    }

    func testNoSourcesAllowsUncoveredDebtWithoutInventingMoney() throws {
        var state = fixture(essentials: 0)
        try spend(1_000, in: &state)
        XCTAssertEqual(state.wants.remainingAmount, -500)
        XCTAssertEqual(state.wants.availableAmount, -500)
        XCTAssertEqual(state.wants.periodCoverageAmount, 0)
        XCTAssertEqual(state.domesticRemainingAmount, -500)
    }

    func testRepeatedExpensesDoNotChargePreviouslyCoveredDeficitAgain() throws {
        var state = fixture()
        try spend(1_000, in: &state)
        try spend(300, in: &state)
        XCTAssertEqual(state.wants.remainingAmount, -800)
        XCTAssertEqual(state.wants.periodCoverageAmount, 800)
        XCTAssertEqual(state.essentials.availableAmount, 1_200)
        XCTAssertEqual(state.domesticRemainingAmount, 1_200)
        XCTAssertEqual(state.periodSpentAmount, 1_300)
    }

    func testIncomeUsesNormalSharesAndDoesNotReturnEarlierCoverage() throws {
        var state = fixture()
        try spend(1_000, in: &state)
        let model = AppBudgetViewModel(store: BudgetTestStore(state: state))
        let result = try model.addIncome(1_000, for: state.period)
        var after = try XCTUnwrap(model.state)
        XCTAssertEqual(result.categories.essentialsAmount, 550)
        XCTAssertEqual(result.categories.wantsAmount, 200)
        XCTAssertEqual(result.categories.financeAmount, 250)
        XCTAssertEqual(after.wants.remainingAmount, -300)
        XCTAssertEqual(after.wants.periodTrackedAmount, 700)
        XCTAssertEqual(after.wants.availableAmount, 200)
        XCTAssertEqual(after.wants.periodCoverageAmount, 500)
        XCTAssertEqual(after.essentials.availableAmount, 2_050)
        XCTAssertEqual(after.domesticRemainingAmount, state.domesticRemainingAmount + 1_000)
        // New cash can pay an expense even though the monthly budget is still
        // overrun. It must not cause another withdrawal from the donor.
        try spend(100, in: &after)
        XCTAssertEqual(after.wants.availableAmount, 100)
        XCTAssertEqual(after.wants.remainingAmount, -400)
        XCTAssertEqual(after.wants.periodCoverageAmount, 500)
        XCTAssertEqual(after.essentials.availableAmount, 2_050)
    }

    func testPositiveRemainderBecomesNextMonthBudgetRatherThanOldFullBudget() throws {
        var state = fixture(essentials: 0, wants: 1_000)
        state.period = BudgetPeriod(year: 2026, month: 9)
        try spend(700, in: &state)
        engine.rolloverIfNeeded(to: BudgetPeriod(year: 2026, month: 10), in: &state)
        XCTAssertEqual(state.wants.availableAmount, 300)
        XCTAssertEqual(state.wants.periodTrackedAmount, 300)
        XCTAssertEqual(state.wants.periodOpeningAmount, 300)
        XCTAssertEqual(state.wants.periodSpentAmount, 0)
        XCTAssertEqual(state.wants.periodCoverageAmount, 0)
        XCTAssertEqual(state.domesticRemainingAmount, 300)
        XCTAssertEqual(state.monthlySnapshots.first?.expenseAmount, 700)
        XCTAssertEqual(state.monthlySnapshots.first?.closingAmount, 300)
    }

    func testCoveredVisibleMinusDoesNotBecomeDebtInNextMonth() throws {
        var state = fixture()
        state.period = BudgetPeriod(year: 2026, month: 9)
        try spend(1_000, in: &state)
        XCTAssertEqual(state.wants.remainingAmount, -500)
        let total = state.domesticRemainingAmount
        engine.rolloverIfNeeded(to: BudgetPeriod(year: 2026, month: 10), in: &state)
        XCTAssertEqual(state.wants.availableAmount, 0)
        XCTAssertEqual(state.wants.remainingAmount, 0)
        XCTAssertEqual(state.wants.periodTrackedAmount, 0)
        XCTAssertEqual(state.wants.periodCoverageAmount, 0)
        XCTAssertEqual(state.wants.periodSpentAmount, 0)
        XCTAssertEqual(state.essentials.periodTrackedAmount, 1_500)
        XCTAssertEqual(state.domesticRemainingAmount, total)
    }

    func testOnlyUncoveredDebtBecomesNegativeNextMonthBudgetIncludingSkippedMonths() throws {
        var state = fixture(essentials: 200, savings: 300)
        state.period = BudgetPeriod(year: 2026, month: 9)
        try spend(1_500, in: &state)
        XCTAssertEqual(state.wants.remainingAmount, -1_000)
        XCTAssertEqual(state.wants.availableAmount, -500)
        engine.rolloverIfNeeded(to: BudgetPeriod(year: 2026, month: 12), in: &state)
        XCTAssertEqual(state.wants.periodCoverageAmount, 0)
        XCTAssertEqual(state.wants.periodTrackedAmount, -500)
        XCTAssertEqual(state.wants.periodOpeningAmount, -500)
        XCTAssertEqual(state.wants.periodSpentAmount, 0)
        XCTAssertEqual(state.domesticRemainingAmount, -500)
        XCTAssertEqual(state.monthlySnapshots.map(\.closingAmount), [-500, -500, -500])
        XCTAssertEqual(state.monthlySnapshots.map(\.expenseAmount), [1_500, 0, 0])
        let category = try XCTUnwrap(AppBudgetPresentationAdapter.distribution(from: state)
            .categoryAllocations.first { $0.type == .wants })
        XCTAssertEqual(category.allocatedAmount, -500)
        XCTAssertEqual(category.remainingAmount, -500)
        let result = try engine.distributeIncome(1_000, for: state.period, in: &state)
        XCTAssertEqual(result.wantsAmount, 200)
        XCTAssertEqual(state.wants.remainingAmount, -300)
    }

    func testUnusedCoverageCashAfterIncomeCarriesAsRealMoneyOnRollover() throws {
        var state = fixture()
        state.period = BudgetPeriod(year: 2026, month: 9)
        try spend(1_000, in: &state)
        try engine.distributeIncome(1_000, for: state.period, in: &state)
        XCTAssertEqual(state.wants.remainingAmount, -300)
        XCTAssertEqual(state.wants.availableAmount, 200)
        let total = state.domesticRemainingAmount
        engine.rolloverIfNeeded(to: BudgetPeriod(year: 2026, month: 10), in: &state)
        XCTAssertEqual(state.wants.remainingAmount, 200)
        XCTAssertEqual(state.wants.periodTrackedAmount, 200)
        XCTAssertEqual(state.wants.periodCoverageAmount, 0)
        XCTAssertEqual(state.domesticRemainingAmount, total)
    }

    func testForeignCurrencyIsNeverUsedEvenIfItsCodeMatchesTheBaseCurrency() throws {
        for code in ["USD", "UAH"] {
            var state = fixture(essentials: 0)
            let foreign = FinanceAccountState(kind: .currencySavings, name: "Currency", iconName: "dollarsign",
                balanceAmount: 10_000, currencyCode: code)
            state.finance.accounts.append(foreign)
            try spend(1_000, in: &state)
            XCTAssertEqual(state.finance.accounts.last, foreign)
            XCTAssertEqual(state.wants.availableAmount, -500)
            XCTAssertEqual(state.wants.periodCoverageAmount, 0)
        }
    }

    func testCoveredFundsInAnotherOverrunCategoryAreNotRecycledAsPositiveBudget() throws {
        var state = fixture(essentials: 100, savings: 0, goals: [50])
        state.essentials.periodCoverageAmount = 200
        try spend(600, in: &state)
        XCTAssertEqual(state.essentials.availableAmount, 100)
        XCTAssertEqual(state.essentials.remainingAmount, -100)
        XCTAssertEqual(state.wants.availableAmount, -50)
        XCTAssertEqual(state.wants.periodCoverageAmount, 50)
    }

    func testCentsAreConservedAcrossAllSourcesAndRepeatedExpenses() throws {
        var state = fixture(essentials: 0.01, wants: 0, savings: 0.01, goals: [0.01], emergency: 0.01)
        let total = state.domesticRemainingAmount
        try spend(0.03, in: &state)
        XCTAssertEqual(state.wants.remainingAmount, -0.03)
        XCTAssertEqual(state.wants.availableAmount, 0)
        XCTAssertEqual(state.wants.periodCoverageAmount, 0.03)
        XCTAssertEqual(state.finance.accounts.first?.balanceAmount, 0.01)
        try spend(0.02, in: &state)
        XCTAssertEqual(state.wants.availableAmount, -0.01)
        XCTAssertEqual(state.wants.periodCoverageAmount, 0.04)
        XCTAssertEqual(state.domesticRemainingAmount, total - 0.05, accuracy: 0.000001)
    }

    func testFundedExpenseIsOneHistoryEventAndUndoRestoresAllSourcesAndCoverage() throws {
        let state = fixture(essentials: 100, savings: 200, goals: [300], emergency: 400)
        let model = AppBudgetViewModel(store: BudgetTestStore(state: state))
        let now = Date()
        try model.registerExpense(category: .wants, cardID: state.wants.cards[0].id,
            amount: 1_500, for: state.period, createdAt: now)
        let after = try XCTUnwrap(model.state)
        XCTAssertEqual(after.history.count, 1)
        XCTAssertEqual(after.wants.availableAmount, 0)
        XCTAssertEqual(after.wants.remainingAmount, -1_000)
        XCTAssertEqual(after.periodIncomeAmount, 0)
        XCTAssertEqual(after.periodSpentAmount, 1_500)
        let event = try XCTUnwrap(model.historyEvents.first)
        XCTAssertEqual(event.type, .expense)
        XCTAssertEqual(event.amount, 1_500)
        XCTAssertTrue(event.hasInternalMovements)
        let summary = BudgetStatisticsService().buildSummary(from: model.historyEvents)
        XCTAssertEqual(summary.totalIncome, 0)
        XCTAssertEqual(summary.totalExpense, 1_500)
        XCTAssertEqual(summary.operationCount, 1)
        let sourceRows = CardHistoryService().rows(from: after.history, cardID: state.finance.accounts[0].id, now: now)
        XCTAssertEqual(sourceRows.first?.title, AppLocalization.text("Internal transfer"))
        XCTAssertEqual(sourceRows.first?.amount, -400)
        let decoded = try JSONDecoder().decode(AppBudgetState.self, from: JSONEncoder().encode(after))
        XCTAssertEqual(decoded, after)
        let reloaded = AppBudgetViewModel(store: BudgetTestStore(state: decoded))
        try reloaded.undoHistoryEntry(id: after.history[0].id, now: now)
        XCTAssertEqual(reloaded.state, state)
    }

    func testUndoAlsoRestoresCoverageWhenTargetCashDidNotChange() throws {
        let state = fixture(wants: 0, savings: 200)
        let model = AppBudgetViewModel(store: BudgetTestStore(state: state))
        let now = Date()
        try model.registerExpense(category: .wants, cardID: state.wants.cards[0].id,
            amount: 100, for: state.period, createdAt: now)
        let entry = try XCTUnwrap(model.state?.history.last)
        XCTAssertNil(entry.undoDelta.wantsAvailableAmount)
        XCTAssertNotNil(entry.undoDelta.wantsPeriodCoverageAmount)
        try model.undoHistoryEntry(id: entry.id, now: now)
        XCTAssertEqual(model.state, state)
    }

    func testUndoIncomeDoesNotUndoEarlierFunding() throws {
        var state = fixture()
        try spend(1_000, in: &state)
        let model = AppBudgetViewModel(store: BudgetTestStore(state: state))
        let now = Date()
        try model.addIncome(1_000, for: state.period, createdAt: now)
        try model.undoHistoryEntry(id: try XCTUnwrap(model.state?.history.last?.id), now: now)
        XCTAssertEqual(model.state, state)
    }

    func testInvalidExpenseAndCoverageOverflowAreAtomic() throws {
        var state = fixture()
        for amount in [-1.0, 0, .nan, .infinity] {
            let original = state
            XCTAssertThrowsError(try spend(amount, in: &state))
            XCTAssertEqual(state, original)
        }
        state.wants.availableAmount = 0
        state.wants.periodCoverageAmount = Double(Int64(1) << 52) / 100
        let original = state
        XCTAssertThrowsError(try spend(1, in: &state))
        XCTAssertEqual(state, original)
    }

    func testOldSavedStateAndHistoryWithoutCoverageStillDecode() throws {
        var state = fixture()
        let before = state
        try spend(100, in: &state)
        try AppBudgetHistoryService().append(operation: .init(kind: .expense, amount: 100, currencyCode: "UAH",
            title: "Shopping", iconName: "cart", category: .wants, cardID: state.wants.cards[0].id),
            createdAt: Date(), before: before, after: &state)
        var json = try XCTUnwrap(JSONSerialization.jsonObject(with: JSONEncoder().encode(state)) as? [String: Any])
        for key in ["essentials", "wants"] {
            var category = try XCTUnwrap(json[key] as? [String: Any])
            category.removeValue(forKey: "periodCoverageAmount")
            json[key] = category
        }
        var history = try XCTUnwrap(json["history"] as? [[String: Any]])
        for index in history.indices {
            var delta = try XCTUnwrap(history[index]["undoDelta"] as? [String: Any])
            delta.removeValue(forKey: "essentialsPeriodCoverageAmount")
            delta.removeValue(forKey: "wantsPeriodCoverageAmount")
            history[index]["undoDelta"] = delta
        }
        json["history"] = history
        let decoded = try JSONDecoder().decode(AppBudgetState.self, from: JSONSerialization.data(withJSONObject: json))
        XCTAssertEqual(decoded, state)
    }

    func testCoveredExpenseAndCoverageSurviveRealStorageReload() throws {
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent("Overrun-" + UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: folder) }
        let store = AppBudgetStateStore(directoryURL: folder)
        let state = fixture()
        XCTAssertTrue(store.save(state))
        XCTAssertTrue(store.flushPendingSave())
        let model = AppBudgetViewModel(store: store)
        let now = Date()
        try model.registerExpense(category: .wants, cardID: state.wants.cards[0].id, amount: 1_000, for: state.period, createdAt: now)
        XCTAssertTrue(store.flushPendingSave())
        let loaded = AppBudgetStateStore(directoryURL: folder)
        let reloaded = AppBudgetViewModel(store: loaded)
        XCTAssertEqual(reloaded.state, model.state)
        XCTAssertEqual(reloaded.state?.wants.remainingAmount, -500)
        XCTAssertEqual(reloaded.state?.wants.availableAmount, 0)
        try reloaded.undoHistoryEntry(id: try XCTUnwrap(reloaded.state?.history.last?.id), now: now)
        XCTAssertEqual(reloaded.state, state)
    }

    func testSaveFailureDoesNotPublishPartialDebitsOrCoverage() async throws {
        let state = fixture(savings: 100, goals: [100], emergency: 100)
        let model = AppBudgetViewModel(store: OverrunFailingStore(state: state))
        XCTAssertThrowsError(try model.registerExpense(category: .wants, cardID: state.wants.cards[0].id,
            amount: 1_500, for: state.period))
        XCTAssertEqual(model.state, state)
        do {
            try await model.performSavedAction {
                try model.registerExpense(category: .wants, cardID: state.wants.cards[0].id, amount: 1_500, for: state.period)
            }
            XCTFail("Expected save failure")
        } catch {
            XCTAssertEqual(error as? AppBudgetViewModelError, .saveFailed)
        }
        XCTAssertEqual(model.state, state)
    }

    func testManyExpensesIncomeAndRolloversConserveRealMoneyAndDoNotRaiseBudgetsThroughCoverage() throws {
        var state = fixture(savings: 250, goals: [300], emergency: 200)
        state.period = BudgetPeriod(year: 2026, month: 9)
        for step in 1...100 {
            let category: SharedExpenseCategoryKind = step.isMultiple(of: 2) ? .essentials : .wants
            let before = state.domesticRemainingAmount
            let budget = category == .essentials ? state.essentials.periodTrackedAmount : state.wants.periodTrackedAmount
            let amount = Double((step * 379) % 50_000 + 1) / 100
            try spend(amount, in: &state, category: category)
            XCTAssertEqual(state.domesticRemainingAmount, before - amount, accuracy: 0.00001)
            XCTAssertEqual(category == .essentials ? state.essentials.periodTrackedAmount : state.wants.periodTrackedAmount,
                           budget, accuracy: 0.00001)
            XCTAssertTrue(state.hasValidInvariants)
            if step.isMultiple(of: 7) {
                let beforeIncome = state.domesticRemainingAmount
                try engine.distributeIncome(500.03, for: state.period, in: &state)
                try FinanceEngine().distributeAvailableIncome(in: &state)
                XCTAssertEqual(state.domesticRemainingAmount, beforeIncome + 500.03, accuracy: 0.00001)
            }
            if step.isMultiple(of: 13) {
                let total = state.domesticRemainingAmount
                let cash = [state.essentials.availableAmount, state.wants.availableAmount]
                let next = state.period.month == 12
                    ? BudgetPeriod(year: state.period.year + 1, month: 1)
                    : BudgetPeriod(year: state.period.year, month: state.period.month + 1)
                engine.rolloverIfNeeded(to: next, in: &state)
                XCTAssertEqual(state.domesticRemainingAmount, total, accuracy: 0.00001)
                XCTAssertEqual([state.essentials.periodTrackedAmount, state.wants.periodTrackedAmount], cash)
                XCTAssertEqual(state.essentials.periodCoverageAmount, 0)
                XCTAssertEqual(state.wants.periodCoverageAmount, 0)
            }
        }
    }

    func testInvalidStoredCoverageIsRejectedInsteadOfDiscarded() throws {
        let category = fixture().wants
        var json = try XCTUnwrap(JSONSerialization.jsonObject(with: JSONEncoder().encode(category)) as? [String: Any])
        for invalid in [-1.0, Double(Int64(1) << 52)] {
            json["periodCoverageAmount"] = invalid
            XCTAssertThrowsError(try JSONDecoder().decode(SharedCategoryBudgetState.self,
                from: JSONSerialization.data(withJSONObject: json)))
        }
    }
}

@MainActor
private final class OverrunFailingStore: AppBudgetStateStoring {
    let state: AppBudgetState
    init(state: AppBudgetState) { self.state = state }
    func loadWithRecovery() -> AppBudgetStateLoadResult { .init(state: state, status: .loaded) }
    func save(_ state: AppBudgetState) -> Bool { false }
}
