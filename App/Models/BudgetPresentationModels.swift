import Foundation


enum ExpenseFundingKind: String, Hashable {
    case selectedCard
    case categoryPool
    case automaticCategoryCard
    case confirmedCategoryCard
}

enum ExpenseFundingStrategy: String, CaseIterable, Identifiable, Hashable {
    case categoryFirst

    var id: String { rawValue }

    var title: String {
        switch self {
        case .categoryFirst: return "Карточки сначала"
        }
    }

    var explanation: String {
        switch self {
        case .categoryFirst:
            return "Деньги выбранной карточки, затем доступные средства других финансовых карточек."
        }
    }
}

struct ExpenseFundingLine: Identifiable, Hashable {
    let subcategoryID: UUID?
    let title: String
    let iconName: String
    let amount: Double
    let kind: ExpenseFundingKind

    var id: String {
        "\(kind.rawValue)-\(subcategoryID?.uuidString ?? "category-pool")"
    }
}

struct ExpenseFundingPreview: Hashable {
    let amount: Double
    let immediateLines: [ExpenseFundingLine]
    let confirmationLines: [ExpenseFundingLine]
    let uncoveredAmount: Double

    var canPay: Bool {
        uncoveredAmount <= 0.0001
    }
}

enum AddSubcategoryError: String, Error, Identifiable {
    case invalidParameters
    case categoryIsFixed
    case invariantViolation

    var id: String { rawValue }

    var userMessage: String {
        switch self {
        case .invalidParameters:
            return "Проверьте название карточки."
        case .categoryIsFixed:
            return "Состав категории «Основные» фиксирован."
        case .invariantViolation:
            return "Операция отменена, потому что могла нарушить денежный баланс."
        }
    }
}

enum StorageStartupState: Equatable {
    case missing
    case loaded
    case recoveredFromBackup
    case unrecoverable
}

struct StorageRecoveryReport: Equatable {
    var budgetState: StorageStartupState
    var history: StorageStartupState

    var hasRecoveredData: Bool {
        budgetState == .recoveredFromBackup || history == .recoveredFromBackup
    }

    var hasUnrecoverableData: Bool {
        budgetState == .unrecoverable || history == .unrecoverable
    }

    var requiresBudgetReset: Bool {
        budgetState == .unrecoverable
    }
}
