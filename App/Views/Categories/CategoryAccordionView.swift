import SwiftUI

struct CategoryAccordionView: View {
    @ObservedObject var financeViewModel: AppBudgetViewModel
    let distribution: BudgetDistribution
    let currencyCode: String
    @Binding var expandedCategoryIDs: Set<UUID>
    @State private var financeTarget: SubcategoryAllocation?
    @State private var showsAddGoal = false
    @State private var expenseTarget: ExpenseTarget?
    @State private var editSubcategoryTarget: EditSubcategoryTarget?
    @State private var addSubcategoryTarget: AddSubcategoryTarget?
    @State private var expenseInput = ""
    @State private var expenseFundingStrategy: ExpenseFundingStrategy = .categoryFirst
    @State private var editNameInput = ""
    @State private var editIconName = ""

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
                ExpenseSheetView(
                    target: target, currencyCode: currencyCode,
                    currentCardAmount: distribution.categoryAllocations.first { $0.type == target.categoryType }?.availableAmount ?? 0,
                    fundingPreview: financeViewModel.expenseFundingPreview(categoryType: target.categoryType,
                        subcategoryID: target.subcategoryID, amount: CurrencyInputFormatter.value(from: expenseInput)),
                    historyEntries: financeViewModel.historyEntries,
                    managementDestination: editor(target.editTarget, embedded: true),
                    expenseInput: $expenseInput, fundingStrategy: $expenseFundingStrategy,
                    onPay: { amount, _ in
                        try await financeViewModel.performSavedAction {
                            try financeViewModel.registerExpense(category: shared(target.categoryType),
                                cardID: target.subcategoryID, amount: amount, for: BudgetPeriod(date: Date()))
                        }
                        expenseTarget = nil
                    },
                    onHide: {
                        try await financeViewModel.performSavedAction {
                            try financeViewModel.setExpenseCardVisibility(
                                false, cardID: target.subcategoryID, in: shared(target.categoryType)
                            )
                        }
                        expenseTarget = nil
                    },
                    onCancel: { expenseTarget = nil }
                ).budgetOperationStatus(financeViewModel)
            }
            .sheet(item: $editSubcategoryTarget) { target in
                editor(target, embedded: false).budgetOperationStatus(financeViewModel)
            }
            .sheet(item: $addSubcategoryTarget) { target in
                AddSubcategorySheetView(model: financeViewModel, target: target)
                    .budgetOperationStatus(financeViewModel)
            }
    }

    private func editor(_ target: EditSubcategoryTarget, embedded: Bool) -> some View {
        var removal: (() async throws -> Void)?
        if !target.isRequired {
            removal = {
            try await financeViewModel.performSavedAction {
                try financeViewModel.removeExpenseCard(category: shared(target.categoryType), id: target.subcategoryID)
            }
            expenseTarget = nil
            editSubcategoryTarget = nil
            }
        }
        return EditSubcategorySheetView(target: target, isEmbeddedInNavigationStack: embedded,
            editNameInput: $editNameInput, editIconName: $editIconName,
            canSave: !editNameInput.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty,
            onSave: {
                try await financeViewModel.performSavedAction {
                    try financeViewModel.updateExpenseCard(category: shared(target.categoryType),
                        id: target.subcategoryID, name: editNameInput, icon: editIconName)
                }
                if !embedded { editSubcategoryTarget = nil }
            },
            onDelete: removal,
            onCancel: { editSubcategoryTarget = nil })
    }

    private func shared(_ type: ExpenseCategoryType) -> SharedExpenseCategoryKind {
        type == .essentials ? .essentials : .wants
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
                            Task {
                                do {
                                    try await financeViewModel.performSavedAction {
                                        try financeViewModel.moveCard(source, to: destination, in: category.type)
                                    }
                                } catch { financeViewModel.showOperationError(error) }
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
        let editTarget = prepareEditState(for: type, subcategory: subcategory)
        expenseInput = ""
        expenseTarget = ExpenseTarget(categoryType: type, subcategoryID: subcategory.id,
            subcategoryName: subcategory.name, currencyCode: currencyCode,
            budgetBehavior: .sharedPool, moneyBehavior: .expenseTracker,
            systemKey: subcategory.systemKey, editTarget: editTarget)
    }

    private func prepareEditState(for type: ExpenseCategoryType, subcategory: SubcategoryAllocation) -> EditSubcategoryTarget {
        editNameInput = subcategory.name
        editIconName = subcategory.iconName
        let hasExpenses = financeViewModel.state?.period == BudgetPeriod(date: Date()) && subcategory.spentAmount > 0
        return EditSubcategoryTarget(subcategoryID: subcategory.id, categoryType: type,
            categoryTitle: type.title, subcategoryName: subcategory.name,
            isSystem: subcategory.isSystem, isRequired: subcategory.isRequired,
            hasCurrentMonthExpenses: hasExpenses, minimumRequirementIsLocked: false,
            fundingMode: subcategory.fundingMode, budgetBehavior: .sharedPool,
            moneyBehavior: .expenseTracker, currencyCode: currencyCode)
    }

    private func openAddSubcategorySheet(for category: CategoryAllocation) {
        addSubcategoryTarget = AddSubcategoryTarget(id: category.id, type: category.type,
            title: category.type.title, budgetBehavior: category.budgetBehavior)
    }
}

struct ExpenseTarget: Identifiable {
    let categoryType: ExpenseCategoryType
    let subcategoryID: UUID
    let subcategoryName: String
    let currencyCode: String
    let budgetBehavior: CategoryBudgetBehavior
    let moneyBehavior: CardMoneyBehavior
    let systemKey: SystemSubcategoryKey?
    let editTarget: EditSubcategoryTarget

    var isManualOnly: Bool {
        editTarget.isManualOnly
    }

    var usesSharedCategoryBudget: Bool {
        budgetBehavior == .sharedPool
            && moneyBehavior == .expenseTracker
    }

    var id: UUID { subcategoryID }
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

struct EditSubcategoryTarget: Identifiable {
    let subcategoryID: UUID
    let categoryType: ExpenseCategoryType
    let categoryTitle: String
    let subcategoryName: String
    let isSystem: Bool
    let isRequired: Bool
    var hasCurrentMonthExpenses = false
    let minimumRequirementIsLocked: Bool
    let fundingMode: SubcategoryFundingMode
    let budgetBehavior: CategoryBudgetBehavior
    let moneyBehavior: CardMoneyBehavior
    let currencyCode: String

    var isManualOnly: Bool {
        fundingMode == .manualOnly
    }

    var isSharedExpenseTracker: Bool {
        budgetBehavior == .sharedPool && moneyBehavior == .expenseTracker
    }

    var hidesInsteadOfDeletes: Bool {
        budgetBehavior == .sharedPool && !isRequired && isSystem
    }

    var id: UUID { subcategoryID }
}
