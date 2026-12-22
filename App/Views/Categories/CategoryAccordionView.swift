import SwiftUI

struct CategoryAccordionView: View {
    @ObservedObject var financeViewModel: AppBudgetViewModel
    let distribution: BudgetDistribution
    let currencyCode: String
    @Binding var expandedCategoryIDs: Set<UUID>
    @State private var financeTarget: SubcategoryAllocation?
    @State private var showsAddGoal = false
    @State private var expenseTarget: ExpenseTarget?
    @State private var addSubcategoryTarget: AddSubcategoryTarget?
    @State private var expenseInput = ""

    var body: some View {
        VStack(spacing: 8) { categoryRows }
            .sheet(item: $financeTarget) { target in
                FinanceAccountSheetView(viewModel: financeViewModel, accountID: target.id,
                                        startsInSettings: false)
            }
            .sheet(isPresented: $showsAddGoal) {
                GoalCreationSheetView(currencyCode: currencyCode) { name, target in
                    try await financeViewModel.performSavedAction {
                        _ = try financeViewModel.addGoal(name: name, targetAmount: target)
                    }
                }.budgetOperationStatus(financeViewModel)
            }
            .sheet(item: $expenseTarget) { target in
                ExpenseSheetView(model: financeViewModel, target: target, currencyCode: currencyCode,
                                 expenseInput: $expenseInput, onCancel: { expenseTarget = nil })
                    .budgetOperationStatus(financeViewModel)
            }
            .sheet(item: $addSubcategoryTarget) { target in
                AddSubcategorySheetView(model: financeViewModel, target: target)
                    .budgetOperationStatus(financeViewModel)
            }
    }

    @ViewBuilder
    private var categoryRows: some View {
        ForEach(distribution.categoryAllocations) { category in
            let isCategoryExpanded = isExpanded(category.id)

            VStack(spacing: 0) {
                CategoryHeaderView(
                    category: category,
                    currencyCode: currencyCode,
                    isExpanded: isCategoryExpanded,
                    isInteractive: true,
                    onTap: { toggle(categoryID: category.id) }
                )

                if isCategoryExpanded {
                    let hasHiddenSystemCards = category.budgetBehavior == .sharedPool
                        && category.subcategoryAllocations.contains {
                            !$0.isVisible
                        }
                    CategoryExpandedContentView(
                        category: category,
                        currencyCode: currencyCode,
                        showsAddSubcategoryButton: category.type == .savings
                            || category.type.allowsUserCreatedCards
                            || hasHiddenSystemCards,
                        canAddSubcategory: category.type == .savings
                            || hasHiddenSystemCards
                            || category.type.allowsUserCreatedCards,
                        onSubcategoryTap: { subcategory in
                            if category.type == .savings {
                                financeTarget = subcategory
                            } else {
                                openExpenseSheet(for: category.type, subcategory: subcategory)
                            }
                        },
                        orderedCardIDs: financeViewModel.orderedCardIDs(in: category.type),
                        onMoveCard: { source, destination in
                            do {
                                try await financeViewModel.performSavedAction {
                                    try financeViewModel.moveCard(source, to: destination, in: category.type)
                                }
                                return true
                            } catch {
                                financeViewModel.showOperationError(error)
                                return false
                            }
                        },
                        onAddTap: {
                            if category.type == .savings {
                                showsAddGoal = true
                            } else {
                                openAddSubcategorySheet(for: category)
                            }
                        }
                    )
                    .transition(
                        .asymmetric(
                            insertion: .opacity.combined(with: .scale(scale: 0.98, anchor: .top)),
                            removal: .opacity.combined(with: .scale(scale: 0.98, anchor: .top))
                        )
                    )
                }
            }
            .background(AppTheme.panelBackground)
            .clipShape(RoundedRectangle(cornerRadius: 12))
            .contentShape(Rectangle())
        }
    }

    private func isExpanded(_ id: UUID) -> Bool {
        expandedCategoryIDs.contains(id)
    }

    private func toggle(categoryID: UUID) {
        withAnimation(.spring(response: 0.28, dampingFraction: 0.88)) {
            if expandedCategoryIDs.contains(categoryID) {
                expandedCategoryIDs.remove(categoryID)
            } else {
                expandedCategoryIDs.insert(categoryID)
            }
        }
    }


    private func openExpenseSheet(for type: ExpenseCategoryType, subcategory: SubcategoryAllocation) {
        expenseInput = ""
        expenseTarget = ExpenseTarget(id: subcategory.id, category: type == .essentials ? .essentials : .wants)
    }

    private func openAddSubcategorySheet(for category: CategoryAllocation) {
        addSubcategoryTarget = AddSubcategoryTarget(id: category.id, type: category.type,
            title: category.type.title, budgetBehavior: category.budgetBehavior)
    }
}

struct ExpenseTarget: Identifiable {
    let id: UUID
    let category: SharedExpenseCategoryKind
}

struct AddSubcategoryTarget: Identifiable {
    let id: UUID
    let type: ExpenseCategoryType
    let title: String
    let budgetBehavior: CategoryBudgetBehavior

    var usesSharedCategoryBudget: Bool {
        budgetBehavior == .sharedPool
    }

    var allowsCustomCardCreation: Bool {
        type.allowsUserCreatedCards
    }
}
