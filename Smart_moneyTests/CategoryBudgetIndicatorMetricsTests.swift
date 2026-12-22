import UIKit
import XCTest
@testable import Smart_money

@MainActor
final class CategoryHeaderPresentationTests: XCTestCase {
    func testNegativeCategoryBalanceUsesOverLimitTitleOnlyBelowZero() throws {
        for amount in [-100.0, -0.01, 0, 0.01, 100] {
            var state = makeTestBudgetState()
            state.essentials.availableAmount = amount
            state.wants.availableAmount = amount
            let categories = AppBudgetPresentationAdapter.distribution(from: state).categoryAllocations
            for type: ExpenseCategoryType in [.essentials, .wants] {
                let category = try XCTUnwrap(categories.first { $0.type == type })
                let header = CategoryHeaderView(
                    category: category, currencyCode: state.currencyCode,
                    isExpanded: false, isInteractive: true, onTap: {}
                )
                XCTAssertEqual(header.remainingTitle, AppLocalization.text(amount < 0 ? "Over limit" : "Available"))
            }
        }
    }

    func testHeaderReservesFullWidthForLargeAmountsBeforeShrinkingIndicator() {
        let amount = "−99 000 000,00 ₴" as NSString
        let widths = [12.0, 14.0].map { size in
            amount.size(withAttributes: [.font: UIFont.monospacedDigitSystemFont(ofSize: size, weight: .semibold)]).width
        }
        let layout = CategoryHeaderRowLayout(kind: .amounts)
        let availableWidth: CGFloat = 320 - 32 - 24
        let columns = layout.columnWidths(totalWidth: availableWidth, idealWidths: [widths[0], 96, widths[1]])
        let smallAmounts = layout.columnWidths(totalWidth: availableWidth, idealWidths: [40, 96, 40])
        XCTAssertGreaterThan(columns[0], widths[0])
        XCTAssertGreaterThan(columns[2], widths[1])
        XCTAssertEqual(smallAmounts[0], smallAmounts[2])
        XCTAssertGreaterThanOrEqual(columns[1], 12)
        XCTAssertLessThan(columns[1], min(96, smallAmounts[1]))
    }

    func testOverLimitTitleIsLocalizedInAllSupportedLanguages() {
        XCTAssertEqual(AppLocalization.text("Over limit", language: .russian), "Перелимит")
        XCTAssertEqual(AppLocalization.text("Over limit", language: .ukrainian), "Понад ліміт")
        XCTAssertEqual(AppLocalization.text("Over limit", language: .english), "Over limit")
    }

    func testRemainingAndSpendingAppearInBothStatesOfExpenseCategories() {
        let state = makeTestBudgetState()
        let categories = AppBudgetPresentationAdapter.distribution(from: state).categoryAllocations
        for category in categories {
            for isExpanded in [false, true] {
                let header = CategoryHeaderView(
                    category: category, currencyCode: state.currencyCode,
                    isExpanded: isExpanded, isInteractive: true, onTap: {}
                )
                XCTAssertEqual(header.showsBudgetSummary, category.type != .savings)
            }
        }
    }
}

final class CardAmountIndicatorTests: XCTestCase {
    func testExpenseCardColorsUseNeutralZeroYellowSpendingAndOrangeWarning() {
        XCTAssertEqual(AppTheme.cardAmountColor(status: .zero, behavior: .expenseTracker), AppTheme.primaryText.opacity(0.55))
        XCTAssertEqual(AppTheme.cardAmountColor(status: .positive, behavior: .expenseTracker), AppTheme.yellow)
        XCTAssertEqual(AppTheme.cardAmountColor(status: .warning, behavior: .expenseTracker), AppTheme.warning)
    }

