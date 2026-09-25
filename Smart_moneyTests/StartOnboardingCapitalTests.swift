import XCTest
@testable import Smart_money

@MainActor
/// Интеграционные контракты действующей модели общего бюджета категорий.
final class CurrentBudgetModelIntegrationTests: XCTestCase {
    func testOnboardingHasOneThreeStepRoute() {
        XCTAssertEqual(Smart_money.StartOnboardingStep.steps, [.finances, .strategy, .cards])
    }

    func testDefaultSettingsUseSharedBudgetsAndPersistNoMode() throws {
        let settings = Smart_money.BudgetSettings()
        let essentials = try XCTUnwrap(settings.categories.first { $0.type == .essentials })
        let wants = try XCTUnwrap(settings.categories.first { $0.type == .wants })
        let finances = try XCTUnwrap(settings.categories.first { $0.type == .savings })
        XCTAssertEqual(essentials.budgetBehavior, .sharedPool)
        XCTAssertEqual(essentials.subcategories.count, 9)
        XCTAssertEqual(
            Set(essentials.subcategories.filter(\.isRequired).compactMap(\.systemKey)),
            [.housing, .food]
        )
        XCTAssertEqual(
            Set(essentials.subcategories.filter { !$0.isVisible }.compactMap(\.systemKey)),
            [.children, .animals]
        )
        XCTAssertEqual(wants.budgetBehavior, .sharedPool)
        XCTAssertTrue(wants.subcategories.isEmpty)
        XCTAssertEqual(finances.budgetBehavior, .allocatedToCards)
        XCTAssertTrue(finances.subcategories.allSatisfy { $0.moneyBehavior == .financeAccount })
        let data = try JSONEncoder().encode(settings)
        let object = try XCTUnwrap(JSONSerialization.jsonObject(with: data) as? [String: Any])
        XCTAssertNil(object["budgetMode"])
        XCTAssertEqual(try JSONDecoder().decode(Smart_money.BudgetSettings.self, from: data), settings)
    }

    func testInitialDistributionSplitsCapitalIntoIncomeAndOpeningBalance() throws {
        let input = makeInput(monthlyIncome: 120_000, capital: 400_000)
        let preview = Smart_money.StartOnboardingBuilder().buildPreview(input: input)

        XCTAssertEqual(preview.configuration.initialDistributionAmount, 120_000, accuracy: 0.0001)
        XCTAssertEqual(preview.configuration.initialDistributionShortfall, 0, accuracy: 0.0001)
        XCTAssertEqual(categoryAmount(.essentials, in: preview.distribution), 72_000, accuracy: 0.0001)
        XCTAssertEqual(categoryAmount(.wants, in: preview.distribution), 18_000, accuracy: 0.0001)
        XCTAssertEqual(categoryAmount(.savings, in: preview.distribution), 310_000, accuracy: 0.0001)

        let viewModel = makeViewModel()
        try! viewModel.completeOnboarding(preview, for: BudgetPeriod(date: Date()))

        XCTAssertEqual(viewModel.state?.periodIncomeAmount ?? -1, 120_000, accuracy: 0.0001)
        XCTAssertEqual(viewModel.state?.periodOpeningAmount, 280_000)
        XCTAssertEqual(viewModel.lastIncomeAmount, 120_000, accuracy: 0.0001)
        XCTAssertEqual(viewModel.historyEvents.count, 1)

        let displayedInitialIncome = viewModel.distribution.categoryAllocations
            .reduce(0) { $0 + $1.monthlyIncomeAmount }
        XCTAssertEqual(displayedInitialIncome, 120_000, accuracy: 0.0001)
    }

    func testInitialDistributionIsLimitedByAvailableCapital() {
        let input = makeInput(monthlyIncome: 120_000, capital: 50_000)
        let preview = Smart_money.StartOnboardingBuilder().buildPreview(input: input)

        XCTAssertEqual(preview.configuration.initialDistributionAmount, 50_000, accuracy: 0.0001)
        XCTAssertEqual(preview.configuration.initialDistributionShortfall, 70_000, accuracy: 0.0001)

        let distributedAmount = preview.distribution.categoryAllocations
            .reduce(0) { $0 + $1.allocatedAmount }
        XCTAssertEqual(distributedAmount, 50_000, accuracy: 0.0001)

        let viewModel = makeViewModel()
        try! viewModel.completeOnboarding(preview, for: BudgetPeriod(date: Date()))

        XCTAssertEqual(viewModel.state?.periodIncomeAmount ?? -1, 50_000, accuracy: 0.0001)
        XCTAssertEqual(viewModel.state?.periodOpeningAmount, 0)
        XCTAssertEqual(viewModel.historyEvents.count, 1)
    }

