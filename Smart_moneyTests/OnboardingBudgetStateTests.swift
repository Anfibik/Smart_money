import XCTest
@testable import Smart_money

@MainActor
final class OnboardingBudgetStateTests: XCTestCase {
    private let period = BudgetPeriod(year: 2026, month: 9)
    private let factory = OnboardingBudgetStateFactory()

    func testCompactConfigurationPreservesFinancialTargetsAndFundingRules() throws {
        var state = try factory.makeState(from: makePreview(), for: period)
        let emergencyIndex = try XCTUnwrap(state.finance.accounts.firstIndex { $0.kind == .emergencyFund })
        // Сохранённая подушка без targetAmount продолжает использовать minimumBalance.
        state.finance.accounts[emergencyIndex].targetAmount = nil
        state.finance.accounts[emergencyIndex].fundingRule.minimumBalance = 123_456
        state.finance.accounts.append(FinanceAccountState(
            kind: .goal, name: "Обучение", iconName: "book.fill",
            targetAmount: 75_000,
            fundingRule: FinanceFundingRule(weight: 37, priority: .low, isAutomatic: false)
        ))
        let settings = AppBudgetPresentationAdapter.settings(from: state)
        let decoded = try JSONDecoder().decode(BudgetSettings.self, from: JSONEncoder().encode(settings))
        let rebuilt = try factory.makeUnfundedState(settings: decoded, for: period)
        XCTAssertEqual(rebuilt.currencyCode, state.currencyCode)
        XCTAssertEqual(rebuilt.essentials.housingPlannedAmount, state.essentials.housingPlannedAmount)
        XCTAssertEqual(rebuilt.finance.accounts.map(\.id), state.finance.accounts.map(\.id))
        XCTAssertEqual(rebuilt.finance.accounts.map(\.targetAmount), state.finance.accounts.map(\.targetAmount))
        XCTAssertEqual(rebuilt.finance.accounts.map(\.fundingRule), state.finance.accounts.map(\.fundingRule))
        XCTAssertEqual(rebuilt.finance.accounts.map(\.currencyCode), state.finance.accounts.map(\.currencyCode))
        XCTAssertEqual(rebuilt.finance.accounts.map(\.isVisible), state.finance.accounts.map(\.isVisible))
        XCTAssertTrue(rebuilt.finance.accounts.allSatisfy { $0.balanceAmount == 0 })
    }

    func testExpensePresentationAndConfigurationContainNoLegacyAllocationFields() throws {
        let preview = makePreview()
        let obsoleteFields: Set<String> = [
            "percentage", "basePercentage", "fixedMinimumPercentage", "minLimit", "maxLimit",
            "requiresMinimumAmount", "priority", "fundingMode", "deficitAmount"
        ]
        for card in preview.configuration.settings.categories.flatMap(\.subcategories)
            where card.moneyBehavior == .expenseTracker {
            let json = try XCTUnwrap(JSONSerialization.jsonObject(with: JSONEncoder().encode(card)) as? [String: Any])
            XCTAssertTrue(obsoleteFields.isDisjoint(with: json.keys))
            XCTAssertNil(json["financeConfiguration"])
        }
        for category in preview.distribution.categoryAllocations {
            let fields = Set(Mirror(reflecting: category).children.compactMap(\.label))
            XCTAssertFalse(fields.contains("reservedAmount"))
            XCTAssertFalse(fields.contains("reserveSystemKey"))
            for card in category.subcategoryAllocations {
                let cardFields = Set(Mirror(reflecting: card).children.compactMap(\.label))
                XCTAssertTrue(obsoleteFields.isDisjoint(with: cardFields))
            }
        }
    }

    func testFactoryRejectsMissingFinanceConfigurationInsteadOfLosingTarget() throws {
        var settings = makePreview().configuration.settings
        let index = try XCTUnwrap(settings.categories.firstIndex { $0.type == .savings })
        settings.categories[index].subcategories[0].financeConfiguration = nil
        XCTAssertThrowsError(try factory.makeUnfundedState(settings: settings, for: period)) {
            XCTAssertEqual($0 as? OnboardingBudgetStateError, .inconsistentPreview)
        }
    }

