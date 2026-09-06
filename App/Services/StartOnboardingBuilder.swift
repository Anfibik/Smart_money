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

    private let allocationEngine: BudgetAllocationEngine
    private let cardCatalog: SystemCardCatalog

    init(
        allocationEngine: BudgetAllocationEngine = BudgetAllocationEngine(),
        cardCatalog: SystemCardCatalog = .standard
    ) {
        self.allocationEngine = allocationEngine
        self.cardCatalog = cardCatalog
    }

    func buildPreview(
        input: StartOnboardingInput,
        capitalCoveragePolicy: FreeCapitalCoveragePolicy = .none
    ) -> StartOnboardingPreview {
        let input = input.roundedForInitialFormation()
        let categoryBudgets = buildCategoryBudgets(for: input)
        let settings = buildSettings(for: input, categoryBudgets: categoryBudgets)

        var categoryTargetBaselineByID = Dictionary(
            uniqueKeysWithValues: settings.categories.map { ($0.id, 0.0) }
        )
        var categoryPoolAvailableByID = Dictionary(
            uniqueKeysWithValues: settings.categories.map { ($0.id, 0.0) }
        )
        var categoryReserveAvailableByID = Dictionary(
            uniqueKeysWithValues: settings.categories.compactMap { category in
                category.reserve == nil ? nil : (category.id, 0.0)
            }
        )
        var allocatedBySubcategoryID = Dictionary(
            uniqueKeysWithValues: settings.categories.flatMap { category in
                category.subcategories.map { ($0.id, 0.0) }
            }
        )
        seedManualBalances(
            input: input,
            settings: settings,
            allocatedBySubcategoryID: &allocatedBySubcategoryID
        )
        var lastIncomeToBankByCategoryID = Dictionary(
            uniqueKeysWithValues: settings.categories.map { ($0.id, 0.0) }
        )
        var lastBankAutoDistributedBySubcategoryID: [UUID: Double] = [:]
        let initialDistributionAmount = min(input.monthlyIncome, input.positiveCapital)
        var bankBalance = max(0, input.positiveCapital - initialDistributionAmount)

        if initialDistributionAmount > 0 {
            allocationEngine.applyIncomeDelta(
                initialDistributionAmount,
                settings: settings,
                categoryTargetBaselineByID: &categoryTargetBaselineByID,
                categoryPoolAvailableByID: &categoryPoolAvailableByID,
                categoryReserveAvailableByID: &categoryReserveAvailableByID,
                allocatedBySubcategoryID: &allocatedBySubcategoryID,
                bankBalance: &bankBalance,
                lastIncomeToBankByCategoryID: &lastIncomeToBankByCategoryID,
                lastBankAutoDistributedBySubcategoryID: &lastBankAutoDistributedBySubcategoryID
            )
        }
        roundInitialFormationMoney(
            settings: settings,
            categoryPoolAvailableByID: &categoryPoolAvailableByID,
            categoryReserveAvailableByID: &categoryReserveAvailableByID,
            allocatedBySubcategoryID: &allocatedBySubcategoryID,
            bankBalance: &bankBalance,
            lastIncomeToBankByCategoryID: &lastIncomeToBankByCategoryID,
            lastBankAutoDistributedBySubcategoryID: &lastBankAutoDistributedBySubcategoryID
        )

        let distributionBeforeCoverage = buildDistribution(
            input: input,
            settings: settings,
            categoryPoolAvailableByID: categoryPoolAvailableByID,
            categoryReserveAvailableByID: categoryReserveAvailableByID,
            allocatedBySubcategoryID: allocatedBySubcategoryID,
            lastIncomeToBankByCategoryID: lastIncomeToBankByCategoryID,
            lastBankAutoDistributedBySubcategoryID: lastBankAutoDistributedBySubcategoryID,
            bankBalance: bankBalance
        )
        let shouldApplyCoverage = capitalCoveragePolicy.isEnabled
            && bankBalance > 0.0001
        let freeCapitalBeforeCoverage = bankBalance

        if shouldApplyCoverage {
            allocationEngine.applyOnboardingCapital(
                settings: settings,
                policy: capitalCoveragePolicy,
                allocatedBySubcategoryID: &allocatedBySubcategoryID,
                bankBalance: &bankBalance,
                lastBankAutoDistributedBySubcategoryID: &lastBankAutoDistributedBySubcategoryID
            )
            roundInitialFormationMoney(
                settings: settings,
                categoryPoolAvailableByID: &categoryPoolAvailableByID,
                categoryReserveAvailableByID: &categoryReserveAvailableByID,
                allocatedBySubcategoryID: &allocatedBySubcategoryID,
                bankBalance: &bankBalance,
                lastIncomeToBankByCategoryID: &lastIncomeToBankByCategoryID,
                lastBankAutoDistributedBySubcategoryID: &lastBankAutoDistributedBySubcategoryID
            )
        }

        let distribution = shouldApplyCoverage
            ? buildDistribution(
                input: input,
                settings: settings,
                categoryPoolAvailableByID: categoryPoolAvailableByID,
                categoryReserveAvailableByID: categoryReserveAvailableByID,
                allocatedBySubcategoryID: allocatedBySubcategoryID,
                lastIncomeToBankByCategoryID: lastIncomeToBankByCategoryID,
                lastBankAutoDistributedBySubcategoryID: lastBankAutoDistributedBySubcategoryID,
                bankBalance: bankBalance
            )
            : distributionBeforeCoverage

        // Цель Подушки сохраняет прежнюю оценку расходов семьи, но эта оценка
        // больше не превращается в минимумы обычных карточек общего бюджета.
        let configuredEmergencyTarget = settings.categories.flatMap(\.subcategories)
            .first(where: { $0.systemKey == .emergencyFund })?.minLimit ?? 0
        let emergencyTarget = roundToWholeHryvnia(configuredEmergencyTarget)
        let remainingFreeCapital = roundToWholeHryvnia(max(0, bankBalance))
        let capitalAppliedToEmergencyFund = roundToWholeHryvnia(
            max(0, freeCapitalBeforeCoverage - bankBalance)
        )
        let appliedCoveragePolicy = capitalAppliedToEmergencyFund > 0.01
            ? capitalCoveragePolicy
            : .none
        let configuration = StartOnboardingConfiguration(
            input: input,
            settings: settings,
            categoryBudgets: categoryBudgets,
            capitalCoveragePolicy: appliedCoveragePolicy,
            emergencyTarget: emergencyTarget,
            capitalAppliedToEmergencyFund: capitalAppliedToEmergencyFund,
            remainingFreeCapital: remainingFreeCapital
        )

        return StartOnboardingPreview(
            configuration: configuration,
            distribution: distribution
        )
    }

    func onboardingCardDescriptors(for input: StartOnboardingInput) -> [StartSystemCardDescriptor] {
        makeOnboardingCardDescriptors(for: input)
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
                reserve: categoryType == .essentials
                    ? CategoryBudgetReserve(systemKey: .housing, targetAmount: input.housingCost)
                    : nil,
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
            currencyCode: "UAH",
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

        let hasDebt = input.capital < 0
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
                priority: hasDebt ? .medium : .high,
                context: presentationContext
            )
        ]

        cards.append(activeDescriptor(
            systemKey: .household,
            context: presentationContext
        ))

        cards += cardCatalog.recommendedDefinitions.map { definition in
            recommendationDescriptor(
                definition: definition,
                maxLimit: definition.systemKey == .goal && input.goalTargetAmount > 0
                    ? input.goalTargetAmount
                    : nil,
                balanceCurrencyCode: definition.systemKey == .currency
                    ? input.foreignCurrency.rawValue
                    : nil,
                selectedRecommendations: selectedRecommendations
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

        if hasDebt {
            let debtAmount = roundToWholeHryvnia(abs(min(0, input.capital)))
            cards.append(
                activeDescriptor(
                    systemKey: .debt,
                    percentage: 100,
                    minLimit: debtAmount,
                    maxLimit: debtAmount,
                    priority: .high,
                    context: presentationContext
                )
            )
        }

        if input.hasCredit {
            cards.append(
                activeDescriptor(
                    systemKey: .credit,
                    context: presentationContext
                )
            )
        }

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
            + input.creditMonthlyPayment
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
        context: SystemCardPresentationContext
    ) -> StartSystemCardDescriptor {
        let definition = cardCatalog.definition(for: systemKey)
        let behavior = definition.categoryType.defaultCardMoneyBehavior(systemKey: systemKey)

        return StartSystemCardDescriptor(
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
            balanceCurrencyCode: nil,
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

    private func buildDistribution(
        input: StartOnboardingInput,
        settings: BudgetSettings,
        categoryPoolAvailableByID: [UUID: Double],
        categoryReserveAvailableByID: [UUID: Double],
        allocatedBySubcategoryID: [UUID: Double],
        lastIncomeToBankByCategoryID: [UUID: Double],
        lastBankAutoDistributedBySubcategoryID: [UUID: Double],
        bankBalance: Double
    ) -> BudgetDistribution {
        let categoryAllocations: [CategoryAllocation] = settings.categories.map { category in
            let cardAllocatedAmount = category.subcategories
                .filter(\.participatesInAutomaticAllocation)
                .reduce(0.0) { partialResult, subcategory in
                partialResult + allocatedBySubcategoryID[subcategory.id, default: 0]
            }
            let poolAvailableAmount = category.budgetBehavior == .sharedPool
                ? categoryPoolAvailableByID[category.id, default: 0]
                : 0
            let reserveAvailableAmount = categoryReserveAvailableByID[category.id, default: 0]
            let categoryAllocatedAmount = cardAllocatedAmount + poolAvailableAmount + reserveAvailableAmount

            let subcategoryAllocations: [SubcategoryAllocation] = category.subcategories.map { subcategory in
                let allocated = allocatedBySubcategoryID[subcategory.id, default: 0]
                let remaining = max(0, allocated - subcategory.spentAmount)
                let minimumTarget = allocationEngine.minimumFloorForRebalance(for: subcategory)
                let deficit = max(0, minimumTarget - remaining)

                return SubcategoryAllocation(
                    id: subcategory.id,
                    name: subcategory.name,
                    isSystem: subcategory.isSystem,
                    isRequired: subcategory.isRequired,
                    isVisible: subcategory.isVisible,
                    systemKey: subcategory.systemKey,
                    iconName: subcategory.iconName,
                    basePercentage: subcategory.percentage,
                    fixedMinimumPercentage: subcategory.fixedMinimumPercentage,
                    minLimit: subcategory.minLimit,
                    requiresMinimumAmount: subcategory.requiresMinimumAmount,
                    maxLimit: subcategory.maxLimit,
                    priority: subcategory.priority,
                    fundingMode: subcategory.fundingMode,
                    moneyBehavior: subcategory.moneyBehavior,
                    balanceCurrencyCode: subcategory.balanceCurrencyCode,
                    percentage: subcategory.participatesInAutomaticAllocation && categoryAllocatedAmount > 0
                        ? (allocated / categoryAllocatedAmount) * 100.0
                        : 0,
                    allocatedAmount: roundToWholeHryvnia(allocated),
                    spentAmount: roundToWholeHryvnia(subcategory.spentAmount),
                    remainingAmount: roundToWholeHryvnia(remaining),
                    deficitAmount: roundToWholeHryvnia(deficit),
                    monthlyIncomeAmount: subcategory.participatesInAutomaticAllocation ? roundToWholeHryvnia(allocated) : 0,
                    monthlyIncomeDistributionAmount: subcategory.participatesInAutomaticAllocation ? roundToWholeHryvnia(allocated) : 0,
                    monthlyOtherIncomingAmount: 0,
                    monthlyExpenseAmount: roundToWholeHryvnia(subcategory.spentAmount),
                    monthlyOtherOutgoingAmount: 0
                )
            }

            let cardRemainingAmount = subcategoryAllocations
                .filter(\.participatesInAutomaticAllocation)
                .reduce(0) { $0 + $1.remainingAmount }
            let reservedAmount = reserveAvailableAmount
            let spentAmount = subcategoryAllocations
                .filter(\.participatesInAutomaticAllocation)
                .reduce(0) { $0 + $1.spentAmount }
            let remainingAmount = poolAvailableAmount + reserveAvailableAmount + cardRemainingAmount

            return CategoryAllocation(
                id: category.id,
                type: category.type,
                percentage: category.percentage,
                budgetBehavior: category.budgetBehavior,
                reserveSystemKey: category.reserve?.systemKey,
                allocatedAmount: roundToWholeHryvnia(categoryAllocatedAmount),
                availableAmount: roundToWholeHryvnia(
                    category.budgetBehavior == .sharedPool
                        ? poolAvailableAmount
                        : cardRemainingAmount
                ),
                reservedAmount: roundToWholeHryvnia(reservedAmount),
                spentAmount: roundToWholeHryvnia(spentAmount),
                remainingAmount: roundToWholeHryvnia(remainingAmount),
                monthlyIncomeAmount: roundToWholeHryvnia(categoryAllocatedAmount),
                monthlyExpenseAmount: roundToWholeHryvnia(spentAmount),
                monthlyOtherOutgoingAmount: 0,
                lastIncomeToBankAmount: roundToWholeHryvnia(lastIncomeToBankByCategoryID[category.id, default: 0]),
                subcategoryAllocations: subcategoryAllocations,
                deficitAmount: roundToWholeHryvnia(subcategoryAllocations.reduce(0) { $0 + $1.deficitAmount })
            )
        }

        let subcategoryNameByID: [UUID: String] = settings.categories
            .flatMap(\.subcategories)
            .reduce(into: [:]) { partialResult, subcategory in
                partialResult[subcategory.id] = subcategory.name
            }

        let bankAutoLines = lastBankAutoDistributedBySubcategoryID
            .compactMap { (subcategoryID, amount) -> BankAutoDistributionLine? in
                guard amount > 0.0001, let name = subcategoryNameByID[subcategoryID] else { return nil }
                return BankAutoDistributionLine(
                    id: subcategoryID,
                    name: name,
                    amount: roundToWholeHryvnia(amount)
                )
            }
            .sorted { $0.amount > $1.amount }

        return BudgetDistribution(
            income: roundToWholeHryvnia(input.monthlyIncome),
            categoryAllocations: categoryAllocations,
            bankAmount: roundToWholeHryvnia(max(0, bankBalance)),
            lastBankAutoDistributions: bankAutoLines
        )
    }

    private func roundToWholeHryvnia(_ value: Double) -> Double {
        value.rounded()
    }

    private func roundInitialFormationMoney(
        settings: BudgetSettings,
        categoryPoolAvailableByID: inout [UUID: Double],
        categoryReserveAvailableByID: inout [UUID: Double],
        allocatedBySubcategoryID: inout [UUID: Double],
        bankBalance: inout Double,
        lastIncomeToBankByCategoryID: inout [UUID: Double],
        lastBankAutoDistributedBySubcategoryID: inout [UUID: Double]
    ) {
        let allocationTotalBefore = allocatedBySubcategoryID.values.reduce(0, +)
            + categoryPoolAvailableByID.values.reduce(0, +)
            + categoryReserveAvailableByID.values.reduce(0, +)

        InitialFormationMoneyRounder.roundAllocations(
            settings: settings,
            allocations: &allocatedBySubcategoryID
        )
        categoryPoolAvailableByID = categoryPoolAvailableByID.mapValues(roundToWholeHryvnia)
        categoryReserveAvailableByID = categoryReserveAvailableByID.mapValues(roundToWholeHryvnia)

        let allocationTotalAfter = allocatedBySubcategoryID.values.reduce(0, +)
            + categoryPoolAvailableByID.values.reduce(0, +)
            + categoryReserveAvailableByID.values.reduce(0, +)
        bankBalance = roundToWholeHryvnia(max(0, bankBalance + allocationTotalBefore - allocationTotalAfter))
        lastIncomeToBankByCategoryID = lastIncomeToBankByCategoryID.mapValues(roundToWholeHryvnia)
        lastBankAutoDistributedBySubcategoryID = lastBankAutoDistributedBySubcategoryID.mapValues(roundToWholeHryvnia)
    }

    private func seedManualBalances(
        input: StartOnboardingInput,
        settings: BudgetSettings,
        allocatedBySubcategoryID: inout [UUID: Double]
    ) {
        guard input.foreignCurrencyAmount > 0 else { return }
        guard let currencyCard = settings.categories
            .flatMap(\.subcategories)
            .first(where: { $0.systemKey == .currency && $0.fundingMode == .manualOnly }) else {
            return
        }

        allocatedBySubcategoryID[currencyCard.id] = roundToWholeHryvnia(input.foreignCurrencyAmount)
    }

}
