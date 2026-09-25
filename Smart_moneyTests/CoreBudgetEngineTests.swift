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

    func testExpenseCanOverdrawOnlySelectedCategory() throws {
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
        XCTAssertEqual(fixture.state.essentials.availableAmount, -1)
        XCTAssertEqual(fixture.state.wants.availableAmount, 100_000)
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
