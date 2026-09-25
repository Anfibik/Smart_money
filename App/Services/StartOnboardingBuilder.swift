import Foundation

struct StartOnboardingBuilder {
    private enum EmergencyFundFormula {
        static let coverageMonths = 6.0

        static let userFood = 0.20
        static let userHygiene = 0.02
        static let userHealth = 0.05
        static let userTransportWithCar = 0.10
        static let userTransportWithoutCar = 0.02
        static let userHousehold = 0.02

        static let partnerFood = 0.10
        static let partnerHygiene = 0.02
        static let partnerHealth = 0.05
        static let partnerTransport = 0.05
        static let partnerHousehold = 0.02

        static let childFood = 0.10
        static let childHealth = 0.02
        static let childHygiene = 0.01

        static let pets = 0.02
    }

    private let cardCatalog: SystemCardCatalog

    init(cardCatalog: SystemCardCatalog = .standard) {
        self.cardCatalog = cardCatalog
    }

    func buildPreview(
        input: StartOnboardingInput,
        finalizesBudget: Bool = true
    ) -> StartOnboardingPreview {
        guard input.hasValidAmounts else { return failedPreview(input: input, message: BudgetInputLimit.message) }
        let input = input.roundedForInitialFormation()
        let categoryBudgets = buildCategoryBudgets(for: input)
        let settings = buildSettings(for: input, categoryBudgets: categoryBudgets)
        let period = BudgetPeriod(date: Date())

        // Каталог формируется тем же способом, что и при подтверждении.
        // Сохранения и история в расчёте предпросмотра не участвуют.
        do {
            var state = try OnboardingBudgetStateFactory().makeUnfundedState(settings: settings, for: period)
            let initialAmount = finalizesBudget ? min(input.monthlyIncome, input.positiveCapital) : input.monthlyIncome
            if let index = state.finance.accounts.firstIndex(where: { $0.kind == .currencySavings }) {
                state.finance.accounts[index].balanceAmount = input.foreignCurrencyAmount
            }
            if initialAmount > 0 {
                try CoreBudgetEngine().distributeIncome(initialAmount, for: period, in: &state)
                try FinanceEngine().distributeAvailableIncome(in: &state, finalizesRemainder: false)
            }
            InitialFormationMoneyRounder.roundState(&state)
            let essentialsIncome = state.essentials.availableAmount
            let wantsIncome = state.wants.availableAmount
            if finalizesBudget {
                state.finance.unallocatedAmount += max(0, input.positiveCapital - initialAmount)
                try FinanceEngine().distributeRemainder(in: &state)
                InitialFormationMoneyRounder.roundState(&state)
            }
            state.periodIncomeAmount = initialAmount
            state.periodOpeningAmount = finalizesBudget ? max(0, input.positiveCapital - initialAmount) : 0
            state.essentials.periodIncomeAmount = essentialsIncome
            state.wants.periodIncomeAmount = wantsIncome
            state.essentials.periodOpeningAmount = state.essentials.availableAmount - essentialsIncome
            state.wants.periodOpeningAmount = state.wants.availableAmount - wantsIncome

            let configuration = StartOnboardingConfiguration(
                input: input,
                settings: settings,
                categoryBudgets: categoryBudgets,
                emergencyTarget: emergencyFundTarget(for: input)
            )
            // Скрытые рекомендации остаются в каталоге состояния, но в preview
            // нужны только карточки, выбранные в настройках онбординга.
            let selectedIDs = Set(settings.categories.flatMap(\.subcategories).map(\.id))
            state.wants.cards.removeAll { !selectedIDs.contains($0.id) }
            let distribution = AppBudgetPresentationAdapter.distribution(
                from: state,
                financeCategoryID: settings.categories.first { $0.type == .savings }?.id
            )
            return StartOnboardingPreview(configuration: configuration, distribution: distribution, isFinalized: finalizesBudget)
        } catch {
            return failedPreview(input: input, message: "Не удалось рассчитать бюджет. Проверьте введённые суммы.")
        }
    }

    func onboardingCardDescriptors(for input: StartOnboardingInput) -> [StartSystemCardDescriptor] {
        makeOnboardingCardDescriptors(for: input)
    }

