import Foundation

/// Display-only guidance: these thresholds never limit transactions or allocate money.
enum CardAmountIndicator {
    enum Status: Equatable {
        case zero
        case positive
        case warning
    }

    static func status(for card: SubcategoryAllocation, in category: CategoryAllocation) -> Status {
        status(
            amount: card.moneyBehavior == .expenseTracker
                ? card.monthlyExpenseAmount : card.remainingAmount,
            behavior: card.moneyBehavior,
            key: card.systemKey,
            categoryBudget: category.allocatedAmount,
            housingPlan: category.housingPlannedAmount
        )
    }

    static func status(
        amount: Double,
        behavior: CardMoneyBehavior,
        key: SystemSubcategoryKey?,
        categoryBudget: Double,
        housingPlan: Double
    ) -> Status {
        let amount = CoreBudgetValue.amount(amount)
        guard amount > 0 else { return .zero }
        guard behavior == .expenseTracker else { return .positive }
        let threshold = thresholdAmount(
            key: key, categoryBudget: categoryBudget, housingPlan: housingPlan
        )
        return amount > threshold ? .warning : .positive
    }

    static func thresholdAmount(
        key: SystemSubcategoryKey?, categoryBudget: Double, housingPlan: Double
    ) -> Double {
        if key == .housing {
            return CoreBudgetValue.amount(CoreBudgetValue.amount(housingPlan) * 1.1)
        }
        return CoreBudgetValue.amount(
            CoreBudgetValue.amount(categoryBudget) * categoryPercentage(for: key) / 100
        )
    }

    // Independent warning levels, not shares to sum to 100%. Calibrated from the
    // proposed income guidelines using Balance's 55% / 20% category shares,
    // rounded to whole percentages. They remain fixed when strategy changes.
    static func categoryPercentage(for key: SystemSubcategoryKey?) -> Double {
        switch key {
        case .food: return 36
        case .health, .children: return 18
        case .hygiene, .communications: return 5
        case .transport: return 27
        case .household, .animals: return 9
        case .shopping, .entertainment, .restaurants: return 25
        case .travel: return 50
        case .hobby, .gifts, .sport, .beauty: return 15
        case .subscriptions: return 10
        default: return 25
        }
    }
}
