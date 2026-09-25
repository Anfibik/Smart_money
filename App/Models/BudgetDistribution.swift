import Foundation

struct SubcategoryAllocation: Identifiable, Hashable {
    let id: UUID
    let name: String
    let isSystem: Bool
    let isRequired: Bool
    let isVisible: Bool
    let systemKey: SystemSubcategoryKey?
    let iconName: String
    let basePercentage: Double
    let fixedMinimumPercentage: Double?
    let minLimit: Double?
    let requiresMinimumAmount: Bool
    let maxLimit: Double?
    let priority: Int
    let fundingMode: SubcategoryFundingMode
    let moneyBehavior: CardMoneyBehavior
    let balanceCurrencyCode: String?
    let percentage: Double
    let allocatedAmount: Double
    let spentAmount: Double
    let remainingAmount: Double
    let deficitAmount: Double
    let monthlyIncomeAmount: Double
    let monthlyIncomeDistributionAmount: Double
    let monthlyOtherIncomingAmount: Double
    let monthlyExpenseAmount: Double
    let monthlyOtherOutgoingAmount: Double

    var participatesInAutomaticAllocation: Bool {
        fundingMode == .automatic
    }
}

struct CategoryAllocation: Identifiable, Hashable {
    let id: UUID
    let type: ExpenseCategoryType
    let percentage: Double
    let budgetBehavior: CategoryBudgetBehavior
    let reserveSystemKey: SystemSubcategoryKey?
    let allocatedAmount: Double
    let availableAmount: Double
    let reservedAmount: Double
    let spentAmount: Double
    let remainingAmount: Double
    let monthlyOpeningAmount: Double
    let monthlyIncomeAmount: Double
    let monthlyExpenseAmount: Double
    let monthlyOtherOutgoingAmount: Double
    let subcategoryAllocations: [SubcategoryAllocation]
    let deficitAmount: Double
    var housingPlannedAmount: Double = 0

}

struct BudgetDistribution: Hashable {
    let income: Double
    let categoryAllocations: [CategoryAllocation]
}