    func testCategoryPoolModeAssignsSharedPoolReserveTrackerAndFinanceBehaviors() throws {
        let settings = Smart_money.StartOnboardingBuilder()
            .buildPreview(input: makeBehaviorInput())
            .configuration
            .settings


        let essentials = try XCTUnwrap(
            settings.categories.first(where: { $0.type == .essentials })
        )
        let wants = try XCTUnwrap(
            settings.categories.first(where: { $0.type == .wants })
        )
        let savings = try XCTUnwrap(
            settings.categories.first(where: { $0.type == .savings })
        )

        XCTAssertEqual(essentials.budgetBehavior, .sharedPool)
        XCTAssertEqual(wants.budgetBehavior, .sharedPool)
        XCTAssertEqual(savings.budgetBehavior, .allocatedToCards)

        XCTAssertEqual(
            essentials.subcategories.first(where: { $0.systemKey == .housing })?.moneyBehavior,
            .expenseTracker
        )
        XCTAssertEqual(
            essentials.subcategories.first(where: { $0.systemKey == .food })?.moneyBehavior,
            .expenseTracker
        )
        XCTAssertEqual(
            settings.recommendationTemplates.first(where: { $0.systemKey == .shopping })?.moneyBehavior,
            .expenseTracker
        )
        XCTAssertTrue(wants.subcategories.isEmpty)
        XCTAssertTrue(
            savings.subcategories.allSatisfy { $0.moneyBehavior == .financeAccount }
        )

        XCTAssertTrue(settings.categories.flatMap(\.subcategories).allSatisfy(\.isSystem))
    }

    func testSelectedBudgetModeAndBehaviorsSurviveSettingsRoundTrip() throws {
        let settings = Smart_money.StartOnboardingBuilder()
            .buildPreview(input: makeBehaviorInput())
            .configuration
            .settings

        let data = try JSONEncoder().encode(settings)
        let decoded = try JSONDecoder().decode(Smart_money.BudgetSettings.self, from: data)

        XCTAssertEqual(decoded.categories, settings.categories)
        XCTAssertEqual(decoded.recommendationTemplates, settings.recommendationTemplates)
    }

    func testCategoryPoolKeepsAllMoneyAvailableWithHousingHint() throws {
        let preview = Smart_money.StartOnboardingBuilder()
            .buildPreview(input: makePoolInput())
        let essentials = try XCTUnwrap(
            preview.distribution.categoryAllocations.first(where: { $0.type == .essentials })
        )
        let wants = try XCTUnwrap(
            preview.distribution.categoryAllocations.first(where: { $0.type == .wants })
        )
        let food = try XCTUnwrap(
            essentials.subcategoryAllocations.first(where: { $0.systemKey == .food })
        )
        let housing = try XCTUnwrap(
            essentials.subcategoryAllocations.first(where: { $0.systemKey == .housing })
        )

        XCTAssertEqual(essentials.allocatedAmount, 55_000, accuracy: 0.0001)
        XCTAssertEqual(essentials.availableAmount, 55_000, accuracy: 0.0001)
        XCTAssertEqual(essentials.reservedAmount, 0, accuracy: 0.0001)
        XCTAssertEqual(essentials.remainingAmount, 55_000, accuracy: 0.0001)
        XCTAssertEqual(housing.allocatedAmount, 0, accuracy: 0.0001)
        XCTAssertEqual(housing.remainingAmount, 0, accuracy: 0.0001)
        XCTAssertEqual(food.allocatedAmount, 0, accuracy: 0.0001)
        XCTAssertEqual(wants.availableAmount, 20_000, accuracy: 0.0001)
        XCTAssertEqual(wants.reservedAmount, 0, accuracy: 0.0001)
    }

    func testCategoryPoolExpenseMovesMoneyFromCategoryToSelectedCard() throws {
        let viewModel = makePoolViewModel()
        let foodID = try subcategoryID(.food, in: viewModel)

        XCTAssertNoThrow(try viewModel.registerExpense(
                category: .essentials,
                cardID: foodID,
                amount: 5_000, for: BudgetPeriod(date: Date()))
        )

        let essentials = try category(.essentials, in: viewModel)
        let food = try XCTUnwrap(
            essentials.subcategoryAllocations.first(where: { $0.id == foodID })
        )
        XCTAssertEqual(essentials.availableAmount, 50_000, accuracy: 0.0001)
        XCTAssertEqual(essentials.reservedAmount, 0, accuracy: 0.0001)
        XCTAssertEqual(essentials.spentAmount, 5_000, accuracy: 0.0001)
        XCTAssertEqual(essentials.remainingAmount, 50_000, accuracy: 0.0001)
        XCTAssertEqual(food.allocatedAmount, 5_000, accuracy: 0.0001)
        XCTAssertEqual(food.spentAmount, 5_000, accuracy: 0.0001)
        XCTAssertEqual(food.remainingAmount, 0, accuracy: 0.0001)
    }

    func testFoodCanUseEntireEssentialsBalanceDespiteHousingHint() throws {
        let viewModel = makePoolViewModel()
        let foodID = try subcategoryID(.food, in: viewModel)
        XCTAssertNoThrow(try viewModel.registerExpense(
            category: .essentials, cardID: foodID, amount: 55_000, for: BudgetPeriod(date: Date())))
        let essentials = try category(.essentials, in: viewModel)
        XCTAssertEqual(essentials.availableAmount, 0)
        XCTAssertEqual(essentials.housingPlannedAmount, 20_000)
        XCTAssertEqual(essentials.spentAmount, 55_000)
    }