    func testFinanceBalancesUseNeutralZeroAndKeepPositiveBalancesGreen() {
        XCTAssertEqual(AppTheme.cardAmountColor(status: .zero, behavior: .financeAccount), AppTheme.primaryText.opacity(0.55))
        XCTAssertEqual(AppTheme.cardAmountColor(status: .positive, behavior: .financeAccount), AppTheme.positive)
        XCTAssertEqual(AppTheme.cardAmountColor(status: .warning, behavior: .financeAccount), AppTheme.warning)
    }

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
    func testRemainingFractionUsesAvailableBalanceAndSpending() {
        let metrics = CategoryBudgetIndicatorMetrics(availableAmount: 50_000, spentAmount: 5_000)
        XCTAssertEqual(metrics.availableAmount, 50_000)
        XCTAssertEqual(metrics.spentAmount, 5_000)
        XCTAssertEqual(metrics.totalAmount, 55_000)
        XCTAssertEqual(metrics.remainingFraction, 50.0 / 55.0, accuracy: 0.0001)
    }

    func testUnspentBudgetFillsEntireBar() {
        let metrics = CategoryBudgetIndicatorMetrics(availableAmount: 55_000, spentAmount: 0)
        XCTAssertEqual(metrics.totalAmount, 55_000)
        XCTAssertEqual(metrics.remainingFraction, 1)
    }

    func testFullySpentBudgetHasEmptyBar() {
        let metrics = CategoryBudgetIndicatorMetrics(availableAmount: 0, spentAmount: 55_000)
        XCTAssertEqual(metrics.totalAmount, 55_000)
        XCTAssertEqual(metrics.remainingFraction, 0)
    }

    func testZeroBudgetDoesNotDivideByZero() {
        let metrics = CategoryBudgetIndicatorMetrics(availableAmount: 0, spentAmount: 0)
        XCTAssertEqual(metrics.totalAmount, 0)
        XCTAssertEqual(metrics.remainingFraction, 0)
        XCTAssertTrue(metrics.remainingFraction.isFinite)
    }

    func testNegativeBalanceDoesNotDrawNegativeWidth() {
        let metrics = CategoryBudgetIndicatorMetrics(availableAmount: -5_000, spentAmount: 60_000)
        XCTAssertEqual(metrics.availableAmount, 0)
        XCTAssertEqual(metrics.spentAmount, 60_000)
        XCTAssertEqual(metrics.remainingFraction, 0)
    }

    func testNegativeSpendingIsClampedForDisplay() {
        let metrics = CategoryBudgetIndicatorMetrics(availableAmount: 50, spentAmount: -30)
        XCTAssertEqual(metrics.spentAmount, 0)
        XCTAssertEqual(metrics.totalAmount, 50)
        XCTAssertEqual(metrics.remainingFraction, 1)
    }

    func testHousingPlanAffectsCardWarningButNotBudgetBar() throws {
        var state = AppBudgetState(
            currencyCode: "UAH", period: BudgetPeriod(year: 2026, month: 9),
            essentials: SharedCategoryBudgetState(
                kind: .essentials, allocationPercentage: 55, availableAmount: 39_000,
                cards: [ExpenseCardState(kind: .housing, name: "Проживание",
                    iconName: "house", periodSpentAmount: 11_000)]
            ),
            wants: SharedCategoryBudgetState(kind: .wants, allocationPercentage: 20, cards: []),
            finance: FinanceBudgetState(allocationPercentage: 25)
        )
        for (plan, expected) in [(10_000.0, CardAmountIndicator.Status.positive),
                                 (9_000.0, CardAmountIndicator.Status.warning)] {
            state.essentials.housingPlannedAmount = plan
            let category = try XCTUnwrap(AppBudgetPresentationAdapter.distribution(from: state)
                .categoryAllocations.first { $0.type == .essentials })
            let card = try XCTUnwrap(category.subcategoryAllocations.first)
            let metrics = CategoryBudgetIndicatorMetrics(category: category)
            XCTAssertEqual(category.housingPlannedAmount, plan)
            XCTAssertEqual(metrics.totalAmount, 50_000)
            XCTAssertEqual(metrics.remainingFraction, 0.78, accuracy: 0.0001)
            XCTAssertEqual(CardAmountIndicator.status(for: card, in: category), expected)
        }
    }
}
