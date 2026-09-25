import XCTest
@testable import Smart_money

final class CardAmountIndicatorTests: XCTestCase {
    func testPresentationUsesFullBudgetDespiteOtherSpendingAndOverdraft() throws {
        var state = AppBudgetState(
            currencyCode: "UAH", period: BudgetPeriod(year: 2026, month: 9),
            essentials: SharedCategoryBudgetState(kind: .essentials, allocationPercentage: 55, cards: []),
            wants: SharedCategoryBudgetState(
                kind: .wants, allocationPercentage: 20, availableAmount: 16_000,
                cards: [
                    ExpenseCardState(kind: .restaurants, name: "Рестораны", iconName: "fork.knife", periodSpentAmount: 4_000),
                    ExpenseCardState(kind: .travel, name: "Путешествия", iconName: "airplane")
                ]
            ),
            finance: FinanceBudgetState(allocationPercentage: 25)
        )
        for additionalSpending in [0.0, 15_000, 25_000] {
            state.wants.availableAmount = 16_000 - additionalSpending
            state.wants.cards[1].periodSpentAmount = additionalSpending
            let category = try XCTUnwrap(AppBudgetPresentationAdapter.distribution(from: state)
                .categoryAllocations.first { $0.type == .wants })
            let card = try XCTUnwrap(category.subcategoryAllocations.first { $0.systemKey == .restaurants })
            XCTAssertEqual(category.allocatedAmount, 20_000)
            XCTAssertEqual(CardAmountIndicator.status(for: card, in: category), .positive)
        }
        state.wants.cards[0].periodSpentAmount = 0
        let category = try XCTUnwrap(AppBudgetPresentationAdapter.distribution(from: state)
            .categoryAllocations.first { $0.type == .wants })
        let card = try XCTUnwrap(category.subcategoryAllocations.first { $0.systemKey == .restaurants })
        XCTAssertEqual(CardAmountIndicator.status(for: card, in: category), .zero)
    }

    func testZeroIsNeutralAndThresholdIsInclusive() {
        XCTAssertEqual(status(0), .zero)
        XCTAssertEqual(status(1), .positive)
        XCTAssertEqual(status(5_000), .positive)
        XCTAssertEqual(status(5_000.01), .warning)
    }

    func testCategoryBudgetControlsThreshold() {
        XCTAssertEqual(status(4_000, budget: 20_000), .positive)
        XCTAssertEqual(status(4_000, budget: 15_000), .warning)
        XCTAssertEqual(status(0, budget: 0), .zero)
        XCTAssertEqual(status(1, budget: 0), .warning)
    }

    func testHousingUsesEnteredPlanInsteadOfCategoryBudget() {
        for budget in [0.0, 20_000, 100_000] {
            XCTAssertEqual(status(11_000, key: .housing, budget: budget, housing: 10_000), .positive)
            XCTAssertEqual(status(11_000.01, key: .housing, budget: budget, housing: 10_000), .warning)
        }
        XCTAssertEqual(status(1, key: .housing, housing: 0), .warning)
    }

    func testFinanceBalancesNeverReceiveSpendingWarning() {
        for key: SystemSubcategoryKey in [.emergencyFund, .goal, .savings, .currency] {
            XCTAssertEqual(status(0, key: key, behavior: .financeAccount), .zero)
            XCTAssertEqual(status(1_000_000, key: key, budget: 0, behavior: .financeAccount), .positive)
        }
    }

    func testAllExpenseThresholdsAndCustomFallback() {
        let expected: [(SystemSubcategoryKey?, Double)] = [
            (.food, 36), (.health, 18), (.hygiene, 5), (.transport, 27),
            (.household, 9), (.children, 18), (.animals, 9), (.communications, 5),
            (.shopping, 25), (.entertainment, 25), (.hobby, 15), (.travel, 50),
            (.restaurants, 25), (.gifts, 15), (.sport, 15), (.beauty, 15),
            (.subscriptions, 10), (nil, 25)
        ]
        for (key, percentage) in expected {
            XCTAssertEqual(CardAmountIndicator.thresholdAmount(
                key: key, categoryBudget: 10_000, housingPlan: 0
            ), percentage * 100)
        }
    }

    func testThresholdRoundsToCurrencyPrecision() {
        XCTAssertEqual(status(25, budget: 100.01), .positive)
        XCTAssertEqual(status(25.01, budget: 100.01), .warning)
    }

