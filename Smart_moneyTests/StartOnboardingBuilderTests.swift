import XCTest
@testable import Smart_money

/// Контракты актуального трёхэкранного онбординга.
final class CurrentOnboardingBuilderTests: XCTestCase {
    func testDefaultOnboardingEnablesRecommendedCardsWithoutRequiringGoals() throws {
        for strategy in StartStrategyType.allCases {
            let input = StartOnboardingInput(
                monthlyIncome: 120_000, capital: 400_000,
                housingType: .rented, housingCost: 20_000,
                hasCar: false, childrenCount: 0, petsCount: 0, strategy: strategy
            )
            let expected = Set(SystemCardCatalog.standard.recommendedDefinitions
                .filter { $0.systemKey != .goal }.map(\.systemKey))
            XCTAssertEqual(Set(input.selectedRecommendationKeys), expected)
            XCTAssertTrue(input.goals.isEmpty)

            let preview = StartOnboardingBuilder().buildPreview(input: input)
            XCTAssertNil(preview.validationMessage)
            let state = try OnboardingBudgetStateFactory().makeState(
                from: preview, for: BudgetPeriod(year: 2026, month: 10)
            )
            XCTAssertEqual(state.wants.cards.map(\.kind), ExpenseCardKind.wantsCatalog)
            XCTAssertTrue(state.wants.cards.allSatisfy { $0.isVisible && !$0.isRequired })
            XCTAssertEqual(Set(state.essentials.cards.filter(\.isRequired).map(\.kind)), [.housing, .food])
            XCTAssertTrue(state.finance.accounts.filter { $0.kind == .goal }.isEmpty)
            XCTAssertEqual(state.domesticRemainingAmount, 400_000, accuracy: 0.01)
        }
    }

    func testOnboardingPreservesMultipleNamedGoalsAlongsideDefaultCards() throws {
        let goals = [StartGoalInput(name: "Apartment", targetAmount: 2_000_000),
                     StartGoalInput(name: "Car", targetAmount: 750_000)]
        let input = StartOnboardingInput(
            monthlyIncome: 120_000, capital: 400_000,
            housingType: .owned, housingCost: 10_000,
            hasCar: true, childrenCount: 1, petsCount: 1, strategy: .balance,
            goals: goals
        )
        let preview = StartOnboardingBuilder().buildPreview(input: input)
        XCTAssertNil(preview.validationMessage)
        let state = try OnboardingBudgetStateFactory().makeState(
            from: preview, for: BudgetPeriod(year: 2026, month: 10)
        )
        let accounts = state.finance.accounts.filter { $0.kind == .goal }
        XCTAssertEqual(accounts.map(\.id), goals.map(\.id))
        XCTAssertEqual(accounts.map(\.name), goals.map(\.name))
        XCTAssertEqual(accounts.compactMap(\.targetAmount), goals.map(\.targetAmount))
        XCTAssertTrue(state.wants.cards.allSatisfy(\.isVisible))
        XCTAssertEqual(state.domesticRemainingAmount, 400_000, accuracy: 0.01)
        XCTAssertEqual(try JSONDecoder().decode(StartOnboardingInput.self,
            from: JSONEncoder().encode(input)), input)
    }

    func testExplicitLegacyRecommendationsArePreservedWhenRebuildingSavedInput() throws {
        let input = StartOnboardingInput(
            monthlyIncome: 120_000, capital: 400_000,
            housingType: .rented, housingCost: 20_000,
            hasCar: false, childrenCount: 0, petsCount: 0, strategy: .balance,
            selectedRecommendationKeys: [.shopping]
        )
        let restored = try JSONDecoder().decode(StartOnboardingInput.self,
            from: JSONEncoder().encode(input))
        XCTAssertEqual(restored.selectedRecommendationKeys, [.shopping])
        XCTAssertEqual(restored.roundedForInitialFormation().selectedRecommendationKeys, [.shopping])
    }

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
        XCTAssertEqual(activeGoal?.name, SystemSubcategoryKey.goal.defaultName)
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
            foreignCurrencyAmount: 1_234.56,
            foreignExchangeRate: 42.5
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