    func testFinancePresentationKeepsTargetSeparateFromBalance() throws {
        var state = try factory.makeState(from: makePreview(), for: period)
        let goal = FinanceAccountState(kind: .goal, name: "Поездка", iconName: "airplane",
            balanceAmount: 50_000, targetAmount: 50_000)
        state.finance.accounts.append(goal)
        let distribution = AppBudgetPresentationAdapter.distribution(from: state)
        let card = try XCTUnwrap(distribution.categoryAllocations.flatMap(\.subcategoryAllocations).first { $0.id == goal.id })
        XCTAssertEqual(card.targetAmount, 50_000)
        XCTAssertEqual(card.remainingAmount, 50_000)
        XCTAssertEqual(card.monthlyExpenseAmount, 0)
        let configuration = AppBudgetPresentationAdapter.settings(from: state)
            .categories.flatMap(\.subcategories).first { $0.id == goal.id }?.financeConfiguration
        XCTAssertEqual(configuration?.targetAmount, card.targetAmount)
        XCTAssertEqual(try JSONDecoder().decode(AppBudgetState.self, from: JSONEncoder().encode(state)), state)
    }

    func testInitialIncomeMatchesStatisticsAndRemainsCorrectAfterRollover() throws {
        for capital in [0.0, 50_000, 120_000, 400_000] {
            var state = try factory.makeState(from: makePreview(capital: capital), for: period)
            let income = min(capital, 120_000)
            XCTAssertEqual(state.periodIncomeAmount, income)
            XCTAssertEqual(state.periodOpeningAmount, capital - income)
            XCTAssertEqual(state.domesticRemainingAmount, state.periodOpeningAmount + state.periodIncomeAmount)
            let events = AppBudgetPresentationAdapter.historyEvents(from: state)
            XCTAssertEqual(BudgetStatisticsService().buildSummary(from: events).totalIncome, income)
            XCTAssertEqual(events.count, income > 0 ? 1 : 0)
            XCTAssertEqual(events.first?.incomeCategoryAllocations.reduce(0) { $0 + $1.amount } ?? 0, income)
            let decoded = try JSONDecoder().decode(AppBudgetState.self, from: JSONEncoder().encode(state))
            XCTAssertEqual(decoded, state)
            CoreBudgetEngine().rolloverIfNeeded(to: BudgetPeriod(year: 2026, month: 10), in: &state)
            XCTAssertEqual(state.periodIncomeAmount, 0)
            XCTAssertEqual(state.periodOpeningAmount, capital)
            XCTAssertEqual(state.monthlySnapshots.last?.incomeAmount, income)
            XCTAssertEqual(state.monthlySnapshots.last?.openingAmount, capital - income)
            XCTAssertEqual(BudgetStatisticsService().buildSummary(from: AppBudgetPresentationAdapter.historyEvents(from: state)).totalIncome, income)
        }
    }

