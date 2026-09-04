import Foundation

enum AppBudgetMode: String, Codable, CaseIterable, Hashable, Identifiable {
    case classic
    case categoryPool

    var id: String { rawValue }

    var title: String {
        switch self {
        case .classic:
            return "Классический"
        case .categoryPool:
            return "Общий бюджет"
        }
    }

    var onboardingDescription: String {
        switch self {
        case .classic:
            return "Бюджет категории заранее распределяется между её карточками."
        case .categoryPool:
            return "Деньги остаются в категории и переходят в выбранную карточку при трате. Жильё резервируется заранее."
        }
    }
}

enum CategoryBudgetBehavior: String, Codable, Hashable {
    /// Доход категории заранее распределяется между её карточками.
    case allocatedToCards

    /// Доход остаётся общим балансом категории до регистрации расходов.
    case sharedPool
}

enum CardMoneyBehavior: String, Codable, Hashable {
    /// Расходная карточка с заранее выделенным балансом классического режима.
    case allocatedExpense

    /// Карточка фиксирует траты из общего бюджета категории.
    case expenseTracker

    /// Карточка заранее резервирует часть общего бюджета категории.
    case reservedExpense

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

    func budgetBehavior(for appMode: AppBudgetMode) -> CategoryBudgetBehavior {
        switch appMode {
        case .classic:
            return .allocatedToCards
        case .categoryPool:
            return self == .savings ? .allocatedToCards : .sharedPool
        }
    }

    func defaultCardMoneyBehavior(
        for appMode: AppBudgetMode,
        systemKey: SystemSubcategoryKey? = nil
    ) -> CardMoneyBehavior {
        if self == .savings {
            return .financeAccount
        }

        switch appMode {
        case .classic:
            return .allocatedExpense
        case .categoryPool:
            return systemKey == .housing ? .reservedExpense : .expenseTracker
        }
    }
}

struct ExpenseCategory: Identifiable, Codable, Hashable {
    let id: UUID
    var type: ExpenseCategoryType

    /// Процент от общего дохода (0...100)
    var percentage: Double

    let budgetBehavior: CategoryBudgetBehavior

    var subcategories: [Subcategory]

    init(
        id: UUID = UUID(),
        type: ExpenseCategoryType,
        percentage: Double,
        budgetBehavior: CategoryBudgetBehavior = .allocatedToCards,
        subcategories: [Subcategory]
    ) {
        self.id = id
        self.type = type
        self.percentage = percentage
        self.budgetBehavior = budgetBehavior
        self.subcategories = subcategories
    }

    private enum CodingKeys: String, CodingKey {
        case id
        case type
        case percentage
        case budgetBehavior
        case subcategories
    }

    init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        id = try container.decodeIfPresent(UUID.self, forKey: .id) ?? UUID()
        type = try container.decode(ExpenseCategoryType.self, forKey: .type)
        percentage = try container.decodeIfPresent(Double.self, forKey: .percentage) ?? 0
        budgetBehavior = try container.decodeIfPresent(
            CategoryBudgetBehavior.self,
            forKey: .budgetBehavior
        ) ?? .allocatedToCards
        subcategories = try container.decodeIfPresent(
            [Subcategory].self,
            forKey: .subcategories
        ) ?? []
    }

    func encode(to encoder: Encoder) throws {
        var container = encoder.container(keyedBy: CodingKeys.self)
        try container.encode(id, forKey: .id)
        try container.encode(type, forKey: .type)
        try container.encode(percentage, forKey: .percentage)
        try container.encode(budgetBehavior, forKey: .budgetBehavior)
        try container.encode(subcategories, forKey: .subcategories)
    }

    var subcategoriesTotalPercentage: Double {
        subcategories.reduce(0) { $0 + $1.percentage }
    }
}
