import Foundation

struct CategoryCoverageCandidate: Identifiable, Hashable {
    let subcategoryID: UUID
    let name: String
    let iconName: String
    let availableAmount: Double

    var id: UUID { subcategoryID }
}

struct CategoryCoverageRequirement: Identifiable, Hashable {
    let id = UUID()
    let categoryType: ExpenseCategoryType
    let shortageAmount: Double
    let totalAvailableAmount: Double
    let automaticCategoryAmount: Double
    let candidates: [CategoryCoverageCandidate]

    var canCover: Bool {
        totalAvailableAmount + 0.0001 >= shortageAmount
    }
}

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
    case categoryNotFound
    case categoryIsFixed
    case percentageLimitExceeded
    case insufficientCoverage
    case coverageSelectionRequired
    case invalidManualAllocation
    case incompleteCoverage
    case invariantViolation

    var id: String { rawValue }

    var userMessage: String {
        switch self {
        case .invalidParameters:
            return "Проверьте название, процент и обязательные поля карточки."
        case .categoryNotFound:
            return "Категория больше недоступна. Закройте форму и попробуйте снова."
        case .categoryIsFixed:
            return "Состав категории «Основные» фиксирован."
        case .percentageLimitExceeded:
            return "Свободный процент категории изменился. Укажите меньшее значение."
        case .insufficientCoverage:
            return "Доступных денег уже недостаточно для покрытия минимальной суммы."
        case .coverageSelectionRequired:
            return "Выберите автоматическое или ручное покрытие минимальной суммы."
        case .invalidManualAllocation:
            return "Ручное покрытие должно точно соответствовать недостающей сумме."
        case .incompleteCoverage:
            return "Не удалось полностью покрыть минимальную сумму карточки."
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
