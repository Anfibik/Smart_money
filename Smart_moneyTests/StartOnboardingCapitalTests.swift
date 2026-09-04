import XCTest
@testable import Smart_money

@MainActor
final class StartOnboardingCapitalTests: XCTestCase {
    func testInitialDistributionUsesCapitalWithoutCreatingIncomeHistory() throws {
        let input = makeInput(monthlyIncome: 120_000, capital: 400_000)
        let preview = Smart_money.StartOnboardingBuilder().buildPreview(input: input)

        XCTAssertEqual(preview.configuration.initialDistributionAmount, 120_000, accuracy: 0.0001)
        XCTAssertEqual(preview.configuration.initialDistributionShortfall, 0, accuracy: 0.0001)
        XCTAssertEqual(preview.configuration.remainingFreeCapital, 280_000, accuracy: 0.0001)
        XCTAssertEqual(categoryAmount(.essentials, in: preview.distribution), 72_000, accuracy: 0.0001)
        XCTAssertEqual(categoryAmount(.wants, in: preview.distribution), 18_000, accuracy: 0.0001)
        XCTAssertEqual(categoryAmount(.savings, in: preview.distribution), 30_000, accuracy: 0.0001)

        let viewModel = makeViewModel()
        viewModel.applyStartOnboardingConfiguration(preview.configuration)

        XCTAssertEqual(viewModel.income, 120_000, accuracy: 0.0001)
        XCTAssertEqual(viewModel.lastIncomeAmount, 120_000, accuracy: 0.0001)
        XCTAssertEqual(viewModel.bankAvailableAmount, 280_000, accuracy: 0.0001)
        XCTAssertTrue(viewModel.historyEvents.isEmpty)

        let displayedInitialIncome = viewModel.distribution.categoryAllocations
            .flatMap(\.subcategoryAllocations)
            .reduce(0) { $0 + $1.monthlyIncomeDistributionAmount }
        XCTAssertEqual(displayedInitialIncome, 120_000, accuracy: 0.0001)
    }

    func testInitialDistributionIsLimitedByAvailableCapital() {
        let input = makeInput(monthlyIncome: 120_000, capital: 50_000)
        let preview = Smart_money.StartOnboardingBuilder().buildPreview(input: input)

        XCTAssertEqual(preview.configuration.initialDistributionAmount, 50_000, accuracy: 0.0001)
        XCTAssertEqual(preview.configuration.initialDistributionShortfall, 70_000, accuracy: 0.0001)
        XCTAssertEqual(preview.configuration.remainingFreeCapital, 0, accuracy: 0.0001)

        let distributedAmount = preview.distribution.categoryAllocations
            .reduce(0) { $0 + $1.allocatedAmount }
        XCTAssertEqual(distributedAmount, 50_000, accuracy: 0.0001)

        let viewModel = makeViewModel()
        viewModel.applyStartOnboardingConfiguration(preview.configuration)

        XCTAssertEqual(viewModel.income, 50_000, accuracy: 0.0001)
        XCTAssertEqual(viewModel.bankAvailableAmount, 0, accuracy: 0.0001)
        XCTAssertTrue(viewModel.historyEvents.isEmpty)
    }

    func testClassicModeAssignsAllocatedCategoryAndCardBehaviors() throws {
        let settings = Smart_money.StartOnboardingBuilder()
            .buildPreview(input: makeBehaviorInput(budgetMode: .classic))
            .configuration
            .settings

        XCTAssertEqual(settings.budgetMode, .classic)
        XCTAssertTrue(settings.categories.allSatisfy { $0.budgetBehavior == .allocatedToCards })

        let essentials = try XCTUnwrap(
            settings.categories.first(where: { $0.type == .essentials })
        )
        XCTAssertTrue(
            essentials.subcategories.allSatisfy { $0.moneyBehavior == .allocatedExpense }
        )

        let savings = try XCTUnwrap(
            settings.categories.first(where: { $0.type == .savings })
        )
        XCTAssertTrue(
            savings.subcategories.allSatisfy { $0.moneyBehavior == .financeAccount }
        )
    }