    func testBalancesMatchPreviewAcrossStrategiesCapitalAndCushionPolicies() throws {
        for strategy in StartStrategyType.allCases {
            for capital in [-50_000.0, 0, 10_000, 120_000, 400_000, 2_000_000] {
                do {
                    let preview = makePreview(capital: capital, strategy: strategy)
                    let state = try factory.makeState(from: preview, for: period)

                    XCTAssertEqual(state.domesticRemainingAmount, max(0, capital), accuracy: 0.001)
                    XCTAssertTrue(state.hasValidInvariants)
                    XCTAssertTrue(state.hasValidAllocationPlan)
                    for (type, category) in [(Smart_money.ExpenseCategoryType.essentials, state.essentials), (.wants, state.wants)] {
                        let source = try XCTUnwrap(preview.distribution.categoryAllocations.first { $0.type == type })
                        XCTAssertEqual(category.id, source.id)
                        XCTAssertEqual(category.allocationPercentage, source.percentage)
                        XCTAssertEqual(category.availableAmount, source.availableAmount)
                        XCTAssertEqual(category.remainingAmount, source.remainingAmount)
                        XCTAssertEqual(category.periodIncomeAmount, source.monthlyIncomeAmount)
                        XCTAssertEqual(category.cards.map(\.id), source.subcategoryAllocations.map(\.id))
                    }
                    let sourceAccounts = try XCTUnwrap(preview.distribution.categoryAllocations.first { $0.type == .savings })
                    XCTAssertEqual(state.finance.accounts.map(\.id), sourceAccounts.subcategoryAllocations.map(\.id))
                    XCTAssertEqual(state.finance.accounts.map(\.balanceAmount), sourceAccounts.subcategoryAllocations.map(\.remainingAmount))
                    XCTAssertEqual(state.finance.accounts.map(\.targetAmount), sourceAccounts.subcategoryAllocations.map(\.targetAmount))
                }
            }
        }
    }

    func testHousingHintDoesNotReserveOrCreateCapital() throws {
        let state = try factory.makeState(from: makePreview(capital: 10_000), for: period)
        let housing = try XCTUnwrap(state.essentials.cards.first { $0.kind == .housing })
        XCTAssertEqual(housing.kind, .housing)
        XCTAssertEqual(state.essentials.housingPlannedAmount, 35_000)
        XCTAssertEqual(state.essentials.availableAmount, 5_500)
        XCTAssertEqual(housing.periodSpentAmount, 0)
        XCTAssertEqual(state.periodSpentAmount, 0)
        XCTAssertEqual(state.periodIncomeAmount, 10_000)
        XCTAssertEqual(state.periodOpeningAmount, 0)
        XCTAssertEqual(state.essentials.periodIncomeAmount, 5_500)
        XCTAssertEqual(state.wants.periodIncomeAmount, 2_000)
    }

    func testHiddenEssentialCardsAndSelectedWantsKeepTheirOrderAndIdentity() throws {
        let preview = makePreview(hasFamily: false, hasPets: false, selected: [.shopping, .travel])
        let state = try factory.makeState(from: preview, for: period)
        XCTAssertEqual(state.essentials.cards.count, 9)
        XCTAssertEqual(state.essentials.cards.first { $0.kind == .family }?.isVisible, false)
        XCTAssertEqual(state.essentials.cards.first { $0.kind == .animals }?.isVisible, false)
        XCTAssertEqual(Set(state.essentials.cards.filter(\.isRequired).map(\.kind)), [.housing, .food])
        XCTAssertEqual(state.essentials.cards.map(\.kind), ExpenseCardKind.essentialsCatalog)
        XCTAssertEqual(state.wants.cards.map(\.kind), ExpenseCardKind.wantsCatalog)
        XCTAssertEqual(
            state.wants.cards.filter(\.isVisible).map(\.kind),
            [.shopping, .travel]
        )
        let source = try XCTUnwrap(preview.distribution.categoryAllocations.first { $0.type == .essentials })
        XCTAssertEqual(state.essentials.cards.map(\.name), source.subcategoryAllocations.map(\.name))
        XCTAssertEqual(state.essentials.cards.map(\.iconName), source.subcategoryAllocations.map(\.iconName))
    }

    func testForeignCurrencyIsSeparateAndEmergencyGoalIncludesFamily() throws {
        let preview = makePreview(foreignAmount: 1_234.56)
        let state = try factory.makeState(from: preview, for: period)
        let currency = try XCTUnwrap(state.finance.foreignCurrencyAccounts.first)
        XCTAssertEqual(currency.currencyCode, "USD")
        XCTAssertEqual(currency.balanceAmount, 1_235)
        XCTAssertEqual(currency.exchangeRate, 42.5123)
        XCTAssertEqual(state.domesticRemainingAmount, 400_000)
        XCTAssertEqual(state.finance.emergencyFund?.targetAmount, preview.configuration.emergencyTarget)
        XCTAssertEqual(state.finance.emergencyFund?.targetAmount, 771_600)
    }