    func testHousingExpenseUsesSharedCategoryBudget() throws {
        let viewModel = makePoolViewModel()
        let housingID = try subcategoryID(.housing, in: viewModel)

        XCTAssertNoThrow(try viewModel.registerExpense(
                category: .essentials,
                cardID: housingID,
                amount: 22_000, for: BudgetPeriod(date: Date()))
        )

        let essentials = try category(.essentials, in: viewModel)
        let housing = try XCTUnwrap(
            essentials.subcategoryAllocations.first(where: { $0.id == housingID })
        )
        XCTAssertEqual(essentials.availableAmount, 33_000, accuracy: 0.0001)
        XCTAssertEqual(essentials.reservedAmount, 0, accuracy: 0.0001)
        XCTAssertEqual(essentials.spentAmount, 22_000, accuracy: 0.0001)
        XCTAssertEqual(housing.allocatedAmount, 22_000, accuracy: 0.0001)
        XCTAssertEqual(housing.spentAmount, 22_000, accuracy: 0.0001)
        XCTAssertEqual(housing.remainingAmount, 0, accuracy: 0.0001)
    }

    func testCategoryPoolRecordsOverdraftExpense() throws {
        let viewModel = makePoolViewModel(capital: 200_000)
        let foodID = try subcategoryID(.food, in: viewModel)

        XCTAssertNoThrow(try viewModel.registerExpense(
                category: .essentials,
                cardID: foodID,
                amount: 55_001, for: BudgetPeriod(date: Date()))
        )

        let essentials = try category(.essentials, in: viewModel)
        XCTAssertEqual(essentials.availableAmount, -1, accuracy: 0.0001)
        XCTAssertEqual(essentials.reservedAmount, 0, accuracy: 0.0001)
        XCTAssertEqual(viewModel.historyEvents.count, 2)
    }

    func testRevertingCategoryPoolExpenseRestoresCategoryAndCard() throws {
        let viewModel = makePoolViewModel()
        let foodID = try subcategoryID(.food, in: viewModel)
        XCTAssertNoThrow(try viewModel.registerExpense(
                category: .essentials,
                cardID: foodID,
                amount: 5_000, for: BudgetPeriod(date: Date()))
        )
        let expenseID = try XCTUnwrap(viewModel.historyEvents.first?.id)

        XCTAssertNoThrow(try viewModel.undoHistoryEntry(id: expenseID))

        let essentials = try category(.essentials, in: viewModel)
        let food = try XCTUnwrap(
            essentials.subcategoryAllocations.first(where: { $0.id == foodID })
        )
        XCTAssertEqual(essentials.availableAmount, 55_000, accuracy: 0.0001)
        XCTAssertEqual(essentials.reservedAmount, 0, accuracy: 0.0001)
        XCTAssertEqual(essentials.spentAmount, 0, accuracy: 0.0001)
        XCTAssertEqual(food.allocatedAmount, 0, accuracy: 0.0001)
        XCTAssertEqual(food.spentAmount, 0, accuracy: 0.0001)
        XCTAssertEqual(viewModel.historyEvents.count, 1)
    }

    func testNextIncomeCreditsEntireCategoryShare() throws {
        let viewModel = makePoolViewModel()
        let housingID = try subcategoryID(.housing, in: viewModel)
        XCTAssertNoThrow(try viewModel.registerExpense(
                category: .essentials,
                cardID: housingID,
                amount: 5_000, for: BudgetPeriod(date: Date()))
        )

        try viewModel.addIncome(100_000, for: BudgetPeriod(date: Date()))

        let essentials = try category(.essentials, in: viewModel)
        let housing = try XCTUnwrap(
            essentials.subcategoryAllocations.first(where: { $0.id == housingID })
        )
        XCTAssertEqual(essentials.availableAmount, 105_000, accuracy: 0.0001)
        XCTAssertEqual(essentials.reservedAmount, 0, accuracy: 0.0001)
        XCTAssertEqual(housing.remainingAmount, 0, accuracy: 0.0001)
    }

