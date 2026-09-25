import Foundation

enum ExpenseCardManagementError: Error, Equatable {
    case invalidState
    case cardNotFound
    case cardBelongsToAnotherCategory
    case requiredCardCannotBeHidden
}

/// Управляет только отображением расходных карточек. Карточка не удаляется,
/// поэтому её идентификатор, место в каталоге и накопленные расходы сохраняются.
struct ExpenseCardManagementService {
    func cards(
        in category: SharedExpenseCategoryKind,
        state: AppBudgetState,
        visible: Bool
    ) -> [ExpenseCardState] {
        categoryState(category, in: state).cards.filter { !$0.isArchived && $0.isVisible == visible }
    }

    func canHide(
        cardID: UUID,
        in category: SharedExpenseCategoryKind,
        state: AppBudgetState
    ) -> Bool {
        guard let card = categoryState(category, in: state).cards.first(where: {
            $0.id == cardID
        }) else { return false }
        return !card.isRequired && !card.kind.isAlwaysVisible
    }

    func hasHiddenCards(
        in category: SharedExpenseCategoryKind,
        state: AppBudgetState
    ) -> Bool {
        categoryState(category, in: state).cards.contains { !$0.isArchived && !$0.isVisible }
    }

    @discardableResult
    func setVisibility(
        _ isVisible: Bool,
        cardID: UUID,
        in category: SharedExpenseCategoryKind,
        state: inout AppBudgetState
    ) throws -> Bool {
        guard state.hasValidInvariants, state.hasValidAllocationPlan else {
            throw ExpenseCardManagementError.invalidState
        }

        var updated = state
        var categoryState = categoryState(category, in: updated)
        guard let index = categoryState.cards.firstIndex(where: {
            $0.id == cardID
        }) else {
            let existsElsewhere = updated.sharedCategories
                .filter { $0.kind != category }
                .flatMap(\.cards)
                .contains { $0.id == cardID }
            throw existsElsewhere
                ? ExpenseCardManagementError.cardBelongsToAnotherCategory
                : ExpenseCardManagementError.cardNotFound
        }
        let card = categoryState.cards[index]
        guard !card.isArchived else { throw ExpenseCardManagementError.cardNotFound }
        guard isVisible || (!card.isRequired && !card.kind.isAlwaysVisible) else {
            throw ExpenseCardManagementError.requiredCardCannotBeHidden
        }
        guard card.isVisible != isVisible else { return false }
        categoryState.cards[index].isVisible = isVisible

        if category == .essentials {
            updated.essentials = categoryState
        } else {
            updated.wants = categoryState
        }

        guard updated.hasValidInvariants else {
            throw ExpenseCardManagementError.invalidState
        }
        state = updated
        return true
    }

    private func categoryState(
        _ category: SharedExpenseCategoryKind,
        in state: AppBudgetState
    ) -> SharedCategoryBudgetState {
        category == .essentials ? state.essentials : state.wants
    }
}