    func testForeignOnboardingRequiresRateInSelectedBaseCurrency() throws {
        for rate: Double? in [nil, 0, -1, 0.006125] {
            let input = StartOnboardingInput(baseCurrency: .eur, monthlyIncome: 2_000, capital: 10_000,
                housingType: .rented, housingCost: 500, hasCar: false, childrenCount: 0, petsCount: 0,
                strategy: .balance, foreignCurrency: .jpy, foreignCurrencyAmount: 20_000, foreignExchangeRate: rate)
            let preview = StartOnboardingBuilder().buildPreview(input: input)
            if rate == 0.006125 {
                let state = try factory.makeState(from: preview, for: period)
                XCTAssertEqual(state.currencyCode, "EUR")
                XCTAssertEqual(state.domesticRemainingAmount, 10_000)
                XCTAssertEqual(DashboardMonthTimeline(state: state).currentSummary.balanceAmount, 10_122.5)
            } else {
                XCTAssertNotNil(preview.validationMessage)
                XCTAssertThrowsError(try factory.makeState(from: preview, for: period))
            }
        }
    }

    func testWholeUnitRoundingIsNotRepeatedByNewEngine() throws {
        let preview = makePreview(capital: 399_999.51, income: 120_000.49)
        let state = try factory.makeState(from: preview, for: period)
        XCTAssertEqual(state.domesticRemainingAmount, 400_000)
        XCTAssertEqual(state.period, period)
    }

    func testUnrelatedPreviewAndConfigurationCannotBeCombined() {
        let first = makePreview()
        let second = makePreview()
        let mixed = StartOnboardingPreview(configuration: first.configuration, distribution: second.distribution)
        XCTAssertThrowsError(try factory.makeState(from: mixed, for: period)) {
            XCTAssertEqual($0 as? OnboardingBudgetStateError, .inconsistentPreview)
        }
    }

    func testSmallCapitalRoundingConservesEveryWholeUnit() throws {
        for strategy in StartStrategyType.allCases {
            for capital in [1.0, 2, 3, 7, 11, 101, 1_237] {
                let preview = makePreview(capital: capital, income: capital, strategy: strategy)
                let state = try factory.makeState(from: preview, for: period)
                XCTAssertEqual(state.domesticRemainingAmount, capital, accuracy: 0.001)
                let amounts = [state.essentials.availableAmount, state.wants.availableAmount,
                    ] + state.finance.accounts.map(\.balanceAmount)
                XCTAssertTrue(amounts.allSatisfy { $0 == $0.rounded() && $0 >= 0 })
            }
        }
    }

    func testInitialRoundingKeepsForeignCurrencyOutsideDomesticTotal() {
        var state = makeTestBudgetState()
        state.essentials.availableAmount = 1.65
        state.wants.availableAmount = 0.60
        state.finance.accounts = [
            FinanceAccountState(kind: .emergencyFund, name: "Подушка", iconName: "shield",
                balanceAmount: 0.75),
            FinanceAccountState(kind: .currencySavings, name: "Валюта", iconName: "dollarsign",
                balanceAmount: 100.6, currencyCode: "USD")
        ]
        InitialFormationMoneyRounder.roundState(&state)
        XCTAssertEqual(state.essentials.availableAmount, 2)
        XCTAssertEqual(state.wants.availableAmount, 0)
        XCTAssertEqual(state.finance.emergencyFund?.balanceAmount, 1)
        XCTAssertEqual(state.domesticRemainingAmount, 3)
        XCTAssertEqual(state.finance.foreignCurrencyAccounts.first?.balanceAmount, 101)
    }

