import Foundation

enum StartOnboardingStep: Int, Hashable {
    case finances = 1
    case strategy
    case cards

    static let steps: [StartOnboardingStep] = [.finances, .strategy, .cards]
}

enum SetupHousingType: String, Codable, CaseIterable, Hashable, Identifiable {
    case rented
    case owned

    var id: String { rawValue }

    var title: String {
        switch self {
        case .rented:
            return "Арендное"
        case .owned:
            return "Своё"
        }
    }

    var costTitle: String {
        switch self {
        case .rented:
            return "Аренда + налоги"
        case .owned:
            return "Налоги + обслуживание"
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
            return "Стабильность"
        case .balance:
            return "Баланс"
        case .capitalGrowth:
            return "Рост Капитала"
        }
    }

    var summary: String {
        switch self {
        case .stability:
            return "Упор на основные потребности и уверенность в завтрашнем дне."
        case .balance:
            return "Сбалансированная стратегия для большей свободы в своих желаниях"
        case .capitalGrowth:
            return "Инвестиции, накопления, финансовая подушка, глобальные цели."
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
}

struct StartOnboardingInput: Codable, Hashable {
    let monthlyIncome: Double
    let capital: Double
    let housingType: SetupHousingType
    let housingCost: Double
    let hasCar: Bool
    let hasPartner: Bool
    let childrenCount: Int
    let petsCount: Int
    let hasCredit: Bool
    let creditMonthlyPayment: Double
    let strategy: StartStrategyType
    let selectedRecommendationKeys: [SystemSubcategoryKey]
    let goalTargetAmount: Double
    let foreignCurrency: ForeignCurrencyType
    let foreignCurrencyAmount: Double

    init(
        monthlyIncome: Double,
        capital: Double,
        housingType: SetupHousingType,
        housingCost: Double,
        hasCar: Bool,
        hasPartner: Bool = false,
        childrenCount: Int,
        petsCount: Int,
        hasCredit: Bool,
        creditMonthlyPayment: Double,
        strategy: StartStrategyType,
        selectedRecommendationKeys: [SystemSubcategoryKey] = [],
        goalTargetAmount: Double = 0,
        foreignCurrency: ForeignCurrencyType = .usd,
        foreignCurrencyAmount: Double = 0
    ) {
        self.monthlyIncome = max(0, monthlyIncome)
        self.capital = capital
        self.housingType = housingType
        self.housingCost = max(0, housingCost)
        self.hasCar = hasCar
        self.hasPartner = hasPartner
        self.childrenCount = max(0, childrenCount)
        self.petsCount = max(0, petsCount)
        self.hasCredit = hasCredit
        self.creditMonthlyPayment = hasCredit ? max(0, creditMonthlyPayment) : 0
        self.strategy = strategy
        let normalizedGoalTargetAmount = max(0, goalTargetAmount)
        self.goalTargetAmount = normalizedGoalTargetAmount
        self.foreignCurrency = foreignCurrency
        self.foreignCurrencyAmount = max(0, foreignCurrencyAmount)
        var normalizedRecommendations = Set(selectedRecommendationKeys)
        if self.foreignCurrencyAmount > 0 {
            normalizedRecommendations.insert(.currency)
        }
        self.selectedRecommendationKeys = Array(normalizedRecommendations)
            .filter { $0 != .goal || normalizedGoalTargetAmount > 0 }
            .sorted { $0.rawValue < $1.rawValue }
    }

    var positiveCapital: Double {
        max(0, capital)
    }

    func roundedForInitialFormation() -> StartOnboardingInput {
        StartOnboardingInput(
            monthlyIncome: Self.roundToWholeHryvnia(monthlyIncome),
            capital: Self.roundToWholeHryvnia(capital),
            housingType: housingType,
            housingCost: Self.roundToWholeHryvnia(housingCost),
            hasCar: hasCar,
            hasPartner: hasPartner,
            childrenCount: childrenCount,
            petsCount: petsCount,
            hasCredit: hasCredit,
            creditMonthlyPayment: Self.roundToWholeHryvnia(creditMonthlyPayment),
            strategy: strategy,
            selectedRecommendationKeys: selectedRecommendationKeys,
            goalTargetAmount: Self.roundToWholeHryvnia(goalTargetAmount),
            foreignCurrency: foreignCurrency,
            foreignCurrencyAmount: Self.roundToWholeHryvnia(foreignCurrencyAmount)
        )
    }

    private static func roundToWholeHryvnia(_ value: Double) -> Double {
        value.rounded()
    }
}

struct StartSystemCardDescriptor: Identifiable, Hashable {
    let categoryType: ExpenseCategoryType
    let systemKey: SystemSubcategoryKey
    let name: String
    let iconName: String
    let note: String?
    let basePercentage: Double
    let minLimit: Double
    let maxLimit: Double?
    let priority: SubcategoryPriorityLevel
    let fundingMode: SubcategoryFundingMode
    let moneyBehavior: CardMoneyBehavior
    let balanceCurrencyCode: String?
    let isRecommended: Bool
    let isActive: Bool
    let isVisible: Bool

    var id: String {
        "\(categoryType.rawValue)::\(systemKey.rawValue)"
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
    let capitalCoveragePolicy: FreeCapitalCoveragePolicy
    let emergencyTarget: Double
    let capitalAppliedToEmergencyFund: Double
    let remainingFreeCapital: Double

    var initialDistributionAmount: Double {
        min(input.monthlyIncome, input.positiveCapital)
    }

    var initialDistributionShortfall: Double {
        max(0, input.monthlyIncome - initialDistributionAmount)
    }

    var fundsEmergencyFromFreeCapital: Bool {
        capitalCoveragePolicy.coversEmergencyFund
    }
}

struct StartOnboardingPreview: Hashable {
    let configuration: StartOnboardingConfiguration
    let distribution: BudgetDistribution
}
