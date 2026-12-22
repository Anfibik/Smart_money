import Foundation

enum OnboardingBudgetStateError: Error, Equatable {
    case inconsistentPreview
    case unsupportedCard
}

/// Создаёт каталог нового бюджета и принимает подтверждённые суммы preview.
/// Зарплата внутри капитала — доход периода, остальная часть — начальный остаток.
struct OnboardingBudgetStateFactory {
    func makeUnfundedState(
        settings: BudgetSettings,
        for period: BudgetPeriod
    ) throws -> AppBudgetState {
        guard settings.categories.count == 3,
              Set(settings.categories.map(\.type)).count == 3,
              let essentials = settings.categories.first(where: { $0.type == .essentials }),
              let wants = settings.categories.first(where: { $0.type == .wants }),
              let finance = settings.categories.first(where: { $0.type == .savings }) else {
            throw OnboardingBudgetStateError.inconsistentPreview
        }
        let state = AppBudgetState(
            currencyCode: settings.currencyCode,
            period: period,
            essentials: try sharedCategory(essentials, kind: .essentials, templates: settings.recommendationTemplates),
            wants: try sharedCategory(wants, kind: .wants, templates: settings.recommendationTemplates),
            finance: FinanceBudgetState(
                allocationPercentage: finance.percentage,
                accounts: try finance.subcategories.map { card in
                    guard let configuration = card.financeConfiguration else {
                        throw OnboardingBudgetStateError.inconsistentPreview
                    }
                    return FinanceAccountState(
                        id: card.id,
                        kind: try financeKind(card.systemKey),
                        name: card.name,
                        iconName: card.iconName,
                        isVisible: card.isVisible,
                        targetAmount: configuration.targetAmount,
                        currencyCode: card.balanceCurrencyCode,
                        fundingRule: configuration.fundingRule
                    )
                }
            )
        )
        guard state.hasValidInvariants, state.hasValidAllocationPlan else {
            throw OnboardingBudgetStateError.inconsistentPreview
        }
        return state
    }

    func makeState(from preview: StartOnboardingPreview, for period: BudgetPeriod) throws -> AppBudgetState {
        guard preview.isFinalized, preview.validationMessage == nil else { throw OnboardingBudgetStateError.inconsistentPreview }
        let configuration = preview.configuration
        let settings = configuration.settings
        var state = try makeUnfundedState(settings: settings, for: period)
        let allocations = preview.distribution.categoryAllocations
        guard allocations.count == 3, Set(allocations.map(\.type)).count == 3 else {
            throw OnboardingBudgetStateError.inconsistentPreview
        }
        for category in settings.categories {
            guard let allocation = allocations.first(where: { $0.type == category.type }),
                  allocation.id == category.id,
                  allocation.percentage == category.percentage,
                  allocation.subcategoryAllocations.map(\.id) == category.subcategories.map(\.id),
                  allocation.remainingAmount.isFinite, allocation.remainingAmount >= 0,
                  allocation.subcategoryAllocations.allSatisfy({
                      $0.spentAmount == 0 && $0.remainingAmount.isFinite && $0.remainingAmount >= 0
                  }) else { throw OnboardingBudgetStateError.inconsistentPreview }
            if category.type == .savings {
                for card in allocation.subcategoryAllocations {
                    guard let index = state.finance.accounts.firstIndex(where: { $0.id == card.id }) else {
                        throw OnboardingBudgetStateError.inconsistentPreview
                    }
                    state.finance.accounts[index].balanceAmount = card.remainingAmount
                    if state.finance.accounts[index].kind == .currencySavings {
                        let rate = configuration.input.foreignExchangeRate
                        guard card.remainingAmount == 0 || rate != nil else {
                            throw OnboardingBudgetStateError.inconsistentPreview
                        }
                        state.finance.accounts[index].exchangeRate = rate
                    }
                }
            } else {
                guard allocation.budgetBehavior == .sharedPool,
                      allocation.availableAmount.isFinite, allocation.availableAmount >= 0,
                      allocation.subcategoryAllocations.allSatisfy({
                          $0.moneyBehavior == .expenseTracker && $0.remainingAmount == 0
                      }) else { throw OnboardingBudgetStateError.inconsistentPreview }
                if category.type == .essentials {
                    state.essentials.availableAmount = allocation.availableAmount
                    state.essentials.periodIncomeAmount = allocation.monthlyIncomeAmount
                    state.essentials.periodOpeningAmount = allocation.monthlyOpeningAmount
                } else {
                    state.wants.availableAmount = allocation.availableAmount
                    state.wants.periodIncomeAmount = allocation.monthlyIncomeAmount
                    state.wants.periodOpeningAmount = allocation.monthlyOpeningAmount
                }
            }
        }
        guard state.hasValidInvariants,
              abs(state.domesticRemainingAmount - configuration.input.positiveCapital) < 0.01 else {
            throw OnboardingBudgetStateError.inconsistentPreview
        }
        let income = min(configuration.input.monthlyIncome, configuration.input.positiveCapital)
        state.periodIncomeAmount = income
        state.periodOpeningAmount = CoreBudgetValue.amount(configuration.input.positiveCapital - income)
        if income > 0 {
            let now = Date()
            guard let periodStart = Calendar.current.date(from: DateComponents(year: period.year, month: period.month, day: 1)) else {
                throw OnboardingBudgetStateError.inconsistentPreview
            }
            let date = BudgetPeriod(date: now) == period ? now : periodStart
            state.initialIncome = InitialBudgetIncome(
                createdAt: date, amount: income, currencyCode: state.currencyCode,
                allocations: [
                    AppBudgetIncomeAllocation(category: .essentials, amount: state.essentials.periodIncomeAmount),
                    AppBudgetIncomeAllocation(category: .wants, amount: state.wants.periodIncomeAmount),
                    AppBudgetIncomeAllocation(category: .finance, amount: income - state.essentials.periodIncomeAmount - state.wants.periodIncomeAmount)
                ].filter { $0.amount > 0 }
            )
        }
        return state
    }