    private func failedPreview(input: StartOnboardingInput, message: String) -> StartOnboardingPreview {
        StartOnboardingPreview(
            configuration: StartOnboardingConfiguration(input: input, settings: BudgetSettings(), categoryBudgets: [], emergencyTarget: 0),
            distribution: BudgetDistribution(income: 0, categoryAllocations: []),
            isFinalized: false,
            validationMessage: message
        )
    }

    private func buildCategoryBudgets(for input: StartOnboardingInput) -> [StartCategoryBudget] {
        ExpenseCategoryType.allCases.map { type in
            let percentage = input.strategy.categoryPercentages[type, default: 0]
            return StartCategoryBudget(
                type: type,
                percentage: percentage,
                monthlyAmount: roundToWholeHryvnia(input.monthlyIncome * (percentage / 100.0))
            )
        }
    }

    private func buildSettings(
        for input: StartOnboardingInput,
        categoryBudgets: [StartCategoryBudget]
    ) -> BudgetSettings {
        let descriptors = makeOnboardingCardDescriptors(for: input)
        let activeDescriptorsByCategory = Dictionary(
            grouping: descriptors.filter(\.isActive),
            by: \.categoryType
        )

        var categories = ExpenseCategoryType.allCases.map { categoryType in
            ExpenseCategory(
                type: categoryType,
                percentage: input.strategy.categoryPercentages[categoryType, default: 0],
                budgetBehavior: categoryType.budgetBehavior,
                housingPlannedAmount: categoryType == .essentials ? input.housingCost : 0,
                subcategories: activeDescriptorsByCategory[categoryType, default: []].map(subcategory(from:))
            )
        }

        categories = categories.map { category in
            var copy = category
            copy.subcategories = copy.subcategories.map { subcategory in
                var editable = subcategory
                editable.iconName = SubcategoryIconCatalog.normalized(editable.iconName)
                return editable
            }
            return copy
        }

        let recommendationTemplates = descriptors
            .filter(\.isRecommended)
            .map { descriptor in
                RecommendedCardTemplate(
                    systemKey: descriptor.systemKey,
                    categoryType: descriptor.categoryType,
                    name: descriptor.name,
                    iconName: descriptor.iconName,
                    description: descriptor.note
                        ?? cardCatalog.description(for: descriptor.systemKey),
                    percentage: descriptor.basePercentage,
                    minLimit: descriptor.minLimit > 0 ? descriptor.minLimit : nil,
                    maxLimit: descriptor.maxLimit,
                    priority: descriptor.priority.rawValue,
                    fundingMode: descriptor.fundingMode,
                    moneyBehavior: descriptor.moneyBehavior,
                    balanceCurrencyCode: descriptor.balanceCurrencyCode
                )
            }

        return BudgetSettings(
            categories: categories,
            currencyCode: input.baseCurrency.rawValue,
            recommendationTemplates: recommendationTemplates
        )
    }

