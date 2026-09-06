import XCTest
@testable import Smart_money

@MainActor
final class StartOnboardingCapitalTests: XCTestCase {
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
            .reduce(0) { $0 + $1.monthlyIncomeAmount }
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
        XCTAssertEqual(housing.allocatedAmount, 0, accuracy: 0.0001)
        XCTAssertEqual(housing.remainingAmount, 0, accuracy: 0.0001)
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
        XCTAssertEqual(housing.remainingAmount, 0, accuracy: 0.0001)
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
        XCTAssertEqual(restoredEssentials.availableAmount, 30_000, accuracy: 0.0001)
        XCTAssertEqual(restoredEssentials.reservedAmount, 20_000, accuracy: 0.0001)
        XCTAssertEqual(restoredFood.spentAmount, 5_000, accuracy: 0.0001)
    }

    func testEssentialsRejectCustomCardsBecauseCategoryIsFixed() throws {
        let viewModel = makePoolViewModel()
        let initialEssentials = try category(.essentials, in: viewModel)

        let result = viewModel.addCustomSubcategory(
            categoryType: .essentials,
            name: "Кофе",
            iconName: "cup.and.saucer.fill",
            percentage: 1,
            minLimit: 10_000,
            maxLimit: 20_000,
            priority: .high,
            requiresMinimumAmount: true
        )

        let updatedEssentials = try category(.essentials, in: viewModel)
        guard case .failure(.categoryIsFixed) = result else {
            return XCTFail("Expected fixed essentials category to reject a custom card")
        }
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
                categoryType: .wants, name: "Расход \(index)", iconName: "cart.fill",
                percentage: index == 0 ? 900 : 0, minLimit: 1_000, maxLimit: 2_000,
                priority: .low, requiresMinimumAmount: true
            ).get()
            viewModel.updateSubcategory(
                categoryType: .wants, subcategoryID: id, name: "Новая \(index)",
                iconName: "gift.fill", percentage: 0, minLimit: 3_000, maxLimit: 4_000,
                priority: .low, requiresMinimumAmount: true
            )
            let card = try XCTUnwrap(viewModel.settings.categories.flatMap(\.subcategories).first { $0.id == id })
            XCTAssertEqual(card.name, "Новая \(index)")
            XCTAssertEqual(card.percentage, 0)
            XCTAssertNil(card.minLimit)
            XCTAssertNil(card.maxLimit)
        }
        XCTAssertEqual(try category(.wants, in: viewModel).availableAmount, before.availableAmount)
    }

    func testAllPoolCapitalOptionsMatchPreviewOnLaunchAndConserveMoney() throws {
        let policies: [Smart_money.FreeCapitalCoveragePolicy] = [
            .none, .emergencyFundOnly
        ]
        for capital in [-20_000.0, 0, 50_000, 100_001, 100_002, 100_003, 200_000, 400_000, 400_001, 1_000_001] {
            for policy in policies {
                let preview = Smart_money.StartOnboardingBuilder().buildPreview(
                    input: makePoolInput(capital: capital), capitalCoveragePolicy: policy
                )
                let viewModel = makeViewModel()
                viewModel.applyStartOnboardingConfiguration(preview.configuration)
                XCTAssertEqual(viewModel.bankAvailableAmount, preview.configuration.remainingFreeCapital, accuracy: 0.01)
                for expected in preview.distribution.categoryAllocations {
                    let actual = try category(expected.type, in: viewModel)
                    XCTAssertEqual(actual.allocatedAmount, expected.allocatedAmount, accuracy: 0.01)
                    XCTAssertEqual(actual.availableAmount, expected.availableAmount, accuracy: 0.01)
                    XCTAssertEqual(actual.reservedAmount, expected.reservedAmount, accuracy: 0.01)
                    XCTAssertEqual(actual.spentAmount, 0, accuracy: 0.01)
                }
                let total = viewModel.distribution.categoryAllocations.reduce(0) { $0 + $1.allocatedAmount }
                    + viewModel.bankAvailableAmount
                XCTAssertEqual(total, max(0, capital), accuracy: 0.01)
                XCTAssertEqual(viewModel.income, min(100_000, max(0, capital)), accuracy: 0.01)
                XCTAssertTrue(viewModel.historyEvents.isEmpty)
            }
        }
    }

    func testCushionTopUpUsesAvailableCapitalAndSurvivesRestart() throws {
        let input = makePoolInput(
            capital: 500_000, monthlyIncome: 140_000,
            housingCost: 48_700, strategy: .capitalGrowth
        )
        let builder = Smart_money.StartOnboardingBuilder()
        let before = builder.buildPreview(input: input)
        XCTAssertEqual(before.configuration.remainingFreeCapital, 360_000)
        let cushionBefore = try XCTUnwrap(before.distribution.categoryAllocations
            .flatMap(\.subcategoryAllocations).first { $0.systemKey == .emergencyFund })
        XCTAssertEqual(cushionBefore.deficitAmount, 503_600)
        let preview = builder.buildPreview(
            input: input,
            capitalCoveragePolicy: .emergencyFundOnly
        )
        let finances = try XCTUnwrap(preview.distribution.categoryAllocations.first { $0.type == .savings })
        XCTAssertEqual(preview.configuration.remainingFreeCapital, 0)
        XCTAssertEqual(preview.configuration.capitalAppliedToEmergencyFund, 360_000)
        let planner = Smart_money.StartCapitalCoveragePlanner()
        let disabledPlan = planner.makePlan(uncoveredPreview: before, projectedPreview: before)
        let enabledPlan = planner.makePlan(uncoveredPreview: before, projectedPreview: preview)
        XCTAssertEqual(disabledPlan.projectedRemainingFreeCapital, 360_000)
        XCTAssertEqual(enabledPlan.availableFreeCapital, 360_000)
        XCTAssertTrue(enabledPlan.hasEmergencyFundDeficit)
        XCTAssertEqual(enabledPlan.emergencyFundDeficit, 503_600)
        XCTAssertEqual(enabledPlan.projectedRemainingFreeCapital, 0)
        for type: Smart_money.ExpenseCategoryType in [.essentials, .wants] {
            XCTAssertEqual(categoryAmount(type, in: before.distribution), categoryAmount(type, in: preview.distribution))
        }
        XCTAssertEqual(finances.allocatedAmount, 409_000)
        XCTAssertEqual(categoryAmount(.essentials, in: preview.distribution), 70_000)
        XCTAssertEqual(categoryAmount(.wants, in: preview.distribution), 21_000)
        XCTAssertEqual(finances.subcategoryAllocations.first { $0.systemKey == .emergencyFund }?.remainingAmount, 409_000)

        let suiteName = "FinanceCategoryRemainder-\(UUID().uuidString)"
        let defaults = try XCTUnwrap(UserDefaults(suiteName: suiteName))
        defer { defaults.removePersistentDomain(forName: suiteName) }
        let service = Smart_money.PersistenceService(defaults: defaults, storageKey: "budget")
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent(suiteName)
        func newViewModel() -> Smart_money.BudgetViewModel {
            Smart_money.BudgetViewModel(
                income: 0, settings: Smart_money.BudgetSettings(), persistenceService: service,
                allocationEngine: Smart_money.BudgetAllocationEngine(),
                historyStorage: Smart_money.BudgetHistoryStorage(directoryURL: directory, fileName: "history.json")
            )
        }
        let viewModel = newViewModel()
        viewModel.applyStartOnboardingConfiguration(preview.configuration)
        let launchedFinances = try category(.savings, in: viewModel)
        XCTAssertEqual(launchedFinances.monthlyIncomeAmount, 409_000)
        XCTAssertEqual(launchedFinances.lastIncomeToBankAmount, 0)
        viewModel.flushPendingPersistence()
        let restored = newViewModel()
        XCTAssertEqual(try category(.savings, in: restored), launchedFinances)
        XCTAssertEqual(restored.bankAvailableAmount, 0)
        XCTAssertTrue(restored.historyEvents.isEmpty)

        restored.addIncome(1_000)
        XCTAssertEqual(try category(.savings, in: restored).subcategoryAllocations
            .first { $0.systemKey == .emergencyFund }?.remainingAmount, 409_350)
        XCTAssertEqual(restored.bankAvailableAmount, 0)
    }

    func testPreviouslyRetainedFinanceBalanceReturnsToFreeCapitalOnlyOnce() throws {
        let suite = "RollbackFinancePool-\(UUID().uuidString)"
        let defaults = try XCTUnwrap(UserDefaults(suiteName: suite))
        defer { defaults.removePersistentDomain(forName: suite) }
        let service = Smart_money.PersistenceService(defaults: defaults, storageKey: "budget")
        let settings = Smart_money.StartOnboardingBuilder().buildPreview(input: makePoolInput()).configuration.settings
        let financeID = try XCTUnwrap(settings.categories.first { $0.type == .savings }?.id)
        service.saveBudgetState(Smart_money.BudgetPersistedState(
            income: 0, lastIncomeAmount: 0, settings: settings,
            categoryPoolAvailableByID: [financeID.uuidString: 16_520],
            allocatedBySubcategoryID: [:], categoryTargetBaselineByID: [:],
            lastIncomeToBankByCategoryID: [:], lastBankAutoDistributedBySubcategoryID: [:],
            monthlyIncomeBySubcategoryID: [:], monthlyTrackingMonthKey: "", bankBalance: 100
        ))
        func restore() -> Smart_money.BudgetViewModel {
            Smart_money.BudgetViewModel(
                income: 0, settings: settings, persistenceService: service,
                allocationEngine: Smart_money.BudgetAllocationEngine(),
                historyStorage: Smart_money.BudgetHistoryStorage(
                    directoryURL: FileManager.default.temporaryDirectory.appendingPathComponent(suite),
                    fileName: "history.json"
                )
            )
        }
        let first = restore()
        XCTAssertEqual(first.bankAvailableAmount, 16_620)
        XCTAssertEqual(try category(.savings, in: first).remainingAmount, 0)
        first.flushPendingPersistence()
        XCTAssertEqual(restore().bankAvailableAmount, 16_620)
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
            hasCredit: false,
            creditMonthlyPayment: 0,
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
            hasCredit: false,
            creditMonthlyPayment: 0,
            strategy: .balance,
            selectedRecommendationKeys: [.investments]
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
        viewModel.applyStartOnboardingConfiguration(empty.configuration)
        XCTAssertTrue(viewModel.addRecommendedSubcategory(systemKey: .shopping))
        XCTAssertTrue(viewModel.addRecommendedSubcategory(systemKey: .entertainment))
        XCTAssertFalse(viewModel.addRecommendedSubcategory(systemKey: .shopping))
        XCTAssertEqual(try category(.wants, in: viewModel).availableAmount, 20_000)


    }

    func testPoolOnboardingCreatesCategoryLivingReserveAndZeroBalanceTracker() throws {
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
        XCTAssertEqual(essentials.reserve?.systemKey, .housing)
        XCTAssertEqual(essentials.reserve?.targetAmount, 20_000)
        let household = try XCTUnwrap(essentials.subcategories.first { $0.systemKey == .household })
        XCTAssertEqual(household.name, "Бытовые расходы")
        XCTAssertEqual(household.moneyBehavior, .expenseTracker)
        XCTAssertNil(household.minLimit)
        XCTAssertEqual(household.percentage, 0)
        let viewModel = makeViewModel()
        viewModel.applyStartOnboardingConfiguration(preview.configuration)
        let initialHousing = try XCTUnwrap(
            category(.essentials, in: viewModel).subcategoryAllocations.first { $0.id == housing.id }
        )
        XCTAssertEqual(initialHousing.allocatedAmount, 0)
        XCTAssertEqual(initialHousing.spentAmount, 0)
        XCTAssertEqual(try category(.essentials, in: viewModel).reservedAmount, 20_000)
        XCTAssertTrue(viewModel.addExpenseWithAutomaticForcedCoverage(
            categoryType: .essentials, subcategoryID: household.id, amount: 500
        ))
        XCTAssertEqual(try category(.essentials, in: viewModel).availableAmount, 34_500)
        XCTAssertEqual(try category(.essentials, in: viewModel).reservedAmount, 20_000)

        XCTAssertTrue(viewModel.addExpenseWithAutomaticForcedCoverage(
            categoryType: .essentials, subcategoryID: housing.id, amount: 7_500
        ))
        let afterHousingExpense = try category(.essentials, in: viewModel)
        let housingAfterExpense = try XCTUnwrap(
            afterHousingExpense.subcategoryAllocations.first { $0.id == housing.id }
        )
        XCTAssertEqual(afterHousingExpense.reservedAmount, 12_500)
        XCTAssertEqual(afterHousingExpense.availableAmount, 34_500)
        XCTAssertEqual(housingAfterExpense.allocatedAmount, 7_500)
        XCTAssertEqual(housingAfterExpense.spentAmount, 7_500)
        XCTAssertEqual(housingAfterExpense.remainingAmount, 0)
        let housingExpense = try XCTUnwrap(
            viewModel.historyEvents.first { $0.type == .expense && $0.subcategoryID == housing.id }
        )
        XCTAssertTrue(viewModel.revertHistoryEvent(id: housingExpense.id))
        let afterRevert = try category(.essentials, in: viewModel)
        let housingAfterRevert = try XCTUnwrap(
            afterRevert.subcategoryAllocations.first { $0.id == housing.id }
        )
        XCTAssertEqual(afterRevert.reservedAmount, 20_000)
        XCTAssertEqual(housingAfterRevert.allocatedAmount, 0)
        XCTAssertEqual(housingAfterRevert.spentAmount, 0)
        XCTAssertFalse(viewModel.addExpenseWithAutomaticForcedCoverage(
            categoryType: .essentials, subcategoryID: household.id, amount: 34_501
        ))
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

    func testEmergencyFundIncludesCarPetsAndExactCreditPayment() {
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
        let withCredit = builder.buildPreview(input: makePoolInput(
            capital: 0,
            monthlyIncome: 50_000,
            housingCost: 35_000,
            hasCar: true,
            creditMonthlyPayment: 5_000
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
        XCTAssertEqual(withCredit.configuration.emergencyTarget, 357_000)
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
        XCTAssertTrue(viewModel.addExpenseWithAutomaticForcedCoverage(
            categoryType: .essentials,
            subcategoryID: healthID,
            amount: 1_250
        ))
        let historyCount = viewModel.historyEvents.count

        viewModel.deleteSubcategory(categoryType: .essentials, subcategoryID: healthID)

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
        XCTAssertTrue(viewModel.availableRecommendedCards(for: .essentials).contains {
            $0.systemKey == .health
        })

        XCTAssertTrue(viewModel.addRecommendedSubcategory(systemKey: .health))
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
        viewModel.deleteSubcategory(categoryType: .essentials, subcategoryID: housingID)
        viewModel.deleteSubcategory(categoryType: .essentials, subcategoryID: foodID)
        let essentialsAfterRequiredDelete = try XCTUnwrap(
            viewModel.settings.categories.first(where: { $0.type == .essentials })
        )
        XCTAssertTrue(essentialsAfterRequiredDelete.subcategories.first { $0.id == housingID }?.isVisible == true)
        XCTAssertTrue(essentialsAfterRequiredDelete.subcategories.first { $0.id == foodID }?.isVisible == true)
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
        creditMonthlyPayment: Double = 0,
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
            hasCredit: creditMonthlyPayment > 0,
            creditMonthlyPayment: creditMonthlyPayment,
            strategy: strategy,
            selectedRecommendationKeys: selectedRecommendations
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
