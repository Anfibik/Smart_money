import Foundation

/// Категории, в которых деньги хранятся в общем бюджете, а карточки
/// используются только для учёта расходов.
enum SharedExpenseCategoryKind: String, Codable, CaseIterable, Hashable, Identifiable {
    case essentials
    case wants

    var id: String { rawValue }
}

/// Идентификатор месяца, к которому относятся доходы и расходы состояния.
struct BudgetPeriod: Codable, Hashable {
    let year: Int
    let month: Int

    init(year: Int, month: Int) {
        self.year = max(1, year)
        self.month = min(max(1, month), 12)
    }

    init(date: Date, calendar: Calendar = .current) {
        self.init(
            year: calendar.component(.year, from: date),
            month: calendar.component(.month, from: date)
        )
    }

    var key: String {
        String(format: "%04d-%02d", year, month)
    }

    func isBefore(_ other: BudgetPeriod) -> Bool {
        year < other.year || (year == other.year && month < other.month)
    }
}

/// Роль расходной карточки. Финансовые инструменты намеренно сюда не входят.
enum ExpenseCardKind: String, Codable, CaseIterable, Hashable {
    case housing
    case food
    case health
    case hygiene
    case transport
    case household
    case family
    case animals
    case communications
    case shopping
    case entertainment
    case hobby
    case travel
    case restaurants
    case gifts
    case sport
    case beauty
    case subscriptions
    case custom

    var isAlwaysVisible: Bool {
        self == .housing || self == .food
    }

    var category: SharedExpenseCategoryKind? {
        switch self {
        case .housing, .food, .health, .hygiene, .transport, .household,
             .family, .animals, .communications:
            return .essentials
        case .shopping, .entertainment, .hobby, .travel, .restaurants,
             .gifts, .sport, .beauty, .subscriptions:
            return .wants
        case .custom:
            return nil
        }
    }

    static let essentialsCatalog: [ExpenseCardKind] = [
        .housing,
        .food,
        .health,
        .hygiene,
        .transport,
        .household,
        .family,
        .animals,
        .communications
    ]

    static let wantsCatalog: [ExpenseCardKind] = [
        .shopping,
        .entertainment,
        .hobby,
        .travel,
        .restaurants,
        .gifts,
        .sport,
        .beauty,
        .subscriptions
    ]
}

/// Карточка фиксирует назначение уже совершённых расходов.
/// У неё нет собственного бюджета, процентов, минимумов, максимумов и приоритета.
struct ExpenseCardState: Identifiable, Codable, Hashable {
    let id: UUID
    let kind: ExpenseCardKind
    var name: String
    var familyRole: FamilyCardRole?
    var iconName: String
    var isVisible: Bool
    var isArchived: Bool = false
    let isRequired: Bool
    var periodSpentAmount: Double

    init(
        id: UUID = UUID(),
        kind: ExpenseCardKind,
        name: String,
        iconName: String,
        isVisible: Bool = true,
        isRequired: Bool = false,
        periodSpentAmount: Double = 0,
        familyRole: FamilyCardRole? = nil
    ) {
        let required = isRequired || kind.isAlwaysVisible

        self.id = id
        self.kind = kind
        self.name = CoreBudgetValue.nonEmpty(name, fallback: AppLocalization.text("Untitled"))
        self.familyRole = kind == .family ? familyRole : nil
        self.iconName = CoreBudgetValue.nonEmpty(iconName, fallback: "circle.grid.2x2.fill")
        self.isVisible = required || isVisible
        self.isRequired = required
        self.periodSpentAmount = CoreBudgetValue.amount(periodSpentAmount)
    }
}

/// Общий денежный пул одной расходной категории.
struct SharedCategoryBudgetState: Identifiable, Codable, Hashable {
    let id: UUID
    let kind: SharedExpenseCategoryKind
    var allocationPercentage: Double
    /// Actual money, including coverage received from other sources.
    var availableAmount: Double
    /// Current-month internal funding excluded from this category's budget.
    var periodCoverageAmount: Double
    /// Остаток категории на начало текущего месяца. После перехода месяца
    /// значение фиксируется и не меняется от новых операций.
    var periodOpeningAmount: Double
    var periodIncomeAmount: Double
    var cards: [ExpenseCardState]
    /// Плановая сумма жилья для индикатора; не вычитается из доступных денег.
    var housingPlannedAmount: Double