    private func makeOnboardingCardDescriptors(
        for input: StartOnboardingInput
    ) -> [StartSystemCardDescriptor] {
        let selectedRecommendations = Set(input.selectedRecommendationKeys)
        let presentationContext = SystemCardPresentationContext(
            housingIsRented: input.housingType == .rented,
            hasCar: input.hasCar
        )

        let housingMin = roundToWholeHryvnia(input.housingCost)
        let emergencyTarget = emergencyFundTarget(for: input)

        var cards: [StartSystemCardDescriptor] = [
            activeDescriptor(
                systemKey: .housing,
                note: "Аренда, налоги, коммунальные.",
                minLimit: housingMin,
                priority: input.housingType == .rented ? .high : .medium,
                context: presentationContext
            ),
            activeDescriptor(
                systemKey: .food,
                priority: input.housingType == .rented ? .medium : .high,
                context: presentationContext
            ),
            activeDescriptor(
                systemKey: .health,
                context: presentationContext
            ),
            activeDescriptor(
                systemKey: .hygiene,
                context: presentationContext
            ),
            activeDescriptor(
                systemKey: .transport,
                iconName: input.hasCar ? "car.fill" : "tram.fill",
                context: presentationContext
            ),
            activeDescriptor(
                systemKey: .emergencyFund,
                minLimit: emergencyTarget,
                maxLimit: emergencyTarget,
                priority: .high,
                context: presentationContext
            )
        ]

        cards.append(activeDescriptor(
            systemKey: .household,
            context: presentationContext
        ))

        cards.append(activeDescriptor(
            systemKey: .currency,
            balanceCurrencyCode: input.foreignCurrency.rawValue,
            context: presentationContext
        ))

        cards.append(activeDescriptor(
            systemKey: .savings,
            context: presentationContext
        ))

        cards += cardCatalog.recommendedDefinitions.map { definition in
            recommendationDescriptor(
                definition: definition,
                balanceCurrencyCode: definition.systemKey == .currency
                    ? input.foreignCurrency.rawValue
                    : nil,
                selectedRecommendations: definition.systemKey == .goal
                    ? selectedRecommendations.subtracting([.goal])
                    : selectedRecommendations
            )
        }

        cards += input.goals.map { goal in
            activeDescriptor(
                systemKey: .goal,
                name: goal.name,
                maxLimit: goal.targetAmount,
                accountID: goal.id,
                context: presentationContext
            )
        }

        let familyCardName: String
        let familyCardNote: String
        switch (input.hasPartner, input.childrenCount > 0) {
        case (true, true):
            familyCardName = "Семья"
            familyCardNote = "Общие затраты на семью и обеспечение ребенка"
        case (true, false):
            familyCardName = "Партнер"
            familyCardNote = "Расходы партнёра, кроме питания и здоровья"
        case (false, true):
            familyCardName = "Дети"
            familyCardNote = "Все детские расходы, кроме питания и здоровья"
        case (false, false):
            familyCardName = "Семья"
            familyCardNote = "Общие затраты на семью и обеспечение ребенка"
        }
        cards.append(
            activeDescriptor(
                systemKey: .children,
                name: familyCardName,
                note: familyCardNote,
                isVisible: input.hasPartner || input.childrenCount > 0,
                context: presentationContext
            )
        )

        cards.append(
            activeDescriptor(
                systemKey: .animals,
                isVisible: input.petsCount > 0,
                context: presentationContext
            )
        )

        cards.append(
            activeDescriptor(
                systemKey: .communications,
                context: presentationContext
            )
        )

        return ExpenseCategoryType.allCases.flatMap { categoryType in
            cards.filter { $0.categoryType == categoryType }
        }
    }

    private func emergencyFundTarget(for input: StartOnboardingInput) -> Double {
        let userPercentage = EmergencyFundFormula.userFood
            + EmergencyFundFormula.userHygiene
            + EmergencyFundFormula.userHealth
            + (input.hasCar
                ? EmergencyFundFormula.userTransportWithCar
                : EmergencyFundFormula.userTransportWithoutCar)
            + EmergencyFundFormula.userHousehold
        let partnerPercentage = input.hasPartner
            ? EmergencyFundFormula.partnerFood
                + EmergencyFundFormula.partnerHygiene
                + EmergencyFundFormula.partnerHealth
                + EmergencyFundFormula.partnerTransport
                + EmergencyFundFormula.partnerHousehold
            : 0
        let childPercentage = input.childrenCount > 0
            ? EmergencyFundFormula.childFood
                + EmergencyFundFormula.childHealth
                + EmergencyFundFormula.childHygiene
            : 0
        let petsPercentage = input.petsCount > 0 ? EmergencyFundFormula.pets : 0
        let monthlyNeeds = input.housingCost
            + input.monthlyIncome * (
                userPercentage
                    + partnerPercentage
                    + childPercentage
                    + petsPercentage
            )
        let emergencyTarget = roundToWholeHryvnia(
            monthlyNeeds * EmergencyFundFormula.coverageMonths
        )
        return emergencyTarget
    }

    private func systemSubcategory(
        id: UUID = UUID(),
        systemKey: SystemSubcategoryKey,
        name: String? = nil,
        percentage: Double,
        minLimit: Double,
        maxLimit: Double? = nil,
        iconName: String? = nil,
        priority: SubcategoryPriorityLevel,
        fundingMode: SubcategoryFundingMode = .automatic,
        moneyBehavior: CardMoneyBehavior,
        balanceCurrencyCode: String? = nil,
        isRequired: Bool = true,
        isVisible: Bool = true
    ) -> Subcategory {
        Subcategory(
            id: id,
            name: name ?? (systemKey == .housing ? "Проживание" : systemKey.defaultName),
            isSystem: true,
            isRequired: isRequired,
            isVisible: isVisible,
            systemKey: systemKey,
            iconName: iconName ?? cardCatalog.definition(for: systemKey).iconName,
            percentage: percentage,
            fixedMinimumPercentage: nil,
            minLimit: minLimit > 0 ? minLimit : nil,
            maxLimit: maxLimit.map { max(0, $0) },
            priority: priority.rawValue,
            fundingMode: fundingMode,
            moneyBehavior: moneyBehavior,
            balanceCurrencyCode: balanceCurrencyCode,
            spentAmount: 0
        )
    }