    func testCategoryPoolStateSurvivesPersistenceRoundTrip() throws {
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: directory) }
        let store = AppBudgetStateStore(directoryURL: directory)
        let viewModel = AppBudgetViewModel(store: store)
        let preview = StartOnboardingBuilder().buildPreview(input: makePoolInput())
        try viewModel.completeOnboarding(preview, for: BudgetPeriod(date: Date()))
        let foodID = try subcategoryID(.food, in: viewModel)
        XCTAssertNoThrow(try viewModel.registerExpense(
            category: .essentials, cardID: foodID, amount: 5_000, for: BudgetPeriod(date: Date())))
        viewModel.flushPendingPersistence()
        let restoredViewModel = AppBudgetViewModel(store: AppBudgetStateStore(directoryURL: directory))

        let restoredEssentials = try category(.essentials, in: restoredViewModel)
        let restoredFood = try XCTUnwrap(
            restoredEssentials.subcategoryAllocations.first(where: { $0.id == foodID })
        )
        XCTAssertEqual(restoredEssentials.availableAmount, 50_000, accuracy: 0.0001)
        XCTAssertEqual(restoredEssentials.reservedAmount, 0, accuracy: 0.0001)
        XCTAssertEqual(restoredFood.spentAmount, 5_000, accuracy: 0.0001)
    }

    func testEssentialsRejectCustomCardsBecauseCategoryIsFixed() throws {
        let viewModel = makePoolViewModel()
        let initialEssentials = try category(.essentials, in: viewModel)

        XCTAssertThrowsError(try viewModel.addCustomSubcategory(
            categoryType: .essentials,
            name: "Кофе",
            iconName: "cup.and.saucer.fill")) {
            XCTAssertEqual($0 as? AddSubcategoryError, .categoryIsFixed)
        }

        let updatedEssentials = try category(.essentials, in: viewModel)
        XCTAssertEqual(updatedEssentials.subcategoryAllocations.count, initialEssentials.subcategoryAllocations.count)
        XCTAssertEqual(
            updatedEssentials.availableAmount,
            initialEssentials.availableAmount,
            accuracy: 0.0001
        )
        XCTAssertEqual(
            updatedEssentials.reservedAmount,
            initialEssentials.reservedAmount,
            accuracy: 0.0001
        )
    }

    func testPoolCardsAndRecommendationsHaveNoAllocationParameters() throws {
        let builder = Smart_money.StartOnboardingBuilder()
        let input = makeBehaviorInput()
        let preview = builder.buildPreview(input: input)
        let settings = try JSONDecoder().decode(
            Smart_money.BudgetSettings.self,
            from: JSONEncoder().encode(preview.configuration.settings)
        )
        for card in settings.categories.flatMap(\.subcategories) where card.moneyBehavior == .expenseTracker {
            XCTAssertEqual(card.percentage, 0)
            XCTAssertNil(card.fixedMinimumPercentage)
            XCTAssertNil(card.minLimit)
            XCTAssertNil(card.maxLimit)
            XCTAssertFalse(card.requiresMinimumAmount)
        }
        for card in builder.onboardingCardDescriptors(for: input) where card.moneyBehavior == .expenseTracker {
            XCTAssertEqual(card.basePercentage, 0)
            XCTAssertEqual(card.minLimit, 0)
            XCTAssertNil(card.maxLimit)
        }
        for card in settings.recommendationTemplates where card.moneyBehavior == .expenseTracker {
            XCTAssertEqual(card.percentage, 0)
            XCTAssertNil(card.minLimit)
            XCTAssertNil(card.maxLimit)
        }
        XCTAssertEqual(preview.configuration.emergencyTarget, 306_000)
    }

    func testPoolTrackersCanBeAddedAndEditedWithoutPercentage() throws {
        let viewModel = makePoolViewModel()
        let before = try category(.wants, in: viewModel)
        for index in 0..<105 {
            let id = try viewModel.addCustomSubcategory(
                categoryType: .wants, name: "Расход \(index)", iconName: "cart.fill")
            try viewModel.updateExpenseCard(
                category: .wants, id: id, name: "Новая \(index)",
                icon: "gift.fill")
            let card = try XCTUnwrap(viewModel.settings.categories.flatMap(\.subcategories).first { $0.id == id })
            XCTAssertEqual(card.name, "Новая \(index)")
            XCTAssertEqual(card.percentage, 0)
            XCTAssertNil(card.minLimit)
            XCTAssertNil(card.maxLimit)
        }
        XCTAssertEqual(try category(.wants, in: viewModel).availableAmount, before.availableAmount)
    }

    func testAllCapitalAmountsAreFullyDistributedOnLaunch() throws {
        for capital in [-20_000.0, 0, 50_000, 100_001, 100_002, 100_003, 200_000, 400_000, 400_001, 1_000_001] {
            let preview = StartOnboardingBuilder().buildPreview(input: makePoolInput(capital: capital))
            let viewModel = makeViewModel()
            try viewModel.completeOnboarding(preview, for: BudgetPeriod(date: Date()))
            XCTAssertEqual(viewModel.state?.domesticRemainingAmount ?? -1, max(0, capital), accuracy: 0.01)
            XCTAssertEqual(viewModel.state?.finance.unallocatedAmount, 0)
            XCTAssertEqual(viewModel.state?.periodIncomeAmount, min(max(0, capital), preview.configuration.input.monthlyIncome))
            XCTAssertEqual(viewModel.historyEvents.count, capital > 0 ? 1 : 0)
        }
    }

    func testCushionTopUpUsesAvailableCapitalAndSurvivesRestart() throws {
        let input = makePoolInput(
            capital: 500_000, monthlyIncome: 140_000,
            housingCost: 48_700, strategy: .capitalGrowth
        )
        let builder = Smart_money.StartOnboardingBuilder()
        let before = builder.buildPreview(input: input, finalizesBudget: false)
        let cushionBefore = try XCTUnwrap(before.distribution.categoryAllocations
            .flatMap(\.subcategoryAllocations).first { $0.systemKey == .emergencyFund })
        XCTAssertEqual(cushionBefore.deficitAmount, 503_600)
        let preview = builder.buildPreview(
            input: input,
            finalizesBudget: true
        )
        let finances = try XCTUnwrap(preview.distribution.categoryAllocations.first { $0.type == .savings })
        for type: Smart_money.ExpenseCategoryType in [.essentials, .wants] {
            XCTAssertEqual(categoryAmount(type, in: before.distribution), categoryAmount(type, in: preview.distribution))
        }
        XCTAssertEqual(finances.allocatedAmount, 409_000)
        XCTAssertEqual(categoryAmount(.essentials, in: preview.distribution), 70_000)
        XCTAssertEqual(categoryAmount(.wants, in: preview.distribution), 21_000)
        XCTAssertEqual(finances.subcategoryAllocations.first { $0.systemKey == .emergencyFund }?.remainingAmount, 409_000)

        let directory = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: directory) }
        func newViewModel() -> AppBudgetViewModel {
            AppBudgetViewModel(store: AppBudgetStateStore(directoryURL: directory))
        }
        let viewModel = newViewModel()
        try! viewModel.completeOnboarding(preview, for: BudgetPeriod(date: Date()))
        let launchedFinances = try category(.savings, in: viewModel)
        XCTAssertEqual(launchedFinances.monthlyIncomeAmount, 49_000)
        viewModel.flushPendingPersistence()
        let restored = newViewModel()
        XCTAssertEqual(try category(.savings, in: restored), launchedFinances)
        XCTAssertEqual(restored.historyEvents.count, 1)

        try restored.addIncome(1_000, for: BudgetPeriod(date: Date()))
        XCTAssertEqual(try category(.savings, in: restored).subcategoryAllocations
            .first { $0.systemKey == .emergencyFund }?.remainingAmount, 409_350)
    }

    private func makeInput(
        monthlyIncome: Double,
        capital: Double
    ) -> Smart_money.StartOnboardingInput {
        Smart_money.StartOnboardingInput(
            monthlyIncome: monthlyIncome,
            capital: capital,
            housingType: .rented,
            housingCost: 20_000,
            hasCar: false,
            childrenCount: 0,
            petsCount: 0,
            strategy: .stability
        )
    }

    private func makeBehaviorInput() -> Smart_money.StartOnboardingInput {
        Smart_money.StartOnboardingInput(
            monthlyIncome: 100_000,
            capital: 100_000,
            housingType: .rented,
            housingCost: 20_000,
            hasCar: false,
            childrenCount: 0,
            petsCount: 0,
            strategy: .balance,
            selectedRecommendationKeys: []
        )
    }

    func testWantsStartEmptyAndOnlySelectedRecommendationsBecomeCards() throws {
        let builder = Smart_money.StartOnboardingBuilder()
        let empty = builder.buildPreview(input: makePoolInput())
        let wants = try XCTUnwrap(empty.configuration.settings.categories.first { $0.type == .wants })
        XCTAssertTrue(wants.subcategories.isEmpty)
        XCTAssertEqual(categoryAmount(.wants, in: empty.distribution), 20_000)
        for key: Smart_money.SystemSubcategoryKey in [.shopping, .entertainment] {
            XCTAssertTrue(empty.configuration.settings.recommendationTemplates.contains { $0.systemKey == key })
        }

        let selected = builder.buildPreview(input: makePoolInput(selectedRecommendations: [.shopping, .entertainment]))
        let selectedWants = try XCTUnwrap(selected.configuration.settings.categories.first { $0.type == .wants })
        XCTAssertEqual(Set(selectedWants.subcategories.compactMap(\.systemKey)), [.shopping, .entertainment])
        XCTAssertTrue(selectedWants.subcategories.allSatisfy { !$0.isRequired && $0.moneyBehavior == .expenseTracker })
        XCTAssertEqual(categoryAmount(.wants, in: selected.distribution), 20_000)

        let viewModel = makeViewModel()
        try! viewModel.completeOnboarding(empty, for: BudgetPeriod(date: Date()))
        XCTAssertTrue(try viewModel.setExpenseCardVisibility(true, cardID: subcategoryID(.shopping, in: viewModel), in: .wants))
        XCTAssertTrue(try viewModel.setExpenseCardVisibility(true, cardID: subcategoryID(.entertainment, in: viewModel), in: .wants))
        XCTAssertFalse(try viewModel.setExpenseCardVisibility(true, cardID: subcategoryID(.shopping, in: viewModel), in: .wants))
        XCTAssertEqual(try category(.wants, in: viewModel).availableAmount, 20_000)


    }

    func testPoolOnboardingCreatesHousingHintAndOrdinaryTracker() throws {
        let builder = Smart_money.StartOnboardingBuilder()
        let input = makePoolInput()
        let preview = builder.buildPreview(input: input)
        let essentials = try XCTUnwrap(preview.configuration.settings.categories.first { $0.type == .essentials })
        let housing = try XCTUnwrap(essentials.subcategories.first { $0.systemKey == .housing })
        let housingDescriptor = try XCTUnwrap(
            builder.onboardingCardDescriptors(for: input).first { $0.systemKey == .housing }
        )
        let communicationsDescriptor = try XCTUnwrap(
            builder.onboardingCardDescriptors(for: input).first { $0.systemKey == .communications }
        )
        XCTAssertEqual(housing.name, "Проживание")
        XCTAssertEqual(housingDescriptor.note, "Аренда, налоги, коммунальные.")
        XCTAssertEqual(communicationsDescriptor.name, "Связь и интернет")
        XCTAssertEqual(
            communicationsDescriptor.note,
            "Мобильная связь, домашний интернет и необходимые цифровые сервисы"
        )
        XCTAssertEqual(housing.moneyBehavior, .expenseTracker)
        XCTAssertNil(housing.minLimit)
        XCTAssertEqual(essentials.housingPlannedAmount, 20_000)
        let household = try XCTUnwrap(essentials.subcategories.first { $0.systemKey == .household })
        XCTAssertEqual(household.name, "Бытовые расходы")
        XCTAssertEqual(household.moneyBehavior, .expenseTracker)
        XCTAssertNil(household.minLimit)
        XCTAssertEqual(household.percentage, 0)
        let viewModel = makeViewModel()
        try! viewModel.completeOnboarding(preview, for: BudgetPeriod(date: Date()))
        let initialHousing = try XCTUnwrap(
            category(.essentials, in: viewModel).subcategoryAllocations.first { $0.id == housing.id }
        )
        XCTAssertEqual(initialHousing.allocatedAmount, 0)
        XCTAssertEqual(initialHousing.spentAmount, 0)
        XCTAssertEqual(try category(.essentials, in: viewModel).reservedAmount, 0)
        XCTAssertNoThrow(try viewModel.registerExpense(
            category: .essentials, cardID: household.id, amount: 500, for: BudgetPeriod(date: Date())))
        XCTAssertEqual(try category(.essentials, in: viewModel).availableAmount, 54_500)
        XCTAssertEqual(try category(.essentials, in: viewModel).reservedAmount, 0)

        XCTAssertNoThrow(try viewModel.registerExpense(
            category: .essentials, cardID: housing.id, amount: 7_500, for: BudgetPeriod(date: Date())))
        let afterHousingExpense = try category(.essentials, in: viewModel)
        let housingAfterExpense = try XCTUnwrap(
            afterHousingExpense.subcategoryAllocations.first { $0.id == housing.id }
        )
        XCTAssertEqual(afterHousingExpense.reservedAmount, 0)
        XCTAssertEqual(afterHousingExpense.availableAmount, 47_000)
        XCTAssertEqual(housingAfterExpense.allocatedAmount, 7_500)
        XCTAssertEqual(housingAfterExpense.spentAmount, 7_500)
        XCTAssertEqual(housingAfterExpense.remainingAmount, 0)
        let housingExpense = try XCTUnwrap(
            viewModel.historyEvents.first { $0.type == .expense && $0.subcategoryID == housing.id }
        )
        XCTAssertNoThrow(try viewModel.undoHistoryEntry(id: housingExpense.id))
        let afterRevert = try category(.essentials, in: viewModel)
        let housingAfterRevert = try XCTUnwrap(
            afterRevert.subcategoryAllocations.first { $0.id == housing.id }
        )
        XCTAssertEqual(afterRevert.reservedAmount, 0)
        XCTAssertEqual(housingAfterRevert.allocatedAmount, 0)
        XCTAssertEqual(housingAfterRevert.spentAmount, 0)
        XCTAssertNoThrow(try viewModel.registerExpense(
            category: .essentials, cardID: household.id, amount: 54_501, for: BudgetPeriod(date: Date())))
    }

    func testPartnerAndIncomeChangeEmergencyFundAndFamilyCardName() throws {
        let builder = Smart_money.StartOnboardingBuilder()
        let alone = builder.buildPreview(input: makePoolInput())
        let withPartner = builder.buildPreview(input: makePoolInput(hasPartner: true))
        let withChild = builder.buildPreview(input: makePoolInput(childrenCount: 1))
        let family = builder.buildPreview(input: makePoolInput(hasPartner: true, childrenCount: 1))
        let higherIncome = builder.buildPreview(input: makePoolInput(monthlyIncome: 120_000))

        XCTAssertEqual(alone.configuration.emergencyTarget, 306_000)
        XCTAssertEqual(withPartner.configuration.emergencyTarget, 450_000)
        XCTAssertEqual(withChild.configuration.emergencyTarget, 384_000)
        XCTAssertEqual(family.configuration.emergencyTarget, 528_000)
        XCTAssertEqual(higherIncome.configuration.emergencyTarget, 343_200)
        XCTAssertGreaterThan(withPartner.configuration.emergencyTarget, alone.configuration.emergencyTarget)
        XCTAssertGreaterThan(higherIncome.configuration.emergencyTarget, alone.configuration.emergencyTarget)

        func familyCardName(in preview: Smart_money.StartOnboardingPreview) -> String? {
            preview.configuration.settings.categories
                .flatMap(\.subcategories)
                .first(where: { $0.systemKey == .children && $0.isVisible })?
                .name
        }

        XCTAssertNil(familyCardName(in: alone))
        XCTAssertEqual(familyCardName(in: withPartner), "Партнер")
        XCTAssertEqual(familyCardName(in: withChild), "Дети")
        XCTAssertEqual(familyCardName(in: family), "Семья")
        XCTAssertEqual(
            builder.onboardingCardDescriptors(for: family.configuration.input)
                .first(where: { $0.systemKey == .children })?
                .note,
            "Общие затраты на семью и обеспечение ребенка"
        )
    }

    func testEmergencyFundIncludesCarPetsAndHousing() {
        let builder = Smart_money.StartOnboardingBuilder()
        let fullFamily = builder.buildPreview(input: makePoolInput(
            capital: 0,
            monthlyIncome: 120_000,
            housingCost: 35_000,
            hasCar: true,
            hasPartner: true,
            childrenCount: 1,
            hasPets: true
        ))
        let alone = builder.buildPreview(input: makePoolInput(
            capital: 0,
            monthlyIncome: 50_000,
            housingCost: 35_000,
            hasCar: true
        ))

        XCTAssertEqual(fullFamily.configuration.emergencyTarget, 771_600)
        XCTAssertEqual(
            fullFamily.configuration.settings.categories
                .first(where: { $0.type == .essentials })?
                .subcategories.count,
            9
        )
        XCTAssertTrue(
            fullFamily.configuration.settings.categories
                .first(where: { $0.type == .essentials })?
                .subcategories.allSatisfy(\.isVisible) == true
        )
        XCTAssertEqual(alone.configuration.emergencyTarget, 327_000)
    }

    func testFixedEssentialsCardsCanBeHiddenAndRestoredWithoutLosingData() throws {
        let viewModel = makePoolViewModel()
        let essentialsBefore = try XCTUnwrap(
            viewModel.settings.categories.first(where: { $0.type == .essentials })
        )
        XCTAssertEqual(essentialsBefore.subcategories.count, 9)
        XCTAssertEqual(
            Set(essentialsBefore.subcategories.filter(\.isRequired).compactMap(\.systemKey)),
            [.housing, .food]
        )
        XCTAssertEqual(
            Set(essentialsBefore.subcategories.filter { !$0.isVisible }.compactMap(\.systemKey)),
            [.children, .animals]
        )

        let healthID = try XCTUnwrap(
            essentialsBefore.subcategories.first(where: { $0.systemKey == .health })?.id
        )
        XCTAssertNoThrow(try viewModel.registerExpense(
            category: .essentials,
            cardID: healthID,
            amount: 1_250, for: BudgetPeriod(date: Date())))
        let historyCount = viewModel.historyEvents.count

        try viewModel.removeExpenseCard(category: .essentials, id: healthID)

        let essentialsHidden = try XCTUnwrap(
            viewModel.settings.categories.first(where: { $0.type == .essentials })
        )
        let hiddenHealth = try XCTUnwrap(
            essentialsHidden.subcategories.first(where: { $0.id == healthID })
        )
        XCTAssertFalse(hiddenHealth.isVisible)
        XCTAssertEqual(hiddenHealth.spentAmount, 1_250)
        XCTAssertEqual(essentialsHidden.subcategories.count, 9)
        XCTAssertEqual(viewModel.historyEvents.count, historyCount)
        XCTAssertTrue(viewModel.expenseCards(in: .essentials, visible: false).contains { AppBudgetPresentationAdapter.systemKey($0.kind) == .health })

        XCTAssertTrue(try viewModel.setExpenseCardVisibility(true, cardID: subcategoryID(.health, in: viewModel), in: .essentials))
        let restoredHealth = try XCTUnwrap(
            viewModel.settings.categories
                .first(where: { $0.type == .essentials })?
                .subcategories.first(where: { $0.id == healthID })
        )
        XCTAssertTrue(restoredHealth.isVisible)
        XCTAssertEqual(restoredHealth.spentAmount, 1_250)
        XCTAssertEqual(viewModel.historyEvents.count, historyCount)

        let housingID = try subcategoryID(.housing, in: viewModel)
        let foodID = try subcategoryID(.food, in: viewModel)
        XCTAssertThrowsError(try viewModel.removeExpenseCard(category: .essentials, id: housingID))
        XCTAssertThrowsError(try viewModel.removeExpenseCard(category: .essentials, id: foodID))
        let essentialsAfterRequiredDelete = try XCTUnwrap(
            viewModel.settings.categories.first(where: { $0.type == .essentials })
        )
        XCTAssertTrue(essentialsAfterRequiredDelete.subcategories.first { $0.id == housingID }?.isVisible == true)
        XCTAssertTrue(essentialsAfterRequiredDelete.subcategories.first { $0.id == foodID }?.isVisible == true)
    }

    func testSystemWantsCardCanBeHiddenAndRestoredWhileCustomCardIsDeleted() throws {
        let preview = Smart_money.StartOnboardingBuilder().buildPreview(
            input: makePoolInput(selectedRecommendations: [.shopping])
        )
        let viewModel = makeViewModel()
        try! viewModel.completeOnboarding(preview, for: BudgetPeriod(date: Date()))

        let wantsBefore = try XCTUnwrap(
            viewModel.settings.categories.first(where: { $0.type == .wants })
        )
        let shoppingIndex = try XCTUnwrap(
            wantsBefore.subcategories.firstIndex(where: { $0.systemKey == .shopping })
        )
        let shoppingID = wantsBefore.subcategories[shoppingIndex].id

        XCTAssertNoThrow(try viewModel.registerExpense(
                category: .wants,
                cardID: shoppingID,
                amount: 1_250, for: BudgetPeriod(date: Date()))
        )
        let historyCount = viewModel.historyEvents.count

        try viewModel.removeExpenseCard(category: .wants, id: shoppingID)

        let wantsHidden = try XCTUnwrap(
            viewModel.settings.categories.first(where: { $0.type == .wants })
        )
        let hiddenShopping = try XCTUnwrap(
            wantsHidden.subcategories.first(where: { $0.id == shoppingID })
        )
        XCTAssertFalse(hiddenShopping.isVisible)
        XCTAssertEqual(hiddenShopping.spentAmount, 1_250)
        XCTAssertEqual(
            wantsHidden.subcategories.firstIndex(where: { $0.id == shoppingID }),
            shoppingIndex
        )
        XCTAssertEqual(viewModel.historyEvents.count, historyCount)
        XCTAssertTrue(viewModel.expenseCards(in: .wants, visible: false).contains { AppBudgetPresentationAdapter.systemKey($0.kind) == .shopping })

        XCTAssertTrue(try viewModel.setExpenseCardVisibility(true, cardID: subcategoryID(.shopping, in: viewModel), in: .wants))
        let wantsRestored = try XCTUnwrap(
            viewModel.settings.categories.first(where: { $0.type == .wants })
        )
        let restoredShopping = try XCTUnwrap(
            wantsRestored.subcategories.first(where: { $0.id == shoppingID })
        )
        XCTAssertTrue(restoredShopping.isVisible)
        XCTAssertEqual(restoredShopping.spentAmount, 1_250)
        XCTAssertEqual(
            wantsRestored.subcategories.firstIndex(where: { $0.id == shoppingID }),
            shoppingIndex
        )

        let customCardID = try viewModel.addCustomSubcategory(
            categoryType: .wants,
            name: "Своя карточка",
            iconName: "star.fill")
        try viewModel.removeExpenseCard(category: .wants, id: customCardID)
        XCTAssertFalse(
            viewModel.settings.categories
                .first(where: { $0.type == .wants })?
                .subcategories.contains(where: { $0.id == customCardID }) ?? true
        )
    }

    private func makePoolInput(
        capital: Double = 100_000,
        monthlyIncome: Double = 100_000,
        housingCost: Double = 20_000,
        strategy: Smart_money.StartStrategyType = .balance,
        hasCar: Bool = false,
        hasPartner: Bool = false,
        childrenCount: Int = 0,
        hasPets: Bool = false,
        selectedRecommendations: [Smart_money.SystemSubcategoryKey] = []
    ) -> Smart_money.StartOnboardingInput {
        Smart_money.StartOnboardingInput(
            monthlyIncome: monthlyIncome,
            capital: capital,
            housingType: .rented,
            housingCost: housingCost,
            hasCar: hasCar,
            hasPartner: hasPartner,
            childrenCount: childrenCount,
            petsCount: hasPets ? 1 : 0,
            strategy: strategy,
            selectedRecommendationKeys: selectedRecommendations
        )
    }

    private func makePoolViewModel(capital: Double = 100_000) -> Smart_money.AppBudgetViewModel {
        let preview = Smart_money.StartOnboardingBuilder()
            .buildPreview(input: makePoolInput(capital: capital))
        let viewModel = makeViewModel()
        try! viewModel.completeOnboarding(preview, for: BudgetPeriod(date: Date()))
        return viewModel
    }

    private func category(
        _ type: Smart_money.ExpenseCategoryType,
        in viewModel: Smart_money.AppBudgetViewModel
    ) throws -> Smart_money.CategoryAllocation {
        try XCTUnwrap(
            viewModel.distribution.categoryAllocations.first(where: { $0.type == type })
        )
    }

    private func subcategoryID(
        _ key: Smart_money.SystemSubcategoryKey,
        in viewModel: Smart_money.AppBudgetViewModel
    ) throws -> UUID {
        try XCTUnwrap(
            viewModel.distribution.categoryAllocations
                .flatMap(\.subcategoryAllocations)
                .first(where: { $0.systemKey == key })?
                .id
        )
    }

    private func makeViewModel() -> AppBudgetViewModel {
        AppBudgetViewModel(store: BudgetTestStore())
    }

    private func categoryAmount(
        _ type: Smart_money.ExpenseCategoryType,
        in distribution: Smart_money.BudgetDistribution
    ) -> Double {
        distribution.categoryAllocations
            .first(where: { $0.type == type })?
            .allocatedAmount ?? 0
    }
}