    private func sharedCategory(
        _ category: ExpenseCategory,
        kind: SharedExpenseCategoryKind,
        templates: [RecommendedCardTemplate]
    ) throws -> SharedCategoryBudgetState {
        var cards = try category.subcategories.map { card in
            ExpenseCardState(
                id: card.id, kind: try expenseKind(card.systemKey),
                name: card.name, iconName: card.iconName,
                isVisible: card.isVisible, isRequired: card.isRequired,
                familyRole: card.familyRole
            )
        }
        if kind == .wants {
            let recommendations = templates.filter { $0.categoryType == .wants }
            guard recommendations.count == ExpenseCardKind.wantsCatalog.count,
                  Set(recommendations.map(\.systemKey)).count == recommendations.count else {
                throw OnboardingBudgetStateError.inconsistentPreview
            }
            let active = cards
            cards = try recommendations.map { template in
                let cardKind = try expenseKind(template.systemKey)
                return active.first(where: { $0.kind == cardKind }) ?? ExpenseCardState(
                    kind: cardKind, name: template.name,
                    iconName: template.iconName, isVisible: false
                )
            } + active.filter { $0.kind == .custom }
        }
        return SharedCategoryBudgetState(
            id: category.id, kind: kind, allocationPercentage: category.percentage,
            cards: cards, housingPlannedAmount: category.housingPlannedAmount
        )
    }

    private func expenseKind(_ key: SystemSubcategoryKey?) throws -> ExpenseCardKind {
        switch key {
        case .housing: return .housing
        case .food: return .food
        case .health: return .health
        case .hygiene: return .hygiene
        case .household: return .household
        case .children: return .family
        case .animals: return .animals
        case .transport: return .transport
        case .communications: return .communications
        case .shopping: return .shopping
        case .hobby: return .hobby
        case .travel: return .travel
        case .restaurants: return .restaurants
        case .gifts: return .gifts
        case .sport: return .sport
        case .beauty: return .beauty
        case .subscriptions: return .subscriptions
        case .entertainment: return .entertainment
        case nil: return .custom
        default: throw OnboardingBudgetStateError.unsupportedCard
        }
    }

    private func financeKind(_ key: SystemSubcategoryKey?) throws -> FinanceAccountKind {
        switch key {
        case .emergencyFund: return .emergencyFund
        case .currency: return .currencySavings
        case .goal: return .goal
        case .savings: return .savings
        case nil: throw OnboardingBudgetStateError.unsupportedCard
        default: throw OnboardingBudgetStateError.unsupportedCard
        }
    }
}