    private func makePreview(
        capital: Double = 400_000,
        income: Double = 120_000,
        strategy: StartStrategyType = .balance,
        hasFamily: Bool = true,
        hasPets: Bool = true,
        selected: [Smart_money.SystemSubcategoryKey] = Smart_money.SystemSubcategoryKey.allCases,
        foreignAmount: Double = 0
    ) -> StartOnboardingPreview {
        StartOnboardingBuilder().buildPreview(
            input: StartOnboardingInput(
                monthlyIncome: income, capital: capital, housingType: .rented,
                housingCost: 35_000, hasCar: true, hasPartner: hasFamily,
                childrenCount: hasFamily ? 1 : 0, petsCount: hasPets ? 1 : 0,
                strategy: strategy,
                selectedRecommendationKeys: selected, goalTargetAmount: 100_000,
                foreignCurrencyAmount: foreignAmount,
                foreignExchangeRate: foreignAmount > 0 ? 42.5123 : nil
            )
        )
    }

    func testStrategyPreviewUsesOnlyMonthlyIncomeRegardlessOfStartingCapital() throws {
        let builder = StartOnboardingBuilder()
        for capital in [0.0, 50_000, 500_000, 1_000_000] {
            let draft = builder.buildPreview(input: queueInput(capital: capital), finalizesBudget: false)
            XCTAssertFalse(draft.isFinalized)
            let amounts = draft.distribution.categoryAllocations.map(\.remainingAmount)
            XCTAssertEqual(amounts, [55_000, 20_000, 25_000])
            XCTAssertThrowsError(try factory.makeState(from: draft, for: period))
        }
    }

    func testFinalizationFillsGoalOnlyWhenUserSelectedIt() throws {
        let builder = StartOnboardingBuilder()
        let withoutGoal = try factory.makeState(from: builder.buildPreview(
            input: queueInput(capital: 500_000)), for: period)
        let withGoal = try factory.makeState(from: builder.buildPreview(
            input: queueInput(capital: 500_000, includesGoal: true)), for: period)
        XCTAssertEqual(withoutGoal.finance.emergencyFund?.balanceAmount, 186_000)
        XCTAssertEqual(withGoal.finance.emergencyFund?.balanceAmount, 186_000)
        XCTAssertNil(withoutGoal.finance.accounts.first { $0.kind == .goal })
        XCTAssertEqual(withGoal.finance.accounts.first { $0.kind == .goal }?.balanceAmount, 100_000)
        XCTAssertEqual(withGoal.essentials.availableAmount, 55_000)
        XCTAssertEqual(withGoal.wants.availableAmount, 20_000)
        XCTAssertEqual(withGoal.finance.accounts.first { $0.kind == .savings }?.balanceAmount, 139_000)
        XCTAssertEqual(withoutGoal.finance.accounts.first { $0.kind == .savings }?.balanceAmount, 239_000)
        for state in [withGoal, withoutGoal] {
            XCTAssertEqual(state.domesticRemainingAmount, 500_000)
            XCTAssertEqual(state.finance.unallocatedAmount, 0)
            XCTAssertEqual(state.periodIncomeAmount, 100_000)
            XCTAssertTrue(state.history.isEmpty)
        }
        XCTAssertEqual(withoutGoal.essentials.availableAmount, withGoal.essentials.availableAmount)
    }

    func testZeroEmergencyTargetDoesNotBecomeUnlimitedAccount() throws {
        let input = StartOnboardingInput(monthlyIncome: 0, capital: 1_000,
            housingType: .owned, housingCost: 0, hasCar: false, childrenCount: 0,
            petsCount: 0, strategy: .balance)
        let state = try factory.makeState(from: StartOnboardingBuilder().buildPreview(input: input), for: period)
        XCTAssertEqual(state.finance.emergencyFund?.balanceAmount, 0)
        XCTAssertEqual(state.finance.emergencyFund?.targetAmount, 0)
        XCTAssertEqual(state.finance.accounts.first { $0.kind == .savings }?.balanceAmount, 1_000)
        XCTAssertEqual(state.finance.unallocatedAmount, 0)
    }

