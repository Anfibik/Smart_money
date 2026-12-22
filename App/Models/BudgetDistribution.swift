import Foundation

struct SubcategoryAllocation: Identifiable, Hashable {
    let id: UUID
    let name: String
    let isSystem: Bool
    let isRequired: Bool
    let isVisible: Bool
    let systemKey: SystemSubcategoryKey?
    let iconName: String
    let targetAmount: Double?
    let moneyBehavior: CardMoneyBehavior
    let balanceCurrencyCode: String?
    let allocatedAmount: Double
    let spentAmount: Double
    let remainingAmount: Double
    let monthlyExpenseAmount: Double
}

struct CategoryAllocation: Identifiable, Hashable {
    let id: UUID
    let type: ExpenseCategoryType
    let percentage: Double
    let budgetBehavior: CategoryBudgetBehavior
    let allocatedAmount: Double
    let availableAmount: Double
    let spentAmount: Double
    let remainingAmount: Double
    let monthlyOpeningAmount: Double
    let monthlyIncomeAmount: Double
    let monthlyExpenseAmount: Double
    let subcategoryAllocations: [SubcategoryAllocation]
    var housingPlannedAmount: Double = 0
    var savingsFundedExpenseAmount: Double = 0

}

struct BudgetDistribution: Hashable {
    let income: Double
    let categoryAllocations: [CategoryAllocation]
}