    private func status(
        _ amount: Double, key: SystemSubcategoryKey? = .restaurants,
        budget: Double = 20_000, housing: Double = 0,
        behavior: CardMoneyBehavior = .expenseTracker
    ) -> CardAmountIndicator.Status {
        CardAmountIndicator.status(
            amount: amount, behavior: behavior, key: key,
            categoryBudget: budget, housingPlan: housing
        )
    }
}

final class CategoryBudgetIndicatorMetricsTests: XCTestCase {
    func testHousingHintIsPartOfAvailableMoneyNotAdditionalBudget() {
        let metrics = CategoryBudgetIndicatorMetrics(
            availableAmount: 50_000,
            housingPlannedAmount: 20_000,
            spentAmount: 5_000
        )

        XCTAssertEqual(metrics.totalAmount, 55_000, accuracy: 0.0001)
        XCTAssertEqual(metrics.availableFraction, 30.0 / 55.0, accuracy: 0.0001)
        XCTAssertEqual(metrics.housingHintFraction, 20.0 / 55.0, accuracy: 0.0001)
        XCTAssertEqual(metrics.remainingFraction, 50.0 / 55.0, accuracy: 0.0001)
    }

    func testHintIsClippedToRemainingBalanceWithoutChangingIt() {
        let metrics = CategoryBudgetIndicatorMetrics(
            availableAmount: 5_000, housingPlannedAmount: 20_000, spentAmount: 50_000
        )
        XCTAssertEqual(metrics.availableAmount, 5_000)
        XCTAssertEqual(metrics.totalAmount, 55_000)
        XCTAssertEqual(metrics.housingHintAmount, 5_000)
        XCTAssertEqual(metrics.availableFraction + metrics.housingHintFraction, metrics.remainingFraction, accuracy: 0.0001)
        let empty = CategoryBudgetIndicatorMetrics(
            availableAmount: 0, housingPlannedAmount: 20_000, spentAmount: 55_000
        )
        XCTAssertEqual(empty.housingHintFraction, 0)
    }

    func testHousingExpenseConsumesYellowHintFirst() {
        let metrics = CategoryBudgetIndicatorMetrics(
            availableAmount: 35_000,
            housingPlannedAmount: 20_000,
            spentAmount: 20_000,
            housingSpentAmount: 20_000
        )

        XCTAssertEqual(metrics.housingHintAmount, 0)
        XCTAssertEqual(metrics.availableFraction, 35.0 / 55.0, accuracy: 0.0001)
        XCTAssertEqual(metrics.remainingFraction, 35.0 / 55.0, accuracy: 0.0001)
    }

    func testOtherExpenseConsumesOrdinaryPartBeforeYellowHint() {
        let metrics = CategoryBudgetIndicatorMetrics(
            availableAmount: 35_000,
            housingPlannedAmount: 20_000,
            spentAmount: 20_000,
            housingSpentAmount: 0
        )

        XCTAssertEqual(metrics.housingHintAmount, 20_000)
        XCTAssertEqual(metrics.availableFraction, 15.0 / 55.0, accuracy: 0.0001)
        XCTAssertEqual(metrics.housingHintFraction, 20.0 / 55.0, accuracy: 0.0001)
    }

    func testMixedExpensesRespectBothVisualPriorities() {
        let metrics = CategoryBudgetIndicatorMetrics(
            availableAmount: 5_000,
            housingPlannedAmount: 20_000,
            spentAmount: 50_000,
            housingSpentAmount: 10_000
        )

        XCTAssertEqual(metrics.housingHintAmount, 5_000)
        XCTAssertEqual(metrics.availableFraction, 0)
        XCTAssertEqual(
            metrics.availableFraction + metrics.housingHintFraction,
            metrics.remainingFraction,
            accuracy: 0.0001
        )
    }

    func testSegmentsNormalizeNegativeAmounts() {
        let metrics = CategoryBudgetIndicatorMetrics(
            availableAmount: -10,
            housingPlannedAmount: -20,
            spentAmount: -30
        )

        XCTAssertEqual(metrics.totalAmount, 0, accuracy: 0.0001)
        XCTAssertEqual(metrics.availableFraction, 0, accuracy: 0.0001)
        XCTAssertEqual(metrics.housingHintFraction, 0, accuracy: 0.0001)
        XCTAssertEqual(metrics.remainingFraction, 0, accuracy: 0.0001)
    }
}