    func testStandardFinanceCatalogContainsOnlyCushionGoalCurrencyAndConditionalObligations() {
        let definitions = SystemCardCatalog.standard.definitions.filter { $0.categoryType == .savings }
        XCTAssertEqual(Set(definitions.map(\.systemKey)), [.emergencyFund, .goal, .currency, .savings])
        XCTAssertEqual(Set(SystemCardCatalog.standard.recommendedDefinitions(for: .savings).map(\.systemKey)), [.goal])
    }

    func testCurrencyIsAlwaysActiveWithoutInitialCurrencyOrRecommendationSelection() throws {
        let preview = makePreview(selected: [], foreignAmount: 0)
        let descriptor = try XCTUnwrap(StartOnboardingBuilder()
            .onboardingCardDescriptors(for: preview.configuration.input).first { $0.systemKey == .currency })
        XCTAssertTrue(descriptor.isActive)
        XCTAssertTrue(descriptor.isVisible)
        XCTAssertFalse(descriptor.isRecommended)
        let state = try factory.makeState(from: preview, for: period)
        let currency = try XCTUnwrap(state.finance.foreignCurrencyAccounts.first)
        XCTAssertTrue(currency.isVisible)
        XCTAssertEqual(currency.balanceAmount, 0)
        XCTAssertEqual(currency.currencyCode, "USD")
        let vm = AppBudgetViewModel(store: BudgetTestStore(state: state))
        XCTAssertThrowsError(try vm.removeExpenseCard(category: .essentials, id: currency.id))
        XCTAssertEqual(vm.state, state)
    }

    func testSelectedBaseCurrencyFlowsFromOnboardingIntoWholeBudget() throws {
        let input = StartOnboardingInput(
            baseCurrency: .byn,
            monthlyIncome: 5_000,
            capital: 10_000,
            housingType: .owned,
            housingCost: 1_000,
            hasCar: false,
            childrenCount: 0,
            petsCount: 0,
            strategy: .balance
        )
        let preview = StartOnboardingBuilder().buildPreview(input: input)
        XCTAssertEqual(preview.configuration.input.baseCurrency, .byn)
        XCTAssertEqual(preview.configuration.settings.currencyCode, "BYN")

        let state = try factory.makeState(from: preview, for: period)
        XCTAssertEqual(state.currencyCode, "BYN")
        XCTAssertTrue(AppCurrencyFormatter.string(state.essentials.availableAmount, currencyCode: state.currencyCode).contains("Br"))
    }

    func testMultipleNamedGoalsKeepIdentityAndSavingsIsAlwaysPresent() throws {
        let first = StartGoalInput(name: "Автомобиль", targetAmount: 100_000)
        let second = StartGoalInput(name: "Обучение", targetAmount: 200_000)
        let input = StartOnboardingInput(
            monthlyIncome: 100_000, capital: 500_000,
            housingType: .owned, housingCost: 10_000,
            hasCar: false, childrenCount: 0, petsCount: 0,
            strategy: .balance, goals: [first, second]
        )

        let state = try factory.makeState(
            from: StartOnboardingBuilder().buildPreview(input: input),
            for: period
        )
        let goals = state.finance.accounts.filter { $0.kind == .goal }
        XCTAssertEqual(goals.map(\.id), [first.id, second.id])
        XCTAssertEqual(goals.map(\.name), ["Автомобиль", "Обучение"])
        XCTAssertEqual(goals.map(\.targetAmount), [100_000, 200_000])
        XCTAssertEqual(goals.map(\.balanceAmount), [89_500, 89_500])
        let savings = try XCTUnwrap(state.finance.accounts.first { $0.kind == .savings })
        XCTAssertTrue(savings.isVisible)
        XCTAssertEqual(savings.balanceAmount, 0)
    }

    private func queueInput(capital: Double, includesGoal: Bool = false) -> StartOnboardingInput {
        StartOnboardingInput(monthlyIncome: 100_000, capital: capital,
            housingType: .owned, housingCost: 0, hasCar: false, childrenCount: 0,
            petsCount: 0, strategy: .balance,
            selectedRecommendationKeys: includesGoal ? [.goal] : [], goalTargetAmount: 100_000)
    }
}