    func testCategoryPoolModeAssignsSharedPoolReserveTrackerAndFinanceBehaviors() throws {
        let settings = Smart_money.StartOnboardingBuilder()
            .buildPreview(input: makeBehaviorInput(budgetMode: .categoryPool))
            .configuration
            .settings

        XCTAssertEqual(settings.budgetMode, .categoryPool)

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
            .reservedExpense
        )
        XCTAssertEqual(
            essentials.subcategories.first(where: { $0.systemKey == .food })?.moneyBehavior,
            .expenseTracker
        )
        XCTAssertEqual(
            wants.subcategories.first(where: { $0.systemKey == .shopping })?.moneyBehavior,
            .expenseTracker
        )
        XCTAssertTrue(
            savings.subcategories.allSatisfy { $0.moneyBehavior == .financeAccount }
        )

        XCTAssertEqual(
            essentials.subcategories.first(where: { $0.name == "Своя основная" })?.moneyBehavior,
            .expenseTracker
        )
        XCTAssertEqual(
            savings.subcategories.first(where: { $0.name == "Свои финансы" })?.moneyBehavior,
            .financeAccount
        )
    }

    func testSelectedBudgetModeAndBehaviorsSurviveSettingsRoundTrip() throws {
        let settings = Smart_money.StartOnboardingBuilder()
            .buildPreview(input: makeBehaviorInput(budgetMode: .categoryPool))
            .configuration
            .settings

        let data = try JSONEncoder().encode(settings)
        let decoded = try JSONDecoder().decode(Smart_money.BudgetSettings.self, from: data)

        XCTAssertEqual(decoded.budgetMode, .categoryPool)
        XCTAssertEqual(decoded.categories, settings.categories)
        XCTAssertEqual(decoded.recommendationTemplates, settings.recommendationTemplates)
    }

    func testBudgetModeCannotChangeThroughRegularSettingsUpdate() {
        let viewModel = makeViewModel(
            settings: Smart_money.BudgetSettings(budgetMode: .categoryPool)
        )

        viewModel.updateSettings(Smart_money.BudgetSettings(budgetMode: .classic))

        XCTAssertEqual(viewModel.settings.budgetMode, .categoryPool)
    }

    func testCategoryPoolKeepsUnreservedMoneyInCategoryAndReservesHousing() throws {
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
        XCTAssertEqual(essentials.availableAmount, 35_000, accuracy: 0.0001)
        XCTAssertEqual(essentials.reservedAmount, 20_000, accuracy: 0.0001)
        XCTAssertEqual(essentials.remainingAmount, 55_000, accuracy: 0.0001)
        XCTAssertEqual(housing.allocatedAmount, 20_000, accuracy: 0.0001)
        XCTAssertEqual(housing.remainingAmount, 20_000, accuracy: 0.0001)
        XCTAssertEqual(food.allocatedAmount, 0, accuracy: 0.0001)
        XCTAssertEqual(wants.availableAmount, 20_000, accuracy: 0.0001)
        XCTAssertEqual(wants.reservedAmount, 0, accuracy: 0.0001)
    }

    func testCategoryPoolExpenseMovesMoneyFromCategoryToSelectedCard() throws {
        let viewModel = makePoolViewModel()
        let foodID = try subcategoryID(.food, in: viewModel)

        XCTAssertTrue(
            viewModel.addExpenseWithAutomaticForcedCoverage(
                categoryType: .essentials,
                subcategoryID: foodID,
                amount: 5_000
            )
        )

        let essentials = try category(.essentials, in: viewModel)
        let food = try XCTUnwrap(
            essentials.subcategoryAllocations.first(where: { $0.id == foodID })
        )
        XCTAssertEqual(essentials.availableAmount, 30_000, accuracy: 0.0001)
        XCTAssertEqual(essentials.reservedAmount, 20_000, accuracy: 0.0001)
        XCTAssertEqual(essentials.spentAmount, 5_000, accuracy: 0.0001)
        XCTAssertEqual(essentials.remainingAmount, 50_000, accuracy: 0.0001)
        XCTAssertEqual(food.allocatedAmount, 5_000, accuracy: 0.0001)
        XCTAssertEqual(food.spentAmount, 5_000, accuracy: 0.0001)
        XCTAssertEqual(food.remainingAmount, 0, accuracy: 0.0001)
    }

    func testHousingExpenseUsesReserveBeforeSharedCategoryBudget() throws {
        let viewModel = makePoolViewModel()
        let housingID = try subcategoryID(.housing, in: viewModel)

        XCTAssertTrue(
            viewModel.addExpenseWithAutomaticForcedCoverage(
                categoryType: .essentials,
                subcategoryID: housingID,
                amount: 22_000
            )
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

    func testCategoryPoolRejectsExpenseThatWouldUseHousingReserveOrFreeCapital() throws {
        let viewModel = makePoolViewModel(capital: 200_000)
        let foodID = try subcategoryID(.food, in: viewModel)
        let initialBankAmount = viewModel.bankAvailableAmount

        XCTAssertFalse(
            viewModel.addExpenseWithAutomaticForcedCoverage(
                categoryType: .essentials,
                subcategoryID: foodID,
                amount: 35_001,
                fundingStrategy: .freeCapitalFirst
            )
        )

        let essentials = try category(.essentials, in: viewModel)
        XCTAssertEqual(essentials.availableAmount, 35_000, accuracy: 0.0001)
        XCTAssertEqual(essentials.reservedAmount, 20_000, accuracy: 0.0001)
        XCTAssertEqual(viewModel.bankAvailableAmount, initialBankAmount, accuracy: 0.0001)
        XCTAssertTrue(viewModel.historyEvents.isEmpty)
    }

    func testRevertingCategoryPoolExpenseRestoresCategoryAndCard() throws {
        let viewModel = makePoolViewModel()
        let foodID = try subcategoryID(.food, in: viewModel)
        XCTAssertTrue(
            viewModel.addExpenseWithAutomaticForcedCoverage(
                categoryType: .essentials,
                subcategoryID: foodID,
                amount: 5_000
            )
        )
        let expenseID = try XCTUnwrap(viewModel.historyEvents.first?.id)

        XCTAssertTrue(viewModel.revertHistoryEvent(id: expenseID))

        let essentials = try category(.essentials, in: viewModel)
        let food = try XCTUnwrap(
            essentials.subcategoryAllocations.first(where: { $0.id == foodID })
        )
        XCTAssertEqual(essentials.availableAmount, 35_000, accuracy: 0.0001)
        XCTAssertEqual(essentials.reservedAmount, 20_000, accuracy: 0.0001)
        XCTAssertEqual(essentials.spentAmount, 0, accuracy: 0.0001)
        XCTAssertEqual(food.allocatedAmount, 0, accuracy: 0.0001)
        XCTAssertEqual(food.spentAmount, 0, accuracy: 0.0001)
        XCTAssertTrue(viewModel.historyEvents.isEmpty)
    }

    func testNextIncomeRefillsHousingReserveAndAddsRemainderToCategoryPool() throws {
        let viewModel = makePoolViewModel()
        let housingID = try subcategoryID(.housing, in: viewModel)
        XCTAssertTrue(
            viewModel.addExpenseWithAutomaticForcedCoverage(
                categoryType: .essentials,
                subcategoryID: housingID,
                amount: 5_000
            )
        )

        viewModel.addIncome(100_000)

        let essentials = try category(.essentials, in: viewModel)
        let housing = try XCTUnwrap(
            essentials.subcategoryAllocations.first(where: { $0.id == housingID })
        )
        XCTAssertEqual(essentials.availableAmount, 85_000, accuracy: 0.0001)
        XCTAssertEqual(essentials.reservedAmount, 20_000, accuracy: 0.0001)
        XCTAssertEqual(housing.remainingAmount, 20_000, accuracy: 0.0001)
    }

    func testCategoryPoolStateSurvivesPersistenceRoundTrip() throws {
        let suiteName = "CategoryPoolPersistenceTests-\(UUID().uuidString)"
        let storageKey = "budget-state-\(UUID().uuidString)"
        let defaults = UserDefaults(suiteName: suiteName)!
        defaults.removePersistentDomain(forName: suiteName)
        let historyDirectory = FileManager.default.temporaryDirectory
            .appendingPathComponent(suiteName, isDirectory: true)

        let persistenceService = Smart_money.PersistenceService(
            defaults: defaults,
            storageKey: storageKey
        )
        let viewModel = Smart_money.BudgetViewModel(
            income: 0,
            settings: Smart_money.BudgetSettings(),
            persistenceService: persistenceService,
            allocationEngine: Smart_money.BudgetAllocationEngine(),
            historyStorage: Smart_money.BudgetHistoryStorage(
                directoryURL: historyDirectory,
                fileName: "history.json"
            )
        )
        let configuration = Smart_money.StartOnboardingBuilder()
            .buildPreview(input: makePoolInput())
            .configuration
        viewModel.applyStartOnboardingConfiguration(configuration)
        let foodID = try subcategoryID(.food, in: viewModel)
        XCTAssertTrue(
            viewModel.addExpenseWithAutomaticForcedCoverage(
                categoryType: .essentials,
                subcategoryID: foodID,
                amount: 5_000
            )
        )
        viewModel.flushPendingPersistence()

        let restoredViewModel = Smart_money.BudgetViewModel(
            income: 0,
            settings: Smart_money.BudgetSettings(),
            persistenceService: Smart_money.PersistenceService(
                defaults: defaults,
                storageKey: storageKey
            ),
            allocationEngine: Smart_money.BudgetAllocationEngine(),
            historyStorage: Smart_money.BudgetHistoryStorage(
                directoryURL: historyDirectory,
                fileName: "history.json"
            )
        )

        let restoredEssentials = try category(.essentials, in: restoredViewModel)
        let restoredFood = try XCTUnwrap(
            restoredEssentials.subcategoryAllocations.first(where: { $0.id == foodID })
        )
        XCTAssertEqual(restoredViewModel.settings.budgetMode, .categoryPool)
        XCTAssertEqual(restoredEssentials.availableAmount, 30_000, accuracy: 0.0001)
        XCTAssertEqual(restoredEssentials.reservedAmount, 20_000, accuracy: 0.0001)
        XCTAssertEqual(restoredFood.spentAmount, 5_000, accuracy: 0.0001)
    }

    func testCustomTrackerDoesNotReserveCategoryMoneyOrKeepBalanceLimits() throws {
        let viewModel = makePoolViewModel()
        let initialEssentials = try category(.essentials, in: viewModel)

        let cardID = try viewModel.addCustomSubcategory(
            categoryType: .essentials,
            name: "Кофе",
            iconName: "cup.and.saucer.fill",
            percentage: 1,
            minLimit: 10_000,
            maxLimit: 20_000,
            priority: .high,
            requiresMinimumAmount: true
        ).get()

        let updatedEssentials = try category(.essentials, in: viewModel)
        let card = try XCTUnwrap(
            updatedEssentials.subcategoryAllocations.first(where: { $0.id == cardID })
        )
        XCTAssertEqual(card.moneyBehavior, .expenseTracker)
        XCTAssertNil(card.minLimit)
        XCTAssertNil(card.maxLimit)
        XCTAssertFalse(card.requiresMinimumAmount)
        XCTAssertEqual(card.allocatedAmount, 0, accuracy: 0.0001)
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
            dependentsCount: 0,
            elderlyDependentsCount: 0,
            childrenCount: 0,
            petsCount: 0,
            hasCredit: false,
            creditMonthlyPayment: 0,
            strategy: .stability,
            customCards: []
        )
    }

    private func makeBehaviorInput(
        budgetMode: Smart_money.AppBudgetMode
    ) -> Smart_money.StartOnboardingInput {
        Smart_money.StartOnboardingInput(
            budgetMode: budgetMode,
            monthlyIncome: 100_000,
            capital: 100_000,
            housingType: .rented,
            housingCost: 20_000,
            hasCar: false,
            dependentsCount: 0,
            elderlyDependentsCount: 0,
            childrenCount: 0,
            petsCount: 0,
            hasCredit: false,
            creditMonthlyPayment: 0,
            strategy: .balance,
            customCards: [
                Smart_money.StartCustomCardInput(
                    categoryType: .essentials,
                    name: "Своя основная",
                    iconName: "cart.fill",
                    minLimit: 1_000,
                    percentage: 2
                ),
                Smart_money.StartCustomCardInput(
                    categoryType: .savings,
                    name: "Свои финансы",
                    iconName: "chart.line.uptrend.xyaxis",
                    minLimit: 1_000,
                    percentage: 2
                )
            ],
            selectedRecommendationKeys: [.investments]
        )
    }

    private func makePoolInput(capital: Double = 100_000) -> Smart_money.StartOnboardingInput {
        Smart_money.StartOnboardingInput(
            budgetMode: .categoryPool,
            monthlyIncome: 100_000,
            capital: capital,
            housingType: .rented,
            housingCost: 20_000,
            hasCar: false,
            dependentsCount: 0,
            elderlyDependentsCount: 0,
            childrenCount: 0,
            petsCount: 0,
            hasCredit: false,
            creditMonthlyPayment: 0,
            strategy: .balance,
            customCards: []
        )
    }

    private func makePoolViewModel(capital: Double = 100_000) -> Smart_money.BudgetViewModel {
        let preview = Smart_money.StartOnboardingBuilder()
            .buildPreview(input: makePoolInput(capital: capital))
        let viewModel = makeViewModel()
        viewModel.applyStartOnboardingConfiguration(preview.configuration)
        return viewModel
    }

    private func category(
        _ type: Smart_money.ExpenseCategoryType,
        in viewModel: Smart_money.BudgetViewModel
    ) throws -> Smart_money.CategoryAllocation {
        try XCTUnwrap(
            viewModel.distribution.categoryAllocations.first(where: { $0.type == type })
        )
    }

    private func subcategoryID(
        _ key: Smart_money.SystemSubcategoryKey,
        in viewModel: Smart_money.BudgetViewModel
    ) throws -> UUID {
        try XCTUnwrap(
            viewModel.distribution.categoryAllocations
                .flatMap(\.subcategoryAllocations)
                .first(where: { $0.systemKey == key })?
                .id
        )
    }

    private func makeViewModel(
        settings: Smart_money.BudgetSettings = Smart_money.BudgetSettings()
    ) -> Smart_money.BudgetViewModel {
        let suiteName = "StartOnboardingCapitalTests-\(UUID().uuidString)"
        let defaults = UserDefaults(suiteName: suiteName)!
        defaults.removePersistentDomain(forName: suiteName)
        let persistenceService = Smart_money.PersistenceService(
            defaults: defaults,
            storageKey: "budget-state-\(UUID().uuidString)"
        )
        let historyDirectory = FileManager.default.temporaryDirectory
            .appendingPathComponent(suiteName, isDirectory: true)
        let historyStorage = Smart_money.BudgetHistoryStorage(
            directoryURL: historyDirectory,
            fileName: "history.json"
        )

        return Smart_money.BudgetViewModel(
            income: 0,
            settings: settings,
            persistenceService: persistenceService,
            allocationEngine: Smart_money.BudgetAllocationEngine(),
            historyStorage: historyStorage
        )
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
