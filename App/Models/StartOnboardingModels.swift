import Foundation

enum StartOnboardingStep: Int, Hashable {
    case finances = 1
    case strategy
    case goals

    static let steps: [StartOnboardingStep] = [.finances, .strategy, .goals]
}

enum SetupHousingType: String, Codable, CaseIterable, Hashable, Identifiable {
    case rented
    case owned

    var id: String { rawValue }

    var title: String {
        switch self {
        case .rented:
            return AppLocalization.text("Rented")
        case .owned:
            return AppLocalization.text("Owned")
        }
    }

    var costTitle: String {
        switch self {
        case .rented:
            return AppLocalization.text("Rent + taxes")
        case .owned:
            return AppLocalization.text("Taxes + maintenance")
        }
    }
}

enum StartStrategyType: String, Codable, CaseIterable, Hashable, Identifiable {
    case stability
    case balance
    case capitalGrowth

    var id: String { rawValue }

    var title: String {
        switch self {
        case .stability:
            return AppLocalization.text("Stability")
        case .balance:
            return AppLocalization.text("Balance")
        case .capitalGrowth:
            return AppLocalization.text("Capital growth")
        }
    }

    var summary: String {
        switch self {
        case .stability:
            return AppLocalization.text("Focus on basic needs and peace of mind for the future.")
        case .balance:
            return AppLocalization.text("A balanced strategy with more room for the things you want")
        case .capitalGrowth:
            return AppLocalization.text("Investments, savings, an emergency fund, and major goals.")
        }
    }

    var categoryPercentages: [ExpenseCategoryType: Double] {
        switch self {
        case .stability:
            return [
                .essentials: 60,
                .wants: 15,
                .savings: 25
            ]
        case .balance:
            return [
                .essentials: 55,
                .wants: 20,
                .savings: 25
            ]
        case .capitalGrowth:
            return [
                .essentials: 50,
                .wants: 15,
                .savings: 35
            ]
        }
    }

    static func matching(
        categoryPercentages: [ExpenseCategoryType: Double],
        accuracy: Double = 0.01
    ) -> StartStrategyType? {
        allCases.first { strategy in
            ExpenseCategoryType.allCases.allSatisfy { categoryType in
                abs(
                    categoryPercentages[categoryType, default: 0]
                        - strategy.categoryPercentages[categoryType, default: 0]
                ) <= accuracy
            }
        }
    }
}

struct StartOnboardingInput: Codable, Hashable {
    static var defaultRecommendationKeys: [SystemSubcategoryKey] {
        SystemCardCatalog.standard.recommendedDefinitions
            .map(\.systemKey)
            .filter { $0 != .goal }
    }

    let baseCurrency: BaseCurrencyType
    let monthlyIncome: Double
    let capital: Double
    let housingType: SetupHousingType
    let housingCost: Double
    let hasCar: Bool
    let hasPartner: Bool
    let childrenCount: Int
    let petsCount: Int
    let strategy: StartStrategyType
    let selectedRecommendationKeys: [SystemSubcategoryKey]
    let goalTargetAmount: Double
    let goals: [StartGoalInput]
    let foreignCurrency: ForeignCurrencyType
    let foreignCurrencyAmount: Double
    let foreignExchangeRate: Double?

    init(
        baseCurrency: BaseCurrencyType = .uah,
        monthlyIncome: Double,
        capital: Double,
        housingType: SetupHousingType,
        housingCost: Double,
        hasCar: Bool,
        hasPartner: Bool = false,
        childrenCount: Int,
        petsCount: Int,
        strategy: StartStrategyType,
        selectedRecommendationKeys: [SystemSubcategoryKey] = StartOnboardingInput.defaultRecommendationKeys,
        goalTargetAmount: Double = 0,
        goals: [StartGoalInput] = [],
        foreignCurrency: ForeignCurrencyType = .usd,
        foreignCurrencyAmount: Double = 0,
        foreignExchangeRate: Double? = nil
    ) {
        self.baseCurrency = baseCurrency
        self.monthlyIncome = monthlyIncome.isFinite ? max(0, monthlyIncome) : monthlyIncome
        self.capital = capital
        self.housingType = housingType
        self.housingCost = max(0, housingCost)
        self.hasCar = hasCar
        self.hasPartner = hasPartner
        self.childrenCount = max(0, childrenCount)
        self.petsCount = max(0, petsCount)
        self.strategy = strategy
        let normalizedGoalTargetAmount = max(0, goalTargetAmount)
        let normalizedGoals = goals.compactMap { goal -> StartGoalInput? in
            let name = goal.name.trimmingCharacters(in: .whitespacesAndNewlines)
            guard !name.isEmpty, goal.targetAmount.isFinite, goal.targetAmount > 0 else { return nil }
            return StartGoalInput(id: goal.id, name: name, targetAmount: goal.targetAmount)
        }
        if normalizedGoals.isEmpty,
           selectedRecommendationKeys.contains(.goal),
           normalizedGoalTargetAmount > 0 {
            self.goals = [StartGoalInput(
                id: UUID(uuidString: "00000000-0000-0000-0000-000000000104")!,
                name: AppLocalization.text("Goal"),
                targetAmount: normalizedGoalTargetAmount
            )]
        } else {
            self.goals = normalizedGoals
        }
        self.goalTargetAmount = self.goals.first?.targetAmount ?? 0
        self.foreignCurrency = foreignCurrency.rawValue == baseCurrency.rawValue && foreignCurrencyAmount == 0
            ? ForeignCurrencyType.available(excluding: baseCurrency.rawValue)[0] : foreignCurrency
        self.foreignCurrencyAmount = max(0, foreignCurrencyAmount)
        self.foreignExchangeRate = foreignExchangeRate
        var normalizedRecommendations = Set(selectedRecommendationKeys)
        if self.foreignCurrencyAmount > 0 {
            normalizedRecommendations.insert(.currency)
        }
        self.selectedRecommendationKeys = Array(normalizedRecommendations)
            .filter { $0 != .goal }
            .sorted { $0.rawValue < $1.rawValue }
    }