    init(
        id: UUID = UUID(),
        kind: SharedExpenseCategoryKind,
        allocationPercentage: Double,
        availableAmount: Double = 0,
        periodCoverageAmount: Double = 0,
        periodOpeningAmount: Double = 0,
        periodIncomeAmount: Double = 0,
        cards: [ExpenseCardState],
        housingPlannedAmount: Double = 0
    ) {
        self.id = id
        self.kind = kind
        self.allocationPercentage = CoreBudgetValue.percentage(allocationPercentage)
        self.availableAmount = CoreBudgetValue.signedAmount(availableAmount)
        self.periodCoverageAmount = CoreBudgetValue.amount(periodCoverageAmount)
        self.periodOpeningAmount = CoreBudgetValue.signedAmount(periodOpeningAmount)
        self.periodIncomeAmount = CoreBudgetValue.amount(periodIncomeAmount)
        self.cards = cards

        self.housingPlannedAmount = kind == .essentials ? CoreBudgetValue.amount(housingPlannedAmount) : 0
    }

    private enum CodingKeys: String, CodingKey {
        case id
        case kind
        case allocationPercentage
        case availableAmount
        case periodCoverageAmount
        case periodOpeningAmount
        case periodIncomeAmount
        case cards
        case housingPlannedAmount
    }

    init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        let coverage = try container.decodeIfPresent(Double.self, forKey: .periodCoverageAmount) ?? 0
        guard coverage.isFinite, coverage >= 0, coverage * 100 <= Double(Int64(1) << 52) else {
            throw DecodingError.dataCorruptedError(forKey: .periodCoverageAmount, in: container,
                debugDescription: "Invalid current-month coverage amount")
        }
        self.init(
            id: try container.decode(UUID.self, forKey: .id),
            kind: try container.decode(SharedExpenseCategoryKind.self, forKey: .kind),
            allocationPercentage: try container.decode(Double.self, forKey: .allocationPercentage),
            availableAmount: try container.decode(Double.self, forKey: .availableAmount),
            periodCoverageAmount: coverage,
            periodOpeningAmount: try container.decodeIfPresent(Double.self, forKey: .periodOpeningAmount) ?? 0,
            periodIncomeAmount: try container.decode(Double.self, forKey: .periodIncomeAmount),
            cards: try container.decode([ExpenseCardState].self, forKey: .cards),
            housingPlannedAmount: try container.decode(Double.self, forKey: .housingPlannedAmount)
        )
    }

    var remainingAmount: Double {
        CoreBudgetValue.signedAmount(availableAmount - periodCoverageAmount)
    }

    var periodSpentAmount: Double {
        cards.reduce(0) { $0 + $1.periodSpentAmount }
    }

    var periodTrackedAmount: Double {
        // Net funding. The gross displayed budget also includes outgoing
        // coverage recovered by AppBudgetState from the expense journal.
        remainingAmount + periodSpentAmount
    }
}

enum CoreBudgetValue {
    static func amount(_ value: Double) -> Double {
        guard value.isFinite else { return 0 }
        return max(0, (value * 100).rounded() / 100)
    }

    /// Остатки расходных категорий могут быть отрицательными: это явно
    /// показывает перерасход, не блокируя дальнейший учёт операций.
    static func signedAmount(_ value: Double) -> Double {
        guard value.isFinite else { return 0 }
        let rounded = (value * 100).rounded() / 100
        return rounded == 0 ? 0 : rounded
    }

    static func percentage(_ value: Double) -> Double {
        min(100, amount(value))
    }

    static func nonEmpty(_ value: String, fallback: String) -> String {
        let result = value.trimmingCharacters(in: .whitespacesAndNewlines)
        return result.isEmpty ? fallback : result
    }

    static func currencyCode(_ value: String, fallback: String = "UAH") -> String {
        nonEmpty(value, fallback: fallback).uppercased()
    }
}
