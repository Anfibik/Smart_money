import Foundation

struct BudgetCategoryIncomeAllocation: Codable, Hashable {
    let categoryType: ExpenseCategoryType
    let amount: Double

    init(categoryType: ExpenseCategoryType, amount: Double) {
        self.categoryType = categoryType
        self.amount = max(0, (amount * 100).rounded() / 100)
    }
}

enum BudgetHistoryEventType: String, Codable, CaseIterable, Hashable {
    case income
    case expense
    case categoryReallocation
    case manualCardDeposit
    case currencyConversion
    case currencyWithdrawal

    var title: String {
        switch self {
        case .income:
            return AppLocalization.text("Income")
        case .expense:
            return AppLocalization.text("Expense")
        case .categoryReallocation:
            return AppLocalization.text("Internal transfer")
        case .manualCardDeposit:
            return AppLocalization.text("Manual deposit")
        case .currencyConversion:
            return AppLocalization.text("Currency sale")
        case .currencyWithdrawal:
            return AppLocalization.text("Currency withdrawal")
        }
    }

    var defaultIconName: String {
        switch self {
        case .income:
            return "plus.circle.fill"
        case .expense:
            return "minus.circle.fill"
        case .categoryReallocation:
            return "arrow.left.arrow.right.circle.fill"
        case .manualCardDeposit:
            return "plus.circle.fill"
        case .currencyConversion:
            return "arrow.triangle.2.circlepath"
        case .currencyWithdrawal:
            return "arrow.down.circle.fill"
        }
    }

    var affectsStatisticsByDefault: Bool {
        switch self {
        case .income, .expense:
            return true
        case .categoryReallocation, .manualCardDeposit, .currencyConversion, .currencyWithdrawal:
            return false
        }
    }

    var isTransfer: Bool {
        switch self {
        case .categoryReallocation, .manualCardDeposit, .currencyConversion, .currencyWithdrawal:
            return true
        case .income, .expense:
            return false
        }
    }
}

struct BudgetHistoryEvent: Identifiable, Codable, Hashable {
    let id: UUID
    let createdAt: Date
    let type: BudgetHistoryEventType
    let amount: Double
    let currencyCode: String
    let categoryType: ExpenseCategoryType?
    let categoryTitleSnapshot: String?
    let subcategoryID: UUID?
    let subcategoryNameSnapshot: String?
    let iconNameSnapshot: String?
    let counterpartyNameSnapshot: String?
    let incomeCategoryAllocations: [BudgetCategoryIncomeAllocation]
    let affectsStatistics: Bool
    let hasInternalMovements: Bool
    /// Informational currency entries stay in the journal, but not in reports.
    /// Optional keeps previously encoded presentation events readable.
    let isInformational: Bool?

    init(
        id: UUID = UUID(),
        createdAt: Date = Date(),
        type: BudgetHistoryEventType,
        amount: Double,
        currencyCode: String,
        categoryType: ExpenseCategoryType? = nil,
        categoryTitleSnapshot: String? = nil,
        subcategoryID: UUID? = nil,
        subcategoryNameSnapshot: String? = nil,
        iconNameSnapshot: String? = nil,
        counterpartyNameSnapshot: String? = nil,
        incomeCategoryAllocations: [BudgetCategoryIncomeAllocation] = [],
        affectsStatistics: Bool? = nil,
        hasInternalMovements: Bool = false,
        isInformational: Bool = false
    ) {
        self.id = id
        self.createdAt = createdAt
        self.type = type
        self.amount = max(0, amount)
        self.currencyCode = currencyCode
        self.categoryType = categoryType
        self.categoryTitleSnapshot = categoryTitleSnapshot
        self.subcategoryID = subcategoryID
        self.subcategoryNameSnapshot = subcategoryNameSnapshot
        self.iconNameSnapshot = iconNameSnapshot
        self.counterpartyNameSnapshot = counterpartyNameSnapshot
        self.incomeCategoryAllocations = incomeCategoryAllocations
        self.affectsStatistics = affectsStatistics ?? type.affectsStatisticsByDefault
        self.hasInternalMovements = hasInternalMovements
        self.isInformational = isInformational ? true : nil
    }

    var displayTitle: String {
        switch type {
        case .expense:
            return subcategoryNameSnapshot ?? type.title
        case .income, .categoryReallocation, .manualCardDeposit, .currencyConversion, .currencyWithdrawal:
            return type.title
        }
    }

    var displaySubtitle: String? {
        switch type {
        case .expense:
            return hasInternalMovements ? counterpartyNameSnapshot ?? categoryTitleSnapshot : categoryTitleSnapshot
        case .income:
            return nil
        case .manualCardDeposit, .currencyWithdrawal:
            return subcategoryNameSnapshot
        case .currencyConversion:
            if let card = subcategoryNameSnapshot, let result = counterpartyNameSnapshot {
                return "\(card) • \(result)"
            }
            return subcategoryNameSnapshot ?? counterpartyNameSnapshot
        case .categoryReallocation:
            if let from = subcategoryNameSnapshot, let to = counterpartyNameSnapshot {
                return "\(from) -> \(to)"
            }
            return subcategoryNameSnapshot ?? counterpartyNameSnapshot
        }
    }

    var displayIconName: String {
        if let iconNameSnapshot, !iconNameSnapshot.isEmpty {
            return iconNameSnapshot
        }
        return type.defaultIconName
    }
}

/// Journal operations are atomic: internal funding is part of the same entry.
struct BudgetHistoryPresentationEntry: Identifiable, Hashable {
    let event: BudgetHistoryEvent

    var id: UUID { event.id }
    var hasInternalMovements: Bool { event.hasInternalMovements }
}

enum BudgetHistoryPresentation {
    static func entries(from events: [BudgetHistoryEvent]) -> [BudgetHistoryPresentationEntry] {
        events.sorted { $0.createdAt > $1.createdAt }
            .map { BudgetHistoryPresentationEntry(event: $0) }
    }
}

enum HistoryPeriodMode: String, CaseIterable, Identifiable {
    case month
    case year
    case allTime

    var id: String { rawValue }

    var title: String {
        switch self {
        case .month:
            return AppLocalization.text("Month")
        case .year:
            return AppLocalization.text("Year")
        case .allTime:
            return AppLocalization.text("All time")
        }
    }
}

enum HistoryEntryFilter: String, CaseIterable, Identifiable {
    case all
    case income
    case expense

    var id: String { rawValue }

    var title: String {
        switch self {
        case .all:
            return AppLocalization.text("All")
        case .income:
            return AppLocalization.text("Income transactions")
        case .expense:
            return AppLocalization.text("Expenses")
        }
    }

    func matches(_ event: BudgetHistoryEvent) -> Bool {
        switch self {
        case .all:
            return true
        case .income:
            return event.type == .income
        case .expense:
            return event.type == .expense
        }
    }
}

struct HistoryMonthOption: Identifiable, Hashable {
    let year: Int
    let month: Int

    var id: String {
        String(format: "%04d-%02d", year, month)
    }

    func startDate(calendar: Calendar) -> Date? {
        calendar.date(from: DateComponents(year: year, month: month, day: 1))
    }

    func title(locale: Locale = AppLocale.dates, calendar: Calendar = .current) -> String {
        guard let date = startDate(calendar: calendar) else {
            return "\(month).\(year)"
        }

        return AppDateFormatter.string(date, style: .monthAndYear, locale: locale, calendar: calendar)
            .capitalized(with: locale)
    }
}