    var positiveCapital: Double {
        max(0, capital)
    }

    var hasValidAmounts: Bool {
        foreignCurrency.rawValue != baseCurrency.rawValue
            && (foreignExchangeRate.map(ForeignHolding.validRate) ?? (foreignCurrencyAmount == 0))
            && [monthlyIncome, housingCost, foreignCurrencyAmount].allSatisfy { BudgetInputLimit.isValid($0) }
            && BudgetInputLimit.isValid(capital, allowsNegative: true)
            && goals.allSatisfy { BudgetInputLimit.isValid($0.targetAmount) && $0.targetAmount > 0 }
    }

    func roundedForInitialFormation() -> StartOnboardingInput {
        StartOnboardingInput(
            baseCurrency: baseCurrency,
            monthlyIncome: Self.roundToWholeHryvnia(monthlyIncome),
            capital: Self.roundToWholeHryvnia(capital),
            housingType: housingType,
            housingCost: Self.roundToWholeHryvnia(housingCost),
            hasCar: hasCar,
            hasPartner: hasPartner,
            childrenCount: childrenCount,
            petsCount: petsCount,
            strategy: strategy,
            selectedRecommendationKeys: selectedRecommendationKeys,
            goalTargetAmount: Self.roundToWholeHryvnia(goalTargetAmount),
            goals: goals.map {
                StartGoalInput(
                    id: $0.id,
                    name: $0.name,
                    targetAmount: Self.roundToWholeHryvnia($0.targetAmount)
                )
            },
            foreignCurrency: foreignCurrency,
            foreignCurrencyAmount: Self.roundToWholeHryvnia(foreignCurrencyAmount),
            foreignExchangeRate: foreignExchangeRate
        )
    }

    private static func roundToWholeHryvnia(_ value: Double) -> Double {
        value.rounded()
    }
}

struct StartGoalInput: Codable, Hashable, Identifiable {
    let id: UUID
    let name: String
    let targetAmount: Double

    init(id: UUID = UUID(), name: String, targetAmount: Double) {
        self.id = id
        self.name = name.trimmingCharacters(in: .whitespacesAndNewlines)
        self.targetAmount = max(0, targetAmount)
    }
}

struct StartSystemCardDescriptor: Identifiable, Hashable {
    let accountID: UUID?
    let categoryType: ExpenseCategoryType
    let systemKey: SystemSubcategoryKey
    let name: String
    let iconName: String
    let note: String?
    let financeConfiguration: FinanceCardConfiguration?
    let moneyBehavior: CardMoneyBehavior
    let balanceCurrencyCode: String?
    let isRecommended: Bool
    let isActive: Bool
    let isVisible: Bool
    var familyRole: FamilyCardRole? = nil

    var id: String {
        "\(categoryType.rawValue)::\(systemKey.rawValue)::\(accountID?.uuidString ?? "template")"
    }
}

struct StartCategoryBudget: Codable, Hashable, Identifiable {
    let type: ExpenseCategoryType
    let percentage: Double
    let monthlyAmount: Double

    var id: String { type.rawValue }
}

struct StartOnboardingConfiguration: Codable, Hashable {
    let input: StartOnboardingInput
    let settings: BudgetSettings
    let categoryBudgets: [StartCategoryBudget]
    let emergencyTarget: Double

    var initialDistributionAmount: Double {
        min(input.monthlyIncome, input.positiveCapital)
    }

    var initialDistributionShortfall: Double {
        max(0, input.monthlyIncome - initialDistributionAmount)
    }

}

struct StartOnboardingPreview: Hashable {
    let configuration: StartOnboardingConfiguration
    let distribution: BudgetDistribution
    var isFinalized: Bool = false
    var validationMessage: String? = nil
}
