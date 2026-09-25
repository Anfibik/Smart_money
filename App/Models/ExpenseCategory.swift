import Foundation

enum CategoryBudgetBehavior: String, Codable, Hashable {
    /// Доход категории заранее распределяется между её карточками.
    case allocatedToCards

    /// Доход остаётся общим балансом категории до регистрации расходов.
    case sharedPool
}

enum CardMoneyBehavior: String, Codable, Hashable {
    /// Карточка фиксирует траты из общего бюджета категории.
    case expenseTracker

    /// Карточка категории «Финансы», работающая по текущим финансовым правилам.
    case financeAccount
}

enum ExpenseCategoryType: String, Codable, CaseIterable, Hashable {
    case essentials
    case wants
    case savings

    var title: String {
        switch self {
        case .essentials: return "Основные"
        case .wants: return "Желаемые"
        case .savings: return "Финансы"
        }
    }

    /// Базовое распределение между 3 главными категориями
    var defaultPercentage: Double {
        switch self {
        case .essentials: return 60
        case .wants: return 15
        case .savings: return 25
        }
    }

    var budgetBehavior: CategoryBudgetBehavior {
        self == .savings ? .allocatedToCards : .sharedPool
    }

    var allowsUserCreatedCards: Bool {
        self == .wants
    }

    func defaultCardMoneyBehavior(
        systemKey: SystemSubcategoryKey? = nil
    ) -> CardMoneyBehavior {
        if self == .savings { return .financeAccount }
        return .expenseTracker
    }
}

struct ExpenseCategory: Identifiable, Codable, Hashable {
    let id: UUID
    var type: ExpenseCategoryType

    /// Процент от общего дохода (0...100)
    var percentage: Double

    let budgetBehavior: CategoryBudgetBehavior

    /// Визуальный ориентир расходов на жильё. Не является резервом денег.
    var housingPlannedAmount: Double

    var subcategories: [Subcategory]

    init(
        id: UUID = UUID(),
        type: ExpenseCategoryType,
        percentage: Double,
        budgetBehavior: CategoryBudgetBehavior = .allocatedToCards,
        housingPlannedAmount: Double = 0,
        subcategories: [Subcategory]
    ) {
        self.id = id
        self.type = type
        self.percentage = percentage
        self.budgetBehavior = budgetBehavior
        self.housingPlannedAmount = max(0, housingPlannedAmount)
        self.subcategories = subcategories
    }

    var subcategoriesTotalPercentage: Double {
        subcategories.reduce(0) { $0 + $1.percentage }
    }
}
