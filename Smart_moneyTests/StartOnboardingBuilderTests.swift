import XCTest
@testable import Smart_money

/// Контракты актуального трёхэкранного онбординга.
final class CurrentOnboardingBuilderTests: XCTestCase {
    func testStrategyCanBeRestoredFromItsCategoryDistribution() {
        for strategy in Smart_money.StartStrategyType.allCases {
            XCTAssertEqual(
                Smart_money.StartStrategyType.matching(
                    categoryPercentages: strategy.categoryPercentages
                ),
                strategy
            )
        }

        XCTAssertNil(
            Smart_money.StartStrategyType.matching(
                categoryPercentages: [
                    .essentials: 40,
                    .wants: 30,
                    .savings: 30
                ]
            )
        )
    }

    func testNegativeCapitalCreatesNoObligationsAndPreservesEmergencyTarget() throws {
        let builder = Smart_money.StartOnboardingBuilder()
        let input = Smart_money.StartOnboardingInput(
            monthlyIncome: 100_000,
            capital: -120_000,
            housingType: .owned,
            housingCost: 10_000,
            hasCar: false,
            childrenCount: 0,
            petsCount: 0,
            strategy: .balance
        )

        let preview = builder.buildPreview(input: input)
        let savings = try XCTUnwrap(
            preview.configuration.settings.categories.first(where: { $0.type == .savings })
        )
        let emergencyFund = try XCTUnwrap(
            savings.subcategories.first(where: { $0.systemKey == .emergencyFund })
        )

        XCTAssertEqual(emergencyFund.financeConfiguration?.fundingRule.priority, .high)
        XCTAssertEqual(emergencyFund.financeConfiguration?.fundingRule.minimumBalance, emergencyFund.financeConfiguration?.targetAmount)

        XCTAssertEqual(preview.configuration.emergencyTarget, 246_000, accuracy: 0.0001)
    }

    func testDiscretionaryAndRecommendedCardsHaveNoMandatoryMinimum() {
        let builder = Smart_money.StartOnboardingBuilder()
        let input = Smart_money.StartOnboardingInput(
            monthlyIncome: 100_000,
            capital: 0,
            housingType: .rented,
            housingCost: 20_000,
            hasCar: false,
            childrenCount: 0,
            petsCount: 0,
            strategy: .balance,
            selectedRecommendationKeys: [.hobby, .goal],
            goalTargetAmount: 750_000
        )

        let descriptors = builder.onboardingCardDescriptors(for: input)
        let keysWithoutMandatoryMinimum: Set<Smart_money.SystemSubcategoryKey> = [
            .shopping,
            .entertainment,
            .hobby,
            .travel,
            .restaurants,
            .gifts,
            .sport,
            .beauty,
            .subscriptions,
            .currency,
            .goal
        ]

        for descriptor in descriptors where keysWithoutMandatoryMinimum.contains(descriptor.systemKey) {
            XCTAssertEqual(descriptor.financeConfiguration?.fundingRule.minimumBalance ?? 0, 0, accuracy: 0.0001)
        }

        let goalTemplate = descriptors.first(where: {
            $0.systemKey == .goal && $0.isRecommended
        })
        let activeGoal = descriptors.first(where: {
            $0.systemKey == .goal && !$0.isRecommended
        })
        XCTAssertEqual(goalTemplate?.categoryType, .savings)
        XCTAssertEqual(goalTemplate?.financeConfiguration?.fundingRule.weight, 0)
        XCTAssertEqual(goalTemplate?.financeConfiguration?.fundingRule.priority, .medium)
        XCTAssertEqual(goalTemplate?.isActive, false)
        XCTAssertNil(goalTemplate?.financeConfiguration?.targetAmount)
        XCTAssertEqual(activeGoal?.name, "Цель")
        XCTAssertEqual(activeGoal?.financeConfiguration?.targetAmount, 750_000)
        XCTAssertNotNil(activeGoal?.accountID)
    }

    func testGoalWithoutAmountCannotBecomeActive() {
        let input = Smart_money.StartOnboardingInput(
            monthlyIncome: 100_000,
            capital: 0,
            housingType: .owned,
            housingCost: 5_000,
            hasCar: false,
            childrenCount: 0,
            petsCount: 0,
            strategy: .capitalGrowth,
            selectedRecommendationKeys: [.goal],
            goalTargetAmount: 0
        )

        XCTAssertFalse(input.selectedRecommendationKeys.contains(.goal))
        XCTAssertTrue(input.goals.isEmpty)
    }

    func testPreviewUsesStartingCapitalForInitialDistribution() {
        let builder = Smart_money.StartOnboardingBuilder()
        let input = Smart_money.StartOnboardingInput(
            monthlyIncome: 10_000,
            capital: 50_000,
            housingType: .rented,
            housingCost: 20_000,
            hasCar: false,
            childrenCount: 0,
            petsCount: 0,
            strategy: .capitalGrowth
        )

        let preview = builder.buildPreview(input: input)
        XCTAssertEqual(preview.configuration.initialDistributionAmount, 10_000, accuracy: 0.0001)
        XCTAssertEqual(preview.distribution.categoryAllocations.reduce(0) { $0 + $1.remainingAmount }, 50_000)
    }

    func testInitialFormationPreviewUsesWholeHryvniaAmounts() {
        let builder = Smart_money.StartOnboardingBuilder()
        let input = Smart_money.StartOnboardingInput(
            monthlyIncome: 120_000.02,
            capital: 399_999.51,
            housingType: .rented,
            housingCost: 20_000.49,
            hasCar: true,
            childrenCount: 1,
            petsCount: 1,
            strategy: .stability,
            selectedRecommendationKeys: [.currency],
            foreignCurrencyAmount: 1_234.56
        )

        let preview = builder.buildPreview(input: input)
        let distribution = preview.distribution

        XCTAssertWholeHryvnia(distribution.income)
        XCTAssertWholeHryvnia(preview.configuration.input.monthlyIncome)

        for category in distribution.categoryAllocations {
            XCTAssertWholeHryvnia(category.allocatedAmount)

            for subcategory in category.subcategoryAllocations {
                XCTAssertWholeHryvnia(subcategory.allocatedAmount)
                XCTAssertWholeHryvnia(subcategory.remainingAmount)
                XCTAssertWholeHryvnia(subcategory.monthlyExpenseAmount)
            }
        }
    }

    private func XCTAssertWholeHryvnia(
        _ value: Double,
        file: StaticString = #filePath,
        line: UInt = #line
    ) {
        XCTAssertEqual(value, value.rounded(), accuracy: 0.0001, file: file, line: line)
    }
}