    private func subcategory(from descriptor: StartSystemCardDescriptor) -> Subcategory {
        systemSubcategory(
            id: descriptor.accountID ?? UUID(),
            systemKey: descriptor.systemKey,
            name: descriptor.name,
            percentage: descriptor.basePercentage,
            minLimit: descriptor.minLimit,
            maxLimit: descriptor.maxLimit,
            iconName: descriptor.iconName,
            priority: descriptor.priority,
            fundingMode: descriptor.fundingMode,
            moneyBehavior: descriptor.moneyBehavior,
            balanceCurrencyCode: descriptor.balanceCurrencyCode,
            isRequired: descriptor.categoryType == .essentials
                ? descriptor.systemKey == .housing || descriptor.systemKey == .food
                : !descriptor.isRecommended,
            isVisible: descriptor.isVisible
        )
    }

    private func activeDescriptor(
        systemKey: SystemSubcategoryKey,
        name: String? = nil,
        note: String? = nil,
        percentage: Double? = nil,
        minLimit: Double? = nil,
        maxLimit: Double? = nil,
        priority: SubcategoryPriorityLevel? = nil,
        iconName: String? = nil,
        isVisible: Bool = true,
        balanceCurrencyCode: String? = nil,
        accountID: UUID? = nil,
        context: SystemCardPresentationContext
    ) -> StartSystemCardDescriptor {
        let definition = cardCatalog.definition(for: systemKey)
        let behavior = definition.categoryType.defaultCardMoneyBehavior(systemKey: systemKey)

        return StartSystemCardDescriptor(
            accountID: accountID,
            categoryType: definition.categoryType,
            systemKey: systemKey,
            name: name ?? (systemKey == .housing ? "Проживание" : definition.name),
            iconName: iconName ?? definition.iconName,
            note: note ?? cardCatalog.description(for: systemKey, context: context),
            basePercentage: behavior == .expenseTracker ? 0 : (percentage ?? definition.defaultPercentage),
            minLimit: behavior == .expenseTracker ? 0 : (minLimit ?? definition.defaultMinLimit),
            maxLimit: behavior == .expenseTracker ? nil : maxLimit,
            priority: priority ?? definition.defaultPriority,
            fundingMode: definition.fundingMode,
            moneyBehavior: definition.categoryType.defaultCardMoneyBehavior(
                systemKey: systemKey
            ),
            balanceCurrencyCode: balanceCurrencyCode,
            isRecommended: false,
            isActive: true,
            isVisible: isVisible
        )
    }

    private func recommendationDescriptor(
        definition: SystemCardDefinition,
        maxLimit: Double? = nil,
        balanceCurrencyCode: String? = nil,
        selectedRecommendations: Set<SystemSubcategoryKey>
    ) -> StartSystemCardDescriptor {
        let behavior = definition.categoryType.defaultCardMoneyBehavior(systemKey: definition.systemKey)
        return StartSystemCardDescriptor(
            accountID: nil,
            categoryType: definition.categoryType,
            systemKey: definition.systemKey,
            name: definition.name,
            iconName: definition.iconName,
            note: definition.description,
            basePercentage: behavior == .expenseTracker ? 0 : definition.defaultPercentage,
            minLimit: behavior == .expenseTracker ? 0 : definition.defaultMinLimit,
            maxLimit: behavior == .expenseTracker ? nil : maxLimit,
            priority: definition.defaultPriority,
            fundingMode: definition.fundingMode,
            moneyBehavior: definition.categoryType.defaultCardMoneyBehavior(
                systemKey: definition.systemKey
            ),
            balanceCurrencyCode: balanceCurrencyCode,
            isRecommended: true,
            isActive: selectedRecommendations.contains(definition.systemKey),
            isVisible: true
        )
    }

    private func roundToWholeHryvnia(_ value: Double) -> Double {
        value.rounded()
    }
}
